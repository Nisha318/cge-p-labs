# CGE-P Labs

Personal lab portfolio for the Certified GRC Engineer Practitioner (CGE-P) certification.

Each lab takes a set of NIST SP 800-53 controls from requirement to code to evidence. The goal is an evidence set an assessor can verify with a command, with no screenshots involved.

## Labs

| Lab | Topic | Controls | Code | Evidence |
|-----|-------|----------|------|----------|
| 2.3 | First Compliant Resource (S3) | SC-28, AC-3, CM-6, AU-3, AU-6 | [`terraform/primitives/compliant-s3`](terraform/primitives/compliant-s3) | [`evidence/lab-2-3`](evidence/lab-2-3) |

## Structure

- `terraform/primitives/` holds standalone root configurations, one per lab resource. Each owns its provider and state.
- `terraform/modules/` holds reusable modules that primitives consume (from Lab 2.4 onward).
- `scripts/` holds evidence capture and verification scripts.
- `evidence/` holds one machine-readable evidence set per lab.
- `experiments/` holds side investigations. These are not part of any lab's evidence set.

## Lab 2.3: control mapping

| Control | Implementation | Evidence |
|---------|----------------|----------|
| SC-28 Protection of information at rest | SSE-S3 (AES256) declared on both buckets | `live-data-encryption.json`, `live-log-encryption.json` |
| AC-3 Access enforcement | All four public access block settings enabled on both buckets | `live-data-public-access-block.json`, `live-log-public-access-block.json` |
| CM-6 Configuration settings | Required tags applied through provider `default_tags`. Input validation rejects nonconforming values. Versioning enabled on the data bucket. | `live-data-tagging.json`, `live-log-tagging.json`, `live-data-versioning.json` |
| AU-3 Content of audit records | Server access logging from the data bucket to a dedicated log bucket | `live-data-logging.json` |
| AU-6 Audit record review | Partial. See known gaps. | none |

### Known gaps

The evidence shows these plainly, and they are stated here so the claim matches the implementation.

- **AU-6 is only partly addressed.** The lab generates audit records. Review, analysis, and reporting need a process or tooling that this lab does not build.
- **The log bucket has no versioning.** `live-log-versioning.json` records the setting as not configured.
- **SSE-S3 is the AWS default.** Declaring it makes the setting explicit and drift detectable. It does not add key management control.

## Lab 2.3: evidence set

Everything in `evidence/lab-2-3` comes from a single deployment.

| File | What it shows |
|------|---------------|
| `plan.json` | Intent. The plan, exported before apply. |
| `state.json` | What OpenTofu recorded, captured after a refresh against AWS. |
| `live-data-*.json`, `live-log-*.json` | What AWS reports for each bucket, queried directly through the S3 API. |
| `manifest.json` | Capture time (UTC), git commit of the deployed code, tool version, bucket names. |
| `SHA256SUMS` | A hash of every file above. |

State is refreshed before capture on purpose. State exported immediately after apply can report versioning and logging as disabled on the bucket resource. See [`experiments/lab-2-3-stale-state`](experiments/lab-2-3-stale-state).

### Verify the evidence

```sh
cd evidence/lab-2-3
sha256sum -c SHA256SUMS
```

Every line should end in `OK`.

### Reproduce it

Requires OpenTofu 1.6 or later, the AWS CLI v2, and credentials for an AWS account.

```sh
cd terraform/primitives/compliant-s3
tofu init
tofu plan -out=tfplan -var="project_name=cgep-lab" -var="environment=dev"
tofu show -json tfplan > ../../../evidence/lab-2-3/plan.json
tofu apply tfplan
bash ../../../scripts/capture-evidence.sh
```

The capture script reads the variables from a local `terraform.tfvars` file, which is excluded from version control.
