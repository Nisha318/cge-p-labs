# Lab 2.3: First Compliant Resource (AWS S3)

This lab deploys an S3 data bucket and a dedicated access log bucket with OpenTofu, then collects evidence that the security settings are in place.

- **Code:** [`terraform/primitives/compliant-s3`](../terraform/primitives/compliant-s3)
- **Evidence:** [`evidence/lab-2-3`](../evidence/lab-2-3)
- **Capture script:** [`scripts/capture-evidence.sh`](../scripts/capture-evidence.sh)

## Control mapping

The course assigns this lab five NIST SP 800-53 Rev 5 controls: SC-28, AC-3, CM-6, AU-3, and AU-6. The table lists each setting in the code, the control the course ties it to, and my own assessment of what it supports.

A single resource setting never satisfies a control alone. It supports the control for this component, and the remainder comes from policy, process, and other parts of a system. The assessments below are written with that in mind.

| Setting in code | Course mapping | My assessment | Evidence |
|-----------------|----------------|---------------|----------|
| Default encryption, SSE-S3 (AES256), both buckets | SC-28 | Supports SC-28 and SC-28(1). | `live-data-encryption.json`, `live-log-encryption.json` |
| Public access block, all four settings, both buckets | AC-3 | Supports AC-3. Also supports SC-7, since it closes a path across the account boundary. | `live-data-public-access-block.json`, `live-log-public-access-block.json` |
| Server access logging on the data bucket | AU-3 | Supports AU-2, AU-3, and AU-12. Logging is turned on, records carry the required content, and the service generates them. | `live-data-logging.json` |
| Dedicated log bucket, encrypted and non-public | AU-6 | Supports AU-9 in part. Audit records are stored apart from the data they describe. AU-6 itself is not implemented (see gaps). | `live-log-encryption.json`, `live-log-public-access-block.json` |
| Versioning on the data bucket | CM-6 | Supports CP-9 and CP-10 in part. It protects against overwrite and accidental deletion. It is a recovery feature more than a configuration setting. | `live-data-versioning.json` |
| Required tags through provider `default_tags` | CM-6 | Supports CM-8. Tags identify and classify the components for inventory. | `live-data-tagging.json`, `live-log-tagging.json` |
| Settings fixed in code, with input validation | (not called out) | Supports CM-2 and CM-6. The versioned code is the baseline, and validation rejects nonconforming values before deployment. | `plan.json`, repository history |

## Known gaps

These are stated so that the claims above match the implementation.

- **AU-6 (audit record review) is not implemented.** The lab makes review possible by producing and storing records. It builds no review, analysis, or reporting.
- **The log bucket has no versioning.** `live-log-versioning.json` records the setting as not configured. A log object can be overwritten or deleted without a retained copy, which limits the AU-9 claim.
- **No log retention is defined.** There is no lifecycle rule on the log bucket, so AU-11 is not addressed.
- **Server access logs are delivered on a best-effort basis.** AWS does not guarantee that every request appears in the logs. A complete audit trail would add CloudTrail data events.
- **No TLS-only bucket policy.** Requests over plain HTTP are not denied, so SC-8 is not addressed.
- **Log delivery uses the legacy `log-delivery-write` ACL.** AWS recommends a bucket policy granting the logging service principal.
- **SSE-S3 is the AWS default.** Declaring it makes the setting explicit and drift detectable. It adds no key management control. A customer managed KMS key would.

## Evidence set

Everything in `evidence/lab-2-3` comes from a single deployment. `manifest.json` names the buckets and the commit.

| File | What it shows |
|------|---------------|
| `plan.json` | Intent. The plan, exported before apply. |
| `state.json` | What OpenTofu recorded, captured after a refresh against AWS. |
| `live-data-*.json`, `live-log-*.json` | What AWS reports for each bucket, queried directly through the S3 API. |
| `manifest.json` | Capture time (UTC), git commit of the deployed code, tool version, bucket names. |
| `SHA256SUMS` | A hash of every file above. |

Three properties make the set usable as evidence:

1. **Current.** State is refreshed before capture. State exported immediately after apply can report versioning and logging as disabled on the bucket resource, because that resource is recorded before the separate versioning and logging resources exist.
2. **Corroborated.** The `live-*.json` files come from the S3 API with no OpenTofu involvement, so two independent sources describe the same buckets.
3. **Intact.** The hashes detect any change to a file after capture.

A live readback file containing `_capture_note` means the API returned an empty response, which is how S3 reports a setting that was never configured.

### Verify

```sh
cd evidence/lab-2-3
sha256sum -c SHA256SUMS
```

Every line should end in `OK`.

## Reproduce

Requires OpenTofu 1.6 or later, AWS CLI v2, and credentials for an AWS account.

Create `terraform/primitives/compliant-s3/terraform.tfvars` (excluded from version control):

```hcl
project_name = "cgep-lab"
environment  = "dev"
```

Then, from the repo root:

```sh
tofu -chdir=terraform/primitives/compliant-s3 init
tofu -chdir=terraform/primitives/compliant-s3 plan -out=tfplan
tofu -chdir=terraform/primitives/compliant-s3 show -json tfplan > evidence/lab-2-3/plan.json
tofu -chdir=terraform/primitives/compliant-s3 apply tfplan
bash scripts/capture-evidence.sh
```

## Teardown

Empty both buckets first, since S3 refuses to delete a bucket that holds objects, then run `tofu destroy` from the configuration folder. The committed evidence remains as the record of what was deployed.
