#!/usr/bin/env bash
#
# Verify which accounts and Data Observatory APIs ai-api calls: CARTO's on a
# connected install, the in-cluster accounts-api and no Data Observatory API on
# a disconnected one, with and without KOTS.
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
cartoConfigValues:
  cartoAccApiDomain: accounts.example.com
  cartoDoApiDomain: do.example.com
internalPostgresql:
  enabled: false
externalPostgresql:
  host: db.example.com
  password: x
YAML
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

render() { # render <case> <helm args...>: writes $WORK_DIR/<case>.rendered
  local name="$1"
  shift
  helm template carto . -n test -f "$WORK_DIR/ai.yaml" "$@" > "$WORK_DIR/$name.rendered"
}

render connected
render connected-kots --set replicated.enabled=true
render disconnected -f "$WORK_DIR/disconnected.yaml"
render disconnected-kots -f "$WORK_DIR/disconnected.yaml" --set replicated.enabled=true

python3 - "$WORK_DIR" <<'PY'
import sys, yaml

work = sys.argv[1]
failures = []

def check(cond, msg):
    if not cond:
        failures.append(msg)

def docs(case):
    return [d for d in yaml.safe_load_all(open(f"{work}/{case}.rendered")) if d]

def configmap(documents, name):
    return next((d.get("data") or {}) for d in documents if d["kind"] == "ConfigMap" and d["metadata"]["name"] == name)

for case in ("connected", "connected-kots"):
    data = configmap(docs(case), "carto-ai-api")
    check(data.get("AI_ACCOUNTS_API_URL") == "https://accounts.example.com", f"{case}: AI_ACCOUNTS_API_URL is {data.get('AI_ACCOUNTS_API_URL')}")
    check(data.get("AI_DO_CATALOG_API_URL") == "https://do.example.com", f"{case}: AI_DO_CATALOG_API_URL is {data.get('AI_DO_CATALOG_API_URL')}")

for case in ("disconnected", "disconnected-kots"):
    documents = docs(case)
    data = configmap(documents, "carto-ai-api")
    url = data.get("AI_ACCOUNTS_API_URL")
    services = {d["metadata"]["name"] for d in documents if d["kind"] == "Service"}
    check(url == "http://carto-accounts-api.test.svc.cluster.local", f"{case}: AI_ACCOUNTS_API_URL is {url}")
    check("carto-accounts-api" in services, f"{case}: no accounts-api Service rendered")
    check(url == configmap(documents, "carto-auth-api").get("CARTO_ACCOUNTS_API_URL"), f"{case}: ai-api and auth-api call different accounts-api URLs")
    check("AI_DO_CATALOG_API_URL" not in data, f"{case}: AI_DO_CATALOG_API_URL is {data.get('AI_DO_CATALOG_API_URL')}")
    leaked = [k for k, v in data.items() if "accounts.example.com" in str(v) or "do.example.com" in str(v)]
    check(not leaked, f"{case}: {leaked} point at CARTO's APIs")

if failures:
    print("\n".join("FAIL " + f for f in failures))
    sys.exit(1)
print("ai-api backend URLs: all checks passed")
PY
