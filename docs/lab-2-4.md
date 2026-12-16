# Lab 2.4: Terraform Modules for Compliance (GCP)

Date: 2026-12-13
Course: CGE-P, Chapter 2 (Infrastructure as Code)

## Objective

Build one reusable Terraform module that deploys a hardened Cloud Storage bucket with its own customer-managed encryption key. Call it twice, once for dev and once for prod, and show that the same security floor holds under different business settings. The module also returns a compliance attestation that later labs will consume (Rego in Chapter 3, OSCAL in Chapter 6).

The point of the lab is a shift in what gets deployed. Instead of writing a bucket, I wrote a module that writes buckets, with the security baseline fixed inside the module body and only business settings exposed to the consumer.

## Environment

- Terraform 1.17.1 with the Google provider pinned to `~> 5.0` (resolved to 5.45.2)
- Windows, Git Bash, VS Code
- GCP project `cgep-lab-nm-2026` under my organization, billing linked, Cloud KMS API enabled
- Authentication through Application Default Credentials, with the lab project set as the quota project

## What I built

```
terraform/
  modules/compliant-gcs-bucket/     the module (main.tf, variables.tf, outputs.tf, README.md)
  primitives/
    compliant-gcs/                  dev consumer, applied
    compliant-gcs-prod/             prod consumer, plan only
    compliant-gcs-negative/         prod with 30-day retention, expected to fail
evidence/lab-2-4/                   plan and attestation JSON, plus live resource JSON
```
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

The module creates four resources:

1. A KMS key ring
2. A crypto key with a 90-day rotation period
3. An IAM grant that lets the Cloud Storage service agent encrypt and decrypt with that key
4. A bucket with uniform access, enforced public access prevention, versioning, a retention policy, the key as its default encryption, and merged labels

The interface decides what a consumer may change. A consumer sets the project, the environment, the retention period, the name suffix, and optional extra labels. Encryption, public access prevention, and the required labels have no input, so a consumer cannot turn them off.

Two design points worth recording:

- The required labels are merged over the consumer's labels, with the required map last. A consumer can add labels and cannot override or drop the four required ones. Reversing the argument order would invert that behavior.
- The Cloud Storage service agent does the encrypting, so it needs an explicit grant on the key. A `data` source looks up the agent's identity, and the bucket declares a `depends_on` for the grant because Terraform cannot see that dependency on its own.

## Controls addressed

| Control (NIST 800-53 r5) | Status | What the module does |
|---|---|---|
| SC-12 Cryptographic Key Establishment and Management | Partial | Creates and owns a dedicated key ring and key, rotated every 90 days. Key access procedures and destruction are outside the module |
| SC-13 Cryptographic Protection | Supports | Provides a rotating key and encryption at rest. The key uses software protection, so there is no claim of FIPS-validated cryptography |
| SC-28 Protection of Information at Rest | Implemented (default) | New objects are encrypted with the customer-managed key by default |
| AC-3 Access Enforcement | Partial | Uniform bucket-level access and enforced public access prevention. The module does not define who is authorized |
| AU-11 Audit Record Retention | Partial | Retention policy with a 365-day minimum validated for prod. The policy is unlocked |
| CM-6 Configuration Settings | Supports | Required labels merged at deploy time. Labels can be edited afterward |

The module README carries the same table with the exact Terraform setting for each row.

## Deploying the dev consumer

The dev consumer sets `environment = "dev"`, `retention_days = 30`, and `bucket_name_suffix = "dev-data-nm26"`. The plan showed four resources to add, a 30-day retention period of 2592000 seconds, and the four required labels.

![Dev plan](images/lab-2-4/01-dev-plan.png)

The apply added all four resources and printed the attestation.

![Apply complete](images/lab-2-4/02-apply-complete.png)

## Verifying against the live resources

The attestation is produced by the module, so I checked it against what GCP reports for the live bucket and key.

| Check | Attestation | GCP reports |
|---|---|---|
| Public access prevention | enforced | enforced |
| Uniform bucket-level access | true | true |
| Retention | 30 days | `retentionPeriod: '2592000'` |
| Labels | four required | all four present, `managed_by: terraform` |
| Default encryption key | module key | module key, full resource path |
| Versioning | true | True |
| Rotation | 7776000s | 7776000s, next rotation 2027-03-13 |

![gcloud verification](images/lab-2-4/03-gcloud-verify.png)

The console shows the same settings.

![Bucket configuration](images/lab-2-4/04-console-bucket.png)

![Bucket protection](images/lab-2-4/04b-console-bucket-protection.png)

![KMS key rotation](images/lab-2-4/05-console-kms-key.png)

The live retention policy has no `isLocked` field set to true, so it is unlocked.

## The negative test

The negative consumer sets `environment = "prod"` with `retention_days = 30`. The plan failed with `Invalid value for variable` and the message `retention_days must be >= 365 when environment == "prod"`, pointing at the validation rule in `variables.tf`.

![Negative test error](images/lab-2-4/06-negative-test-error.png)

The plan exited with code 1, which is what would fail a CI job.

![Exit code](images/lab-2-4/07-negative-exit-code.png)

One detail differs from how the guide describes it. The guide says the check fires before any resource exists. In practice Terraform planned three of the four resources (the key ring, the key, and the IAM grant) and then reported the error. The bucket, which uses `retention_days`, was not planned. Nothing was created and the plan could not be applied, so the control held. I read the behavior as a validation that references another variable being evaluated later in the plan than a single-variable check.

## Prod versus dev

