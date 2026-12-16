#!/usr/bin/env bash
#
# Verify the preflight and support-bundle analyzers leave out the checks that need the
# internet (egress and service account) on a disconnected install, and keep them on a
# connected one.
#
# Prerequisites: helm, python3 with PyYAML. Run `helm dependency update chart`
# first when charts/ is stale (CI does it once upfront).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHART_DIR="$(dirname "$SCRIPT_DIR")"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

cd "$CHART_DIR"

cat > "$WORK_DIR/disconnected.yaml" <<'YAML'
appConfigValues:
  disconnected:
    enabled: true
    protocol: oidc
    spaClient:
      clientId: x
    oidc:
      issuerUrl: https://idp.example.com
      clientId: x
appSecrets:
  authApiOidcClientSecret:
    value: x
cartoSecrets:
  authApiInternalServiceToken:
    value: x
  encryptionSecretKey:
    value: x
YAML

helm template carto . -n test --set replicated.enabled=true > "$WORK_DIR/connected.rendered"
helm template carto . -n test --set replicated.enabled=true -f "$WORK_DIR/disconnected.yaml" > "$WORK_DIR/disconnected.rendered"

python3 - "$WORK_DIR" <<'PY'
import sys, yaml

work = sys.argv[1]
failures = []
INTERNET_CHECKS = ["Check valid service account", "Check TomTom connectivity", "Check CARTO Auth connectivity"]

def check(cond, msg):
    if not cond:
        failures.append(msg)

def analyzer_checks(case):
    found = {}
    for d in yaml.safe_load_all(open(f"{work}/{case}.rendered")):
        if not d or d["kind"] != "Secret":
            continue
        kind = d["metadata"].get("labels", {}).get("troubleshoot.sh/kind")
        if kind not in ("preflight", "support-bundle"):
            continue
        for spec in (d.get("stringData") or {}).values():
            analyzers = (yaml.safe_load(spec).get("spec") or {}).get("analyzers") or []
            found.setdefault(kind, set()).update(a["jsonCompare"]["checkName"] for a in analyzers if "jsonCompare" in a)
    return found

connected = analyzer_checks("connected")
disconnected = analyzer_checks("disconnected")
for kind in ("preflight", "support-bundle"):
    check(kind in connected and kind in disconnected, f"{kind} spec not rendered")
    for name in INTERNET_CHECKS:
        check(name in connected.get(kind, set()), f"connected {kind}: '{name}' missing")
        check(name not in disconnected.get(kind, set()), f"disconnected {kind}: '{name}' still required")

if failures:
    print("\n".join("FAIL " + f for f in failures))
    sys.exit(1)
print("disconnected preflight analyzers: all checks passed")
PY
