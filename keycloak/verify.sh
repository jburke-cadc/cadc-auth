#!/usr/bin/env bash
# Phase 7 chart verification matrix (render-time only; no cluster required).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHART="${ROOT}/keycloak"
cd "$ROOT"

pass() { echo "OK: $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

echo "======== helm lint ========"
helm lint "$CHART"

echo "======== baseline: no POSIX artifacts ========"
baseline="$(helm template keycloak "$CHART")"
if echo "$baseline" | rg -q 'posix-client-secret|keycloak-conf|ums-realm|SKAIAM_CLIENT|POSIX_CLIENT|--import-realm|master-realm\.json'; then
  fail "unexpected POSIX artifacts with defaults"
fi
pass "no POSIX artifacts"

echo "======== baseline: platform retained ========"
echo "$baseline" | rg -q 'kind: PersistentVolumeClaim' || fail "missing PVC"
echo "$baseline" | rg -q 'ingressClassName: traefik' || fail "missing Traefik ingress"
echo "$baseline" | rg -q 'cadc-keycloak:26\.7\.3' || fail "unexpected image"
echo "$baseline" | rg -q 'secretName: ca-bundle' || fail "missing truststore volume"
echo "$baseline" | rg -q 'containerPort: 9000' || fail "missing management port"
pass "PVC, Traefik, image, truststore, management port"

echo "======== localhost overlay ========"
if helm template keycloak "$CHART" -f "$CHART/localhost-values.yaml" | rg -q 'kind: Ingress'; then
  fail "localhost overlay should omit Ingress"
fi
pass "localhost has no Ingress"

echo "======== ums-values overlay ========"
ums="$(helm template keycloak "$CHART" -f "$CHART/ums-values.yaml")"
echo "$ums" | rg -q 'name: keycloak-keycloak-conf' || fail "missing keycloak-conf ConfigMap"
echo "$ums" | rg -q 'name: keycloak-ums-realm' || fail "missing ums-realm ConfigMap"
echo "$ums" | rg -q 'name: keycloak-posix' || fail "missing posix Secret"
echo "$ums" | rg -q -- '--import-realm' || fail "missing --import-realm"
echo "$ums" | rg -q 'POSIX_CLIENT_SECRET' || fail "missing POSIX_CLIENT_SECRET env"
echo "$ums" | rg -q 'mountPath: /opt/keycloak/conf/keycloak.conf' || fail "missing conf mount"
echo "$ums" | rg -q 'master-realm.json' || fail "missing realm mount"
echo "$ums" | rg -q 'kind: PersistentVolumeClaim' || fail "PVC dropped with ums overlay"
echo "$ums" | rg -q 'ingressClassName: traefik' || fail "Traefik dropped with ums overlay"
echo "$ums" | rg -q 'secretName: ca-bundle' || fail "truststore dropped with ums overlay"
pass "ums overlay renders POSIX + platform"

echo "======== validation fails ========"
if helm template keycloak "$CHART" --set posix.enabled=true --set posix.uidRange.max=2500000000 --set posix.gidMapping.min=2000000000 >/dev/null 2>&1; then
  fail "uid/gid overlap should fail"
fi
pass "uid/gid overlap fails"

if helm template keycloak "$CHART" --set posix.enabled=true --set posix.gidMapping.enabled=true >/dev/null 2>&1; then
  fail "gidMapping.gmsAuthority should be required"
fi
pass "gmsAuthority required"

if helm template keycloak "$CHART" --set posix.enabled=true --set secrets.create=false >/dev/null 2>&1; then
  fail "posix without secrets.create/existingSecret should fail"
fi
pass "posix requires secrets.create or existingSecret"

echo "======== NOTES (dry-run) ========"
notes="$(helm install keycloak "$CHART" -f "$CHART/ums-values.yaml" --dry-run --debug 2>/dev/null || true)"
echo "$notes" | rg -q 'POSIX / UMS is enabled' || fail "NOTES missing POSIX section"
pass "NOTES include POSIX section"

echo "======== ALL CHECKS PASSED ========"
