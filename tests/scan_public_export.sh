#!/usr/bin/env bash
# Offline publication CI only. Reports stay in RUNNER_TEMP and are never uploaded.
set -euo pipefail
python3 -m venv "$RUNNER_TEMP/security-venv"
"$RUNNER_TEMP/security-venv/bin/pip" install --disable-pip-version-check detect-secrets==1.5.0
mkdir -p "$RUNNER_TEMP/public-tools"
GITLEAKS_VERSION="8.30.1"
GITLEAKS_ARCHIVE_SHA256="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb" # pragma: allowlist secret
gitleaks_archive="$RUNNER_TEMP/gitleaks.tar.gz"
curl --fail --silent --show-error --location \
  --proto '=https' --tlsv1.2 \
  "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz" \
  --output "$gitleaks_archive"
printf '%s  %s\n' "$GITLEAKS_ARCHIVE_SHA256" "$gitleaks_archive" | sha256sum --check --status
tar --extract --gzip --file "$gitleaks_archive" --directory "$RUNNER_TEMP/public-tools" gitleaks
chmod 0755 "$RUNNER_TEMP/public-tools/gitleaks"
cd "$RUNNER_TEMP/public-security-tree"
test ! -e .git
for root in acme identities storage virtualization; do
  test ! -e "$root/.terraform"
  test ! -e "$root/terraform.tfstate"
done
set +e
"$RUNNER_TEMP/public-tools/gitleaks" dir . --redact --report-format json --report-path "$RUNNER_TEMP/gitleaks-public.json" > /dev/null 2>&1
gitleaks_rc=$?
"$RUNNER_TEMP/security-venv/bin/detect-secrets" scan --all-files . > "$RUNNER_TEMP/detect-public.json" 2> /dev/null
detect_rc=$?
set -e
"$RUNNER_TEMP/security-venv/bin/python" - "$RUNNER_TEMP/gitleaks-public.json" "$RUNNER_TEMP/detect-public.json" "$gitleaks_rc" "$detect_rc" <<'PY'
import json
from pathlib import Path
import sys

gitleaks_report = Path(sys.argv[1])
detect_report = Path(sys.argv[2])
gitleaks_rc, detect_rc = map(int, sys.argv[3:])
try:
    gitleaks_findings = len(json.loads(gitleaks_report.read_text())) if gitleaks_report.exists() else 0
    detect_findings = sum(len(hits) for hits in json.loads(detect_report.read_text())["results"].values())
except (OSError, ValueError, KeyError, TypeError):
    print("Secret scanner failed to produce a parseable private report")
    sys.exit(1)
print(f"Gitleaks: {gitleaks_findings} potential findings; detect-secrets: {detect_findings} potential findings")
if gitleaks_findings:
    for finding in json.loads(gitleaks_report.read_text()):
        path = Path(finding.get("File", "")).as_posix()
        print("Gitleaks candidate location:", path, "rule:", finding.get("RuleID", "?"), "line:", finding.get("StartLine", "?"))
if detect_findings:
    for filename, items in json.loads(detect_report.read_text())["results"].items():
        for finding in items:
            print("detect-secrets candidate location:", filename, "type:", finding.get("type", "?"), "line:", finding.get("line_number", "?"))
if gitleaks_rc not in (0, 1) or detect_rc != 0 or gitleaks_findings or detect_findings or gitleaks_rc:
    sys.exit(1)
PY