The prod consumer sets `environment = "prod"` and `retention_days = 365`. The plan showed four resources to add and a retention period of 31536000 seconds. I did not apply it.

![Prod plan](images/lab-2-4/08-prod-plan.png)

Compared with dev, only the business inputs changed: the names, the `environment` label, and the retention period. Encryption, rotation, public access prevention, uniform access, and versioning are identical, because the consumer never had an input for them.

## Evidence

All files are in `evidence/lab-2-4/`.

| File | What it is |
|---|---|
| `plan.json` | The dev plan rendered as JSON |
| `attestation.json` | The module's attestation output after apply |
| `live-bucket.json` | GCP's own description of the deployed bucket |
| `live-key.json` | GCP's own description of the deployed key |
| `manifest.json` | Capture time, code commit, tool version, and the bucket and key the set describes |
| `SHA256SUMS` | SHA-256 hashes of every JSON file in the folder |

The last two are additions beyond the guide. The attestation is built from the module's inputs, so the live files give an independent record of what actually exists.
No state snapshot was captured before teardown. The manifest was written three days after the capture and says so.

![Evidence folder](images/lab-2-4/09-evidence-folder.png)

## Where the guide fell short

1. **Version floor.** The guide requires Terraform 1.6, but its prod retention rule reads `var.environment` inside a variable validation, which needs 1.9 or later. I set `required_version = ">= 1.9"`.
2. **The attestation is self-reported.** It reads the module's inputs and configuration, and `encryption_algorithm` is a fixed string that also contradicts itself ("google-managed-cmek"). The plan printed every attestation value before any resource existed, which shows it does not read the live bucket.
3. **The label check compares keys only.** `required_labels_present` confirms the four keys exist. It would still report true if a value were wrong.
4. **The retention policy is unlocked.** With `is_locked = false`, anyone with permission can shorten or remove it, so AU-11 is only partly met. The guide's reason for skipping the prod apply, a 365-day lock, is also wrong, because nothing is locked.
5. **The `lifecycle` comment.** The guide's crypto key carries `prevent_destroy = false` with a comment to set it to true in production. Lifecycle arguments must be literals and cannot be driven by a variable, so the comment points at something the module cannot do. I would remove the block.
6. **Control mappings are loose.** AU-11 applies only when the bucket holds audit records, and labels support inventory more than they support CM-6.
7. **The prod rule trusts the consumer.** The 365-day minimum depends on the consumer setting `environment` honestly.
8. **Resource names.** I built the key ring and key names from the project label, environment, and suffix, so a dev and a prod key cannot collide. Key rings cannot be deleted, so the name is permanent. The allowed input ranges could produce names near the Cloud KMS length limit, so the suffix cap should be tightened.

## Framework crosswalk

These mappings are my interpretation and should be checked against the source text before publishing.

| Module feature | NIST 800-53 r5 | HIPAA | PCI DSS 4.0.1 | SOC 2 | ISO 27001:2022 |
|---|---|---|---|---|---|
| Customer-owned KMS key | SC-12 | Supports 164.312(a)(2)(iv) | 3.6.1, 3.7.1 | CC6.1 | A.8.24 |
| 90-day key rotation | SC-12 | None direct | 3.7.4 | CC6.1 | A.8.24 |
| CMEK encryption at rest | SC-13, SC-28 | 164.312(a)(2)(iv), addressable | 3.5.1 | CC6.1 | A.8.24 |
| Uniform access and public access prevention | AC-3 | 164.312(a)(1) | 7.2 | CC6.1, CC6.6 | A.5.15, A.8.3 |
| Retention policy | AU-11 | 164.316(b)(2)(i), if the bucket holds documentation or audit logs | 10.5.1 | C1.2 | A.5.33 |
| Required labels | CM-6, CM-8 | None direct | 12.5.1 | CC6.1 | A.5.9 |
| Versioning | CP-9 | 164.308(a)(7)(ii)(A) | None direct | A1.2 | A.8.13 |

For financial services, the CMEK row also relates to GLBA Safeguards Rule 16 CFR 314.4(c)(3) and NYDFS 23 NYCRR 500.15.

## Cleanup

I ran `terraform destroy` on the dev consumer. 

![Destroy complete](images/lab-2-4/10-destroy-complete.png)

Two checks afterward confirmed the state. The bucket returned a 404, and key version 1 showed `DESTROY_SCHEDULED`.

![Post-destroy check](images/lab-2-4/11-post-destroy-check.png)

Cloud KMS never deletes key rings or keys. Destroying a key schedules its versions for destruction after a waiting period, and the key ring stays in the project permanently. That is why the module's resource names are permanent, and a redo of this lab needs a new name suffix. The prod and negative consumers were never applied, so nothing from them exists.

## Known limitations

- Soft delete runs at the provider default of 7 days, and the module does not set it (visible in the bucket protection screenshot).
- Versioning is on with no lifecycle rule for noncurrent versions, so old versions accumulate. The console flagged this.
- The required labels apply to the bucket only. The KMS key carries none.
- The module configures no access logging.
- The module has no version tag, so evidence cannot yet say which release of it was deployed.

## What I would do next

- Lock the retention policy for prod
- Build the attestation from live resource attributes and compare label values, not only keys
- Add Organization Policy constraints for uniform access, public access prevention, and CMEK so the floor holds for buckets created outside the module
- Write a Rego policy in Chapter 3 that reads the attestation and blocks a plan that cannot produce it
- Cite the module and its evidence in an OSCAL component in Chapter 6
- Add access logging, a lifecycle rule for noncurrent versions, and labels on the key
- Tag the module with a version and capture the apply log and state diff in Lab 2.5
