#!/usr/bin/env bash
#
# Verify the aiproxy probes send no auth header: neither the LiteLLM master key
# nor an Authorization header renders in the aiproxy Deployment, on plain Helm
# and Replicated renders, while probe paths, probe values and custom probes
# render as configured.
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
cartoSecrets:
  litellmMasterKey:
    value: probe-test-master-key
internalPostgresql:
  enabled: false
externalPostgresql:
  host: db.example.com
  password: x
aiProxy:
  livenessProbe:
    periodSeconds: 17
  startupProbe:
    enabled: true
YAML
cat > "$WORK_DIR/custom.yaml" <<'YAML'
aiProxy:
  livenessProbe:
    enabled: false
  readinessProbe:
    enabled: false
  startupProbe:
    enabled: false
  customLivenessProbe:
    tcpSocket:
      port: http
    periodSeconds: 11
  customReadinessProbe:
    httpGet:
      path: /custom/ready
      port: http
  customStartupProbe:
    exec:
      command: ["true"]
YAML

render() {
  local name="$1"
  shift
  helm template carto . -n test -f "$WORK_DIR/ai.yaml" "$@" > "$WORK_DIR/$name.rendered"
}

render plain
render replicated --set replicated.enabled=true
render custom -f "$WORK_DIR/custom.yaml"

python3 - "$WORK_DIR" <<'PY'
import sys, yaml

work = sys.argv[1]
failures = []

def check(cond, msg):
    if not cond:
        failures.append(msg)

def deployment(case):
    docs = [d for d in yaml.safe_load_all(open(f"{work}/{case}.rendered")) if d]
    return next(d for d in docs if d["kind"] == "Deployment" and d["metadata"]["labels"].get("app.kubernetes.io/component") == "aiproxy")

def container(dep):
    return next(c for c in dep["spec"]["template"]["spec"]["containers"] if c["name"] == "aiproxy")

for case in ("plain", "replicated"):
    dep = deployment(case)
    c = container(dep)
    check("probe-test-master-key" not in yaml.safe_dump(dep), f"{case}: master key rendered in the aiproxy Deployment")
    for probe, path in (("livenessProbe", "/health/liveliness"), ("readinessProbe", "/health/readiness"), ("startupProbe", "/health/liveliness")):
        get = (c.get(probe) or {}).get("httpGet")
        check(get == {"path": path, "port": "http"}, f"{case}: {probe} httpGet is {get}")
    check(c["livenessProbe"].get("periodSeconds") == 17, f"{case}: livenessProbe periodSeconds is {c['livenessProbe'].get('periodSeconds')}")
    check(c["readinessProbe"].get("failureThreshold") == 5, f"{case}: readinessProbe failureThreshold is {c['readinessProbe'].get('failureThreshold')}")

c = container(deployment("custom"))
check(c.get("livenessProbe") == {"tcpSocket": {"port": "http"}, "periodSeconds": 11}, f"custom: livenessProbe is {c.get('livenessProbe')}")
check(c.get("readinessProbe") == {"httpGet": {"path": "/custom/ready", "port": "http"}}, f"custom: readinessProbe is {c.get('readinessProbe')}")
check(c.get("startupProbe") == {"exec": {"command": ["true"]}}, f"custom: startupProbe is {c.get('startupProbe')}")

if failures:
    print("\n".join("FAIL " + f for f in failures))
    sys.exit(1)
print("aiproxy probes: all checks passed")
PY
