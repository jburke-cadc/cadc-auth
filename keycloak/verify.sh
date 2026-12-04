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
if echo "$baseline" | grep -E -q 'posix-client-secret|keycloak-conf|ums-realm|SKAIAM_CLIENT|POSIX_CLIENT|--import-realm|master-realm\.json'; then
  fail "unexpected POSIX artifacts with defaults"
fi
pass "no POSIX artifacts"

echo "======== baseline: platform & security retained ========"
echo "$baseline" | grep -q 'kind: PersistentVolumeClaim' || fail "missing PVC"
echo "$baseline" | grep -q 'ingressClassName: traefik' || fail "missing Traefik ingress"
echo "$baseline" | grep -q 'cadc-keycloak:26\.7\.3' || fail "unexpected image"
if echo "$baseline" | grep -q 'secretName: ca-bundle'; then
  fail "truststore should be disabled by default"
fi
echo "$baseline" | grep -q 'containerPort: 9000' || fail "missing management port"
echo "$baseline" | grep -q 'kind: ServiceAccount' || fail "missing ServiceAccount"
echo "$baseline" | grep -q 'serviceAccountName: keycloak' || fail "missing serviceAccountName in Deployment"
echo "$baseline" | grep -q 'automountServiceAccountToken: false' || fail "missing automountServiceAccountToken: false"
echo "$baseline" | grep -q 'runAsNonRoot: true' || fail "missing runAsNonRoot in Pod securityContext"
echo "$baseline" | grep -q 'runAsUser: 1000' || fail "missing runAsUser in Pod securityContext"
echo "$baseline" | grep -q 'runAsGroup: 1000' || fail "missing runAsGroup in Pod securityContext"
echo "$baseline" | grep -q 'fsGroup: 1000' || fail "missing fsGroup in Pod securityContext"
echo "$baseline" | grep -q 'allowPrivilegeEscalation: false' || fail "missing allowPrivilegeEscalation in container securityContext"
if echo "$baseline" | grep -q 'kind: NetworkPolicy'; then
  fail "NetworkPolicy should be disabled by default"
fi
pass "PVC, Traefik, image, ServiceAccount, securityContexts, no default truststore dependency"

echo "======== truststore overlay ========"
ts="$(helm template keycloak "$CHART" --set truststore.enabled=true)"
echo "$ts" | grep -q 'name: KC_TRUSTSTORE_PATHS' || fail "missing KC_TRUSTSTORE_PATHS env when truststore enabled"
echo "$ts" | grep -q 'name: truststore' || fail "missing truststore volume/mount when truststore enabled"
echo "$ts" | grep -q 'secretName: ca-bundle' || fail "missing ca-bundle secretName when truststore enabled"
echo "$ts" | grep -q 'mountPath: /opt/keycloak/conf/truststores' || fail "missing truststore mountPath"
pass "truststore rendered when enabled"

echo "======== networkpolicy overlay ========"
netpol="$(helm template keycloak "$CHART" --set networkPolicy.enabled=true)"
echo "$netpol" | grep -q 'kind: NetworkPolicy' || fail "missing NetworkPolicy when enabled"
echo "$netpol" | grep -q 'port: 8080' || fail "missing HTTP port in NetworkPolicy"
echo "$netpol" | grep -q 'port: 9000' || fail "missing management port in NetworkPolicy"
echo "$netpol" | grep -q 'port: 53' || fail "missing DNS port in NetworkPolicy"
echo "$netpol" | grep -q 'port: 5432' || fail "missing DB port in NetworkPolicy"
pass "NetworkPolicy rendered with ingress & egress rules"

echo "======== localhost overlay ========"
if helm template keycloak "$CHART" -f "$CHART/localhost-values.yaml" | grep -q 'kind: Ingress'; then
  fail "localhost overlay should omit Ingress"
fi
pass "localhost has no Ingress"

echo "======== ums-values overlay ========"
ums="$(helm template keycloak "$CHART" -f "$CHART/ums-values.yaml")"
echo "$ums" | grep -q 'name: keycloak-keycloak-conf' || fail "missing keycloak-conf ConfigMap"
echo "$ums" | grep -q 'name: keycloak-ums-realm' || fail "missing ums-realm ConfigMap"
echo "$ums" | grep -q 'name: keycloak-posix' || fail "missing posix Secret"
echo "$ums" | grep -q -- '--import-realm' || fail "missing --import-realm"
echo "$ums" | grep -q 'POSIX_CLIENT_SECRET' || fail "missing POSIX_CLIENT_SECRET env"
echo "$ums" | grep -q 'mountPath: /opt/keycloak/conf/keycloak.conf' || fail "missing conf mount"
echo "$ums" | grep -q 'master-realm.json' || fail "missing realm mount"
echo "$ums" | grep -q 'kind: PersistentVolumeClaim' || fail "PVC dropped with ums overlay"
echo "$ums" | grep -q 'ingressClassName: traefik' || fail "Traefik dropped with ums overlay"
pass "ums overlay renders POSIX + platform"

echo "======== validation fails ========"
if helm template keycloak "$CHART" --set truststore.enabled=true --set truststore.secretName="" >/dev/null 2>&1; then
  fail "truststore enabled without secretName should fail"
fi
pass "truststore requires secretName when enabled"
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
echo "$notes" | grep -q 'POSIX / UMS is enabled' || fail "NOTES missing POSIX section"
pass "NOTES include POSIX section"

echo "======== ALL CHECKS PASSED ========"
