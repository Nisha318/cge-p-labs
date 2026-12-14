# compliant-gcs-bucket

Reusable Terraform module that deploys a Google Cloud Storage bucket with its own customer-managed encryption key. The security baseline is hardcoded in the module body. Consumers can set only business values: environment, retention, naming, and extra labels.

## Architecture

```mermaid
flowchart TD
  subgraph consumers["Consumers (business settings only)"]
    dev["compliant-gcs (dev)<br/>retention 30 days<br/>applied"]
    prod["compliant-gcs-prod<br/>retention 365 days<br/>plan only"]
    neg["compliant-gcs-negative<br/>prod with 30 days<br/>expected to fail"]
  end

  gate{"variables.tf validation<br/>prod needs at least 365 days"}
  err["Plan error<br/>exit code 1"]

  dev --> gate
  prod --> gate
  neg --> gate
  gate -->|fails| err

  subgraph module["module: compliant-gcs-bucket (security floor)"]
    sa["data source:<br/>Cloud Storage service agent"]
    ring["KMS key ring"]
    key["Crypto key<br/>90-day rotation"]
    iam["IAM grant:<br/>encrypter and decrypter"]
    bucket["GCS bucket<br/>uniform access, public access prevention,<br/>versioning, retention, required labels"]
    ring --> key --> iam --> bucket
    sa --> iam
    key -. default encryption key .-> bucket
  end

  gate -->|passes| ring
  bucket --> att["compliance_attestation output"]
  att --> ev["evidence/lab-2-4 JSON files"]
```

## Controls addressed

| Control (NIST 800-53 r5) | Status | What the module does | Terraform setting |
|---|---|---|---|
| SC-12 Cryptographic Key Establishment and Management | Partial | Creates and owns a dedicated key ring and key, rotated every 90 days. Key access procedures and destruction are outside the module | `google_kms_key_ring`, `google_kms_crypto_key`, `rotation_period = "7776000s"` |
| SC-13 Cryptographic Protection | Supports | Provides a rotating key and encryption at rest. The key uses software protection, so the module makes no claim of FIPS-validated cryptography | `google_kms_crypto_key` |
| SC-28 Protection of Information at Rest | Implemented (default) | Encrypts new objects with the customer-managed key by default. Objects written with a different key, and buckets created outside the module, are not covered | `encryption { default_kms_key_name }` |
| AC-3 Access Enforcement | Partial | Uses uniform bucket-level access and enforced public access prevention. The module does not define who is authorized to access the data | `uniform_bucket_level_access = true`, `public_access_prevention = "enforced"` |
| AU-11 Audit Record Retention | Partial | Sets a retention policy, validated at a 365-day minimum for prod. The policy is unlocked, so permitted principals can change it | `retention_policy { retention_period }`, validation in `variables.tf` |
| CM-6 Configuration Settings | Supports | Merges required labels over consumer labels at deploy time. Labels can be edited after deployment | `merge(var.labels, local.required_labels)` |

Status Key:
- Implemented means the module does the technical part of the control for what it creates.
- Partial means it covers part of the control and leaves part out, which the row names.
- Supports means it contributes to the control without satisfying it.

Versioning is also enabled on the bucket.

**Scope.** These controls apply at deployment, and only to buckets created through this module. The module does not prevent someone from creating a weaker bucket elsewhere or changing settings afterward. Platform-wide prevention needs Organization Policy constraints, and drift detection needs a detective control.

## Inputs

| Variable | Type | Notes |
|---|---|---|
| `gcp_project` | string | Project that holds the bucket and key |
| `project_label` | string | Short project identifier |
| `environment` | string | `dev`, `staging`, or `prod` |
| `retention_days` | number | 1 to 3650, and at least 365 when `environment` is `prod` |
| `bucket_name_suffix` | string | Globally unique suffix |
| `location` | string | Bucket location, default `us-central1` |
| `kms_location` | string | Key ring location, default `us-central1` |
| `labels` | map(string) | Optional extra labels |

## Outputs

`bucket_url`, `bucket_self_link`, `kms_key_id`, and `compliance_attestation`, a map of the settings the module enforced.

## Known limitations

- The retention policy is unlocked (`is_locked = false`). A principal with enough permission can shorten or remove it, so AU-11 is partially enforced. It also applies to audit records only if the bucket holds them.
- The attestation is built from the module's inputs and configuration. It does not read the live bucket, and `encryption_algorithm` is a fixed string. Verify against the real resource before relying on it as evidence.
- `required_labels_present` checks that the label keys exist. It does not compare their values.
- The key uses the default software protection level, not an HSM. That matters for any requirement for FIPS-validated cryptographic modules under SC-13.
- The prod retention rule depends on the consumer setting `environment` honestly.
- Key rings cannot be deleted. Destroyed keys enter a scheduled-destruction state, so a name cannot be reused.

