#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
TF_DIR="$REPO_ROOT/terraform/primitives/compliant-s3"
EVIDENCE_DIR="$REPO_ROOT/evidence/lab-2-3"

mkdir -p "$EVIDENCE_DIR"

echo "Terraform dir: $TF_DIR"
echo "Evidence dir:  $EVIDENCE_DIR"

DATA_BUCKET="$(tofu -chdir="$TF_DIR" output -raw bucket_name)"
LOG_ARN="$(tofu -chdir="$TF_DIR" output -raw log_bucket_arn)"
LOG_BUCKET="${LOG_ARN##*:}"

echo "Data bucket: $DATA_BUCKET"
echo "Log bucket:  $LOG_BUCKET"

echo "Refreshing state from AWS..."
tofu -chdir="$TF_DIR" apply -refresh-only -auto-approve -input=false > /dev/null

tofu -chdir="$TF_DIR" show -json > "$EVIDENCE_DIR/state.json"
echo "Wrote state.json"

capture() {
  local role="$1" bucket="$2" check="$3" call="$4"
  local out="$EVIDENCE_DIR/live-${role}-${check}.json"
  local result
  result="$(aws s3api "$call" --bucket "$bucket" --output json)"
  result="${result//$'\r'/}"
  if [ -z "$result" ]; then
    result='{"_capture_note": "empty API response: setting not configured"}'
  fi
  printf '%s\n' "$result" > "$out"
  echo "Wrote $(basename "$out")"
}

for pair in "data:$DATA_BUCKET" "log:$LOG_BUCKET"; do
  role="${pair%%:*}"
  bucket="${pair##*:}"
  capture "$role" "$bucket" encryption          get-bucket-encryption
  capture "$role" "$bucket" public-access-block get-public-access-block
  capture "$role" "$bucket" versioning          get-bucket-versioning
  capture "$role" "$bucket" logging             get-bucket-logging
  capture "$role" "$bucket" tagging             get-bucket-tagging
done

if [ -n "$(git -C "$REPO_ROOT" status --porcelain -- terraform)" ]; then
  CODE_DIRTY=true
else
  CODE_DIRTY=false
fi

cat > "$EVIDENCE_DIR/manifest.json" <<EOF
{
  "lab": "2.3",
  "captured_at_utc": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "git_commit": "$(git -C "$REPO_ROOT" rev-parse HEAD)",
  "uncommitted_code_changes": $CODE_DIRTY,
  "tofu_version": "$(tofu version | head -n 1)",
  "data_bucket": "$DATA_BUCKET",
  "log_bucket": "$LOG_BUCKET"
}
EOF
echo "Wrote manifest.json"

(
  cd "$EVIDENCE_DIR"
  sha256sum plan.json state.json manifest.json live-*.json > SHA256SUMS
)
echo "Wrote SHA256SUMS"