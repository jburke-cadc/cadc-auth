# Keycloak Helm Chart

Minimal Helm chart to deploy [Keycloak](https://www.keycloak.org/) on Kubernetes. By default Keycloak uses its embedded (`dev-file`) database. External PostgreSQL is optional via `database.enabled: true`.

The default runtime is **Keycloak 26.7.3** with the SKAO `ums-keycloak-posix` provider (see [`Dockerfile`](Dockerfile)). The chart `appVersion` and `image.tag` stay pinned to that Keycloak version until a matching newer POSIX JAR is available.

## Build the image

Default `image.repository` is `cadc-keycloak` (not on Quay). Build and make it available to the cluster **before** `helm install`, or override `image.*`.

```bash
docker build -t cadc-keycloak:26.7.3 -f keycloak/Dockerfile keycloak/
```

Optional build args (must stay aligned with each other and with `Chart.yaml` `appVersion`):

```bash
docker build -t cadc-keycloak:26.7.3 \
  --build-arg KC_VERSION=26.7.3 \
  --build-arg POSIX_JAR_VERSION=26.7.3.0 \
  -f keycloak/Dockerfile keycloak/
```

Publish or load into the cluster, for example:

```bash
# local kind
kind load docker-image cadc-keycloak:26.7.3

# or tag/push to your registry, then set image.repository accordingly
docker tag cadc-keycloak:26.7.3 registry.example/cadc-keycloak:26.7.3
docker push registry.example/cadc-keycloak:26.7.3
```

This image is a **26.7.3** runtime. Do not point it at a cluster that already ran Keycloak **26.8.x** against the same database without a tested downgrade path.

To run stock Keycloak without the POSIX JAR:

```yaml
image:
  repository: quay.io/keycloak/keycloak
  tag: "26.7.3"
```

## Create a namespace
kubectl create namespace cadc-auth

## Keycloak

```bash
helm install keycloak ./keycloak \
  --namespace cadc-auth
```

Or use a values overlay:

```bash
helm install keycloak ./keycloak \
  --namespace cadc-auth \
  -f keycloak/localhost-values.yaml
```

If `auth.adminPassword` is omitted and no existing secret is provided, the chart generates a random password and stores it in a Kubernetes Secret. On upgrade, existing generated passwords are preserved. When `database.enabled` is true and `database.password` is omitted (with no existing DB secret), the DB password is generated the same way.

### Local without Traefik

Install Keycloak with the localhost overlay (skips Ingress; use port-forward). Uses the embedded database by default:

```bash
helm install keycloak ./keycloak \
  --namespace cadc-auth \
  -f keycloak/localhost-values.yaml

kubectl -n cadc-auth port-forward svc/keycloak 8080:80
```

Then open `http://localhost:8080/keycloak`.

### Realm import

Import realm JSON at startup with `--import-realm` (files mounted at `/opt/keycloak/data/import`). See [Keycloak import/export](https://www.keycloak.org/server/importExport).

If a realm already exists, Keycloak **skips** the import. To overwrite, run `kc.sh import` separately while the server is stopped (not handled by this chart).

Enable via values overlay — either inline files (chart creates a ConfigMap) or an existing ConfigMap/Secret:

```yaml
realmImport:
  enabled: true
  files:
    cadc.json: |
      {
        "realm": "cadc",
        "enabled": true
      }
```

```bash
helm upgrade --install keycloak ./keycloak \
  --namespace cadc-auth \
  -f keycloak/localhost-values.yaml \
  -f my-realm-import.yaml
```

Use `realmImport.existingConfigMap` or `realmImport.existingSecret` for large exports or JSON that contains credentials (ConfigMaps are limited to ~1Mi). Keys in the ConfigMap/Secret must be `*.json` filenames.

LDAP User Federation and attribute mappers belong in the realm JSON (not Helm `KC_*` env vars). Example mapper shape inside the LDAP provider:

```json
{
  "name": "email",
  "providerId": "user-attribute-ldap-mapper",
  "config": {
    "ldap.attribute": ["mail"],
    "user.model.attribute": ["email"],
    "is.mandatory.in.ldap": ["true"]
  }
}
```

### Truststore (LDAP / outbound TLS)

To load custom CA PEMs, configure `truststore.enabled: true` and specify a Secret name (defaults to `ca-bundle`). The chart mounts the certificates at `/opt/keycloak/conf/truststores` and sets `KC_TRUSTSTORE_PATHS` to that directory:

```yaml
truststore:
  enabled: true
  secretName: ca-bundle
  mountPath: /opt/keycloak/conf/truststores
```

Create the Secret in the release namespace before install (chart does not create it):

```bash
kubectl create secret generic ca-bundle \
  --from-file=ca-bundle.pem=./your-ca.pem \
  -n cadc-auth
```

Any `*.pem` / cert keys in the Secret are loaded. For LDAPS, set the LDAP provider **Use Truststore SPI** to `ldapsOnly` (or always). Custom arbitrary volumes and env vars can still be passed via `keycloak.extraEnv`, `keycloak.extraVolumes`, and `keycloak.extraVolumeMounts`.

## Embedded database persistence

When `database.enabled` is false, Keycloak uses its embedded (`dev-file`) database under `/opt/keycloak/data`. By default the chart creates a PVC and mounts it there so realms and config survive restarts:

```yaml
persistence:
  enabled: true
  size: 1Gi
  accessModes:
    - ReadWriteOnce
```

Use `replicas: 1` with `ReadWriteOnce`. Set `persistence.existingClaim` to reuse a claim, or `persistence.enabled: false` for ephemeral data. Persistence is skipped automatically when `database.enabled: true`.

## Optional PostgreSQL

For production, point Keycloak at an existing PostgreSQL instance reachable from the cluster and enable external database settings:

```yaml
database:
  enabled: true
  host: postgres.example.svc.cluster.local
  name: auth
  username: admin
  password: pw-admin
  schema: keycloak
```

```bash
helm upgrade --install keycloak ./keycloak \
  --namespace cadc-auth \
  -f my-database-values.yaml
```

If you use a non-default schema (default `database.schema: keycloak`), create that schema in PostgreSQL before Keycloak starts; this chart does not create it.

## Enable POSIX / UMS

Values under `posix`, `secrets`, and `realmImport.ums` configure the SKAO POSIX account extension and UMS realm (SKAIAM IdP, `posix-client` / `oidc-exchange` / `oidc-agent`).

### Quick start with the overlay

1. Build and load/push `cadc-keycloak:26.7.3` (see [Build the image](#build-the-image)).
2. Ensure CA Secret `ca-bundle` exists if you enable `truststore.enabled: true`.
3. Fill SKAIAM / IAM URLs and client credentials in [`ums-values.yaml`](ums-values.yaml) (or point `secrets.existingSecret` at a Vault-managed Secret).
4. Install:

```bash
helm upgrade --install keycloak ./keycloak \
  --namespace cadc-auth \
  -f keycloak/ums-values.yaml
```

Local port-forward without Ingress:

```bash
helm upgrade --install keycloak ./keycloak \
  --namespace cadc-auth \
  -f keycloak/localhost-values.yaml \
  -f keycloak/ums-values.yaml
```

(`localhost-values.yaml` includes a commented POSIX snippet; prefer `ums-values.yaml` for a full enablement set.)

### What gets wired

When `posix.enabled: true`, the chart:

- Renders ConfigMap `*-keycloak-conf` and mounts it at `/opt/keycloak/conf/keycloak.conf`
- Renders ConfigMap `*-ums-realm` and mounts `master-realm.json` under `/opt/keycloak/data/import/`
- Passes `--import-realm` and injects client/IdP env from the POSIX Secret
- Creates Secret `*-posix` when `secrets.create: true` and `secrets.existingSecret` is empty

Do **not** set `realmImport.enabled: true` together with `posix.enabled`; the generic import directory mount shadows the UMS file mount.

Compared with the SKA `ums` chart: SPI settings are under `posix.*` (not `keycloak.*`); IdP/client realm fields are under `realmImport.ums.*`.

### Secrets and CA

```bash
# Truststore CA (when truststore.enabled: true)
kubectl create secret generic ca-bundle \
  --from-file=ca-bundle.pem=./your-ca.pem \
  -n cadc-auth

# Or bring your own POSIX/IdP secret and set secrets.existingSecret / secrets.create: false
kubectl create secret generic keycloak-posix \
  --from-literal=posix-client-secret=... \
  --from-literal=oidc-exchange-client-secret=... \
  --from-literal=skaiam-client-id=... \
  --from-literal=skaiam-client-secret=... \
  -n cadc-auth
```

`secrets.*` is independent of `auth.existingSecret` (admin) and `realmImport.existingSecret` (generic realm JSON). With `posix.enabled`, the chart **requires** `secrets.create: true` or `secrets.existingSecret` (otherwise `helm template` / install fails). Keep `posix.uidRange` and `posix.gidMapping` half-open ranges non-overlapping when GID mapping is enabled.

Embedded DB data persists on the chart PVC when `persistence.enabled: true` (default) and `database.enabled: false`. Existing realms are not re-imported on upgrade; wipe the PVC or import offline to replace an already-imported UMS realm.

Further SKA UMS behaviour (GID mapping, SKAIAM setup, token claims) is documented upstream in [ska-src-ugm-keycloak-deployment](https://gitlab.com/ska-telescope/src/src-ugm/ska-src-ugm-keycloak-deployment) (`docs/GID-Mapping.md`, `docs/INDIGO-IAM-SKAIAM-Setup.md`, `docs/POSIX-Token-Claims.md`, `docs/Service-Token.md`).

## Configuration

| Value | Default | Description |
|---|---|---|
| `image.repository` | `cadc-keycloak` | Image from chart `Dockerfile` (KC + POSIX JAR) |
| `image.tag` | `26.7.3` | Must match Keycloak runtime / POSIX JAR |
| `ingress.hostname` | `dev.canfar.net` | Public hostname |
| `ingress.className` | `traefik` | IngressClass |
| `ingress.management.enabled` | `false` | Expose health/metrics via Traefik port 9000 |
| `service.port` | `80` | Service port (Traefik backend) |
| `service.targetPort` | `8080` | Keycloak HTTP container port |
| `service.managementPort` | `9000` | Keycloak management/health port |
| `persistence.enabled` | `true` | PVC for embedded DB data (ignored if `database.enabled`) |
| `persistence.size` | `1Gi` | PVC size when the chart creates the claim |
| `persistence.existingClaim` | `""` | Use an existing PVC instead of creating one |
| `database.enabled` | `false` | Use external PostgreSQL (`true`) or Keycloak embedded DB (`false`) |
| `database.host` | `postgresql` | External PostgreSQL hostname; required when `database.enabled` is true |
| `keycloak.hostname` | `https://dev.canfar.net/keycloak` | Keycloak public hostname URL |
| `keycloak.proxyHeaders` | `xforwarded` | Reverse proxy header mode |
| `keycloak.extraEnv` | `[]` | Extra container environment variables |
| `keycloak.extraVolumes` | `[]` | Extra pod volumes |
| `keycloak.extraVolumeMounts` | `[]` | Extra container volume mounts |
| `truststore.enabled` | `false` | Enable mounting custom CA truststore secret |
| `truststore.secretName` | `ca-bundle` | Secret containing CA PEM files |
| `truststore.mountPath` | `/opt/keycloak/conf/truststores` | Mount path for CA PEM files |
| `posix.enabled` | `false` | Render POSIX keycloak.conf + UMS realm ConfigMaps |
| `posix.publicBaseUrl` | `""` | Public base URL for POSIX REST |
| `posix.realm` | `master` | Realm name for POSIX SPI / UMS import |
| `posix.uidRange.min` / `max` | `10000` / `2000000000` | POSIX UID allocation range (half-open) |
| `posix.gidMapping.enabled` | `false` | Enable `/gid` group mapping |
| `secrets.create` | `false` | Create posix/oidc/skaiam Secret when `posix.enabled` (standalone helm) |
| `secrets.existingSecret` | `""` | Existing Secret for client/IdP credentials (not admin/`realmImport`) |
| `realmImport.enabled` | `false` | Mount realm JSON and pass `--import-realm` |
| `realmImport.files` | `{}` | Map of `*.json` filename → realm JSON (creates ConfigMap) |
| `realmImport.existingConfigMap` | `""` | Mount an existing ConfigMap instead of `files` |
| `realmImport.existingSecret` | `""` | Mount an existing Secret instead of `files` |
| `realmImport.ums.*` | (see values) | UMS master-realm / SKAIAM IdP settings |

Traefik terminates HTTPS and forwards HTTP to the Keycloak Service on port 80. Management endpoints (`/health/*`, `/metrics`) are reachable at `http://<ingress.hostname>:9000/` via Traefik's management entrypoint when `ingress.management.enabled` is true.

## Upgrade

```bash
helm upgrade keycloak ./keycloak \
  --namespace cadc-auth
```

## Uninstall

```bash
helm uninstall keycloak --namespace cadc-auth
```

## Verify locally

Run the render-time verification matrix (no cluster required):

```bash
./keycloak/verify.sh
```

Manual equivalents:

```bash
helm lint ./keycloak

# Baseline: no POSIX resources; PVC + Traefik + ServiceAccount retained
helm template keycloak ./keycloak
helm template keycloak ./keycloak | rg 'posix-client-secret|keycloak-conf|SKAIAM' || echo none

# Localhost: no Ingress
helm template keycloak ./keycloak -f keycloak/localhost-values.yaml

# POSIX / UMS overlay: conf + realm ConfigMaps, posix Secret, mounts, --import-realm
helm template keycloak ./keycloak -f keycloak/ums-values.yaml
```

Cluster smoke (after image load / push and CA + secrets): install with `-f keycloak/ums-values.yaml`, confirm realm import, SKAIAM login if configured, and `/realms/master/posix/uid` with a `posix-client` token.
