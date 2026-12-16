# CGE-P Labs

Personal lab portfolio for the Certified GRC Engineer Practitioner (CGE-P) certification.

Each lab takes a set of NIST SP 800-53 controls from requirement to code to evidence. The goal is an evidence set an assessor can verify with a command, with no screenshots involved.

## Labs

| Lab | Topic | Course controls | Write-up | Code | Evidence |
|-----|-------|-----------------|----------|------|----------|
| 2.3 | First Compliant Resource (AWS S3) | SC-28, AC-3, CM-6, AU-3, AU-6 | [`docs/lab-2-3.md`](docs/lab-2-3.md) | [`compliant-s3`](terraform/primitives/compliant-s3) | [`lab-2-3`](evidence/lab-2-3) |
| 2.4 | Terraform Modules for Compliance (GCP) | SC-12, SC-13, SC-28, AC-3, AU-11, CM-6 | [`docs/lab-2-4.md`](docs/lab-2-4.md) | [`compliant-gcs-bucket`](terraform/modules/compliant-gcs-bucket) | [`lab-2-4`](evidence/lab-2-4) |

The "Course controls" column lists the controls each lab assigns. Each write-up also gives my own assessment of what the code supports, which is sometimes narrower or broader than the course mapping.

## Structure

- `docs/` holds one write-up per lab: control mapping, known gaps, evidence guide, and steps to reproduce.
- `terraform/primitives/` holds standalone root configurations, one per lab resource. Each owns its provider and state.
- `terraform/modules/` holds reusable modules that primitives consume (from Lab 2.4 onward).
- `scripts/` holds evidence capture and verification scripts.
- `evidence/` holds one machine-readable evidence set per lab.

## Verifying an evidence set

Every evidence folder carries a `SHA256SUMS` file covering its contents and a `manifest.json` recording when it was captured and from which commit.

```sh
cd evidence/lab-2-3
sha256sum -c SHA256SUMS
```

Every line should end in `OK`.

## Tooling

Lab 2.3 ran on OpenTofu 1.6 or later with AWS CLI v2. Lab 2.4 ran on Terraform 1.9 or later with the Google Cloud CLI. Both used Git Bash on Windows. Evidence files are stored byte for byte (see `.gitattributes`) so the hashes verify on any platform.

