#!/usr/bin/env bash
#
# Verify a disconnected install passes tenant-requirements-checker an ENABLED_PREFLIGHTS
# without the preflights that need the internet or Pub/Sub (egress, service account, Pub/Sub)
# and leaves their checks out of the preflight and support-bundle analyzers, while a connected
# install runs and requires them all. Every validator the disconnected analyzers read must have
# its preflight in ENABLED_PREFLIGHTS.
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
  aiFeaturesEnabled: true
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
cartoConfigValues:
  featureFlagsOverrides:
    - name: x
      value: true
internalRedis:
  enabled: false
externalRedis:
  host: redis.example.com
  tlsEnabled: true
  tlsCA: x
YAML

helm template carto . -n test --set replicated.enabled=true > "$WORK_DIR/connected.rendered"
helm template carto . -n test --set replicated.enabled=true -f "$WORK_DIR/disconnected.yaml" > "$WORK_DIR/disconnected.rendered"

python3 - "$WORK_DIR" <<'PY'
import re, sys, yaml

work = sys.argv[1]
failures = []
INTERNET_CHECKS = ["Check valid service account", "Check TomTom connectivity", "Check CARTO Auth connectivity", "Check publish and listen to topic"]
CHECKER_LOG = "tenant-requirements-check/tenant-requirements-check.log"
EXCLUDED = {"egress-requirements", "service-account", "pubsub"}

def check(cond, msg):
    if not cond:
        failures.append(msg)

def analyzer_fields(case, read):
    found = {}
    for d in yaml.safe_load_all(open(f"{work}/{case}.rendered")):
        if not d or d["kind"] != "Secret":
            continue
        kind = d["metadata"].get("labels", {}).get("troubleshoot.sh/kind")
        if kind not in ("preflight", "support-bundle"):
            continue
        for spec in (d.get("stringData") or {}).values():
            analyzers = (yaml.safe_load(spec).get("spec") or {}).get("analyzers") or []
            found.setdefault(kind, set()).update(read(a["jsonCompare"]) for a in analyzers if "jsonCompare" in a and a["jsonCompare"]["fileName"] == CHECKER_LOG)
    return found

def analyzer_checks(case):
    return analyzer_fields(case, lambda compare: compare["checkName"])

def analyzer_validators(case):
    return set().union(*analyzer_fields(case, lambda compare: compare["path"].split(".")[0]).values())

def preflight_by_validator():
    template = open("templates/_commonChecks.tpl").read()
    body = re.search(r'define "carto\.tenantRequirementsChecker\.preflights" -}}\n(.*?)\n{{- end', template, re.S).group(1)
    return {validator: name for name, validator in yaml.safe_load(body).items()}

def checker_env(case):
    envs = []
    for d in yaml.safe_load_all(open(f"{work}/{case}.rendered")):
        if not d or d["kind"] != "Secret":
            continue
        if d["metadata"].get("labels", {}).get("troubleshoot.sh/kind") not in ("preflight", "support-bundle"):
            continue
        for spec in (d.get("stringData") or {}).values():
            for collector in (yaml.safe_load(spec).get("spec") or {}).get("collectors") or []:
                pod = collector.get("runPod")
                if pod and pod.get("name") == "tenant-requirements-check":
                    for container in pod["podSpec"]["containers"]:
                        envs.append({e["name"]: e.get("value") for e in container.get("env") or []})
    return envs

connected = analyzer_checks("connected")
disconnected = analyzer_checks("disconnected")
for kind in ("preflight", "support-bundle"):
    check(kind in connected and kind in disconnected, f"{kind} spec not rendered")
    for name in INTERNET_CHECKS:
        check(name in connected.get(kind, set()), f"connected {kind}: '{name}' missing")
        check(name not in disconnected.get(kind, set()), f"disconnected {kind}: '{name}' still required")

connected_envs = checker_env("connected")
disconnected_envs = checker_env("disconnected")
preflights = preflight_by_validator()
required_validators = analyzer_validators("disconnected")
check(required_validators, "disconnected: no analyzer reads a validator")
check(len(connected_envs) == 2 and len(disconnected_envs) == 2, "checker collector not rendered in both specs")
for env in connected_envs:
    check("ENABLED_PREFLIGHTS" not in env, "connected: ENABLED_PREFLIGHTS set")
for env in disconnected_envs:
    check("CARTO_SELFHOSTED_DISCONNECTED_ENABLED" not in env, "disconnected: CARTO_SELFHOSTED_DISCONNECTED_ENABLED still passed")
    enabled = set((env.get("ENABLED_PREFLIGHTS") or "").split(","))
    check({"workspace-database", "accounts-database"} <= enabled and not enabled & EXCLUDED, f"disconnected: ENABLED_PREFLIGHTS is {sorted(enabled)}")
    for validator in sorted(required_validators):
        check(preflights.get(validator) in enabled, f"disconnected: {validator} is required but its preflight is not in ENABLED_PREFLIGHTS")

if failures:
    print("\n".join("FAIL " + f for f in failures))
    sys.exit(1)
print("disconnected preflight analyzers: all checks passed")
PY
