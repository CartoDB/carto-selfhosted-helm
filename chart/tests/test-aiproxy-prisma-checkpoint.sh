#!/usr/bin/env bash
#
# Verify the aiproxy migration Job and the aiproxy ConfigMap set CHECKPOINT_DISABLE=1,
# so the Prisma CLI makes no update-check request, on plain Helm and Replicated renders.
#
# Prerequisites: helm, python3 with PyYAML. Run `helm dependency update chart`
# first when charts/ is stale (CI does it once upfront).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHART_DIR="$(dirname "$SCRIPT_DIR")"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

cd "$CHART_DIR"

cat > "$WORK_DIR/ai.yaml" <<'YAML'
appConfigValues:
  aiFeaturesEnabled: true
internalPostgresql:
  enabled: false
externalPostgresql:
  host: db.example.com
  password: x
YAML

helm template carto . -n test -f "$WORK_DIR/ai.yaml" > "$WORK_DIR/plain.rendered"
helm template carto . -n test -f "$WORK_DIR/ai.yaml" --set replicated.enabled=true > "$WORK_DIR/replicated.rendered"

python3 - "$WORK_DIR" <<'PY'
import sys, yaml

work = sys.argv[1]
failures = []

def check(cond, msg):
    if not cond:
        failures.append(msg)

for case in ("plain", "replicated"):
    docs = [d for d in yaml.safe_load_all(open(f"{work}/{case}.rendered")) if d]
    component = lambda d: d["metadata"].get("labels", {}).get("app.kubernetes.io/component")
    job = next((d for d in docs if d["kind"] == "Job" and component(d) == "aiproxy-migrations"), None)
    check(job is not None, f"{case}: no aiproxy-migrations Job rendered")
    if job:
        env = {e["name"]: e.get("value") for e in job["spec"]["template"]["spec"]["containers"][0].get("env", [])}
        check(env.get("CHECKPOINT_DISABLE") == "1", f"{case}: migration Job CHECKPOINT_DISABLE is {env.get('CHECKPOINT_DISABLE')}")
    cm = next((d for d in docs if d["kind"] == "ConfigMap" and component(d) == "aiproxy"), None)
    check(cm is not None, f"{case}: no aiproxy ConfigMap rendered")
    if cm:
        check(cm.get("data", {}).get("CHECKPOINT_DISABLE") == "1", f"{case}: aiproxy ConfigMap CHECKPOINT_DISABLE is {cm.get('data', {}).get('CHECKPOINT_DISABLE')}")

if failures:
    print("\n".join("FAIL " + f for f in failures))
    sys.exit(1)
print("aiproxy Prisma checkpoint: all checks passed")
PY
