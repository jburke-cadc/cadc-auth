{{/*
Expand the name of the chart.
*/}}
{{- define "keycloak.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "keycloak.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Chart and version labels.
*/}}
{{- define "keycloak.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "keycloak.labels" -}}
helm.sh/chart: {{ include "keycloak.chart" . }}
{{ include "keycloak.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "keycloak.selectorLabels" -}}
app.kubernetes.io/name: {{ include "keycloak.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Service account name
*/}}
{{- define "keycloak.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "keycloak.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Secret name for admin and database credentials
*/}}
{{- define "keycloak.secretName" -}}
{{- if .Values.auth.existingSecret }}
{{- .Values.auth.existingSecret }}
{{- else }}
{{- include "keycloak.fullname" . }}
{{- end }}
{{- end }}

{{/*
Database password secret name
*/}}
{{- define "keycloak.dbSecretName" -}}
{{- if .Values.database.existingSecret }}
{{- .Values.database.existingSecret }}
{{- else }}
{{- include "keycloak.secretName" . }}
{{- end }}
{{- end }}

{{/*
Database password secret key
*/}}
{{- define "keycloak.dbPasswordKey" -}}
{{- if .Values.database.existingSecret -}}
{{- .Values.database.existingSecretKey -}}
{{- else -}}
KC_DB_PASSWORD
{{- end -}}
{{- end }}

{{/*
ConfigMap name created for realmImport.files
*/}}
{{- define "keycloak.realmImportConfigMapName" -}}
{{- printf "%s-realm-import" (include "keycloak.fullname" .) }}
{{- end }}

{{/*
Name of the ConfigMap or Secret mounted for realm import
*/}}
{{- define "keycloak.realmImportSourceName" -}}
{{- if .Values.realmImport.existingSecret -}}
{{- .Values.realmImport.existingSecret -}}
{{- else if .Values.realmImport.existingConfigMap -}}
{{- .Values.realmImport.existingConfigMap -}}
{{- else -}}
{{- include "keycloak.realmImportConfigMapName" . -}}
{{- end -}}
{{- end }}

{{/*
Whether embedded-DB persistence is active (PVC mount for /opt/keycloak/data).
*/}}
{{- define "keycloak.persistence.enabled" -}}
{{- and .Values.persistence.enabled (not .Values.database.enabled) -}}
{{- end }}

{{/*
PersistentVolumeClaim name for embedded Keycloak data.
*/}}
{{- define "keycloak.pvcName" -}}
{{- if .Values.persistence.existingClaim -}}
{{- .Values.persistence.existingClaim -}}
{{- else -}}
{{- printf "%s-data" (include "keycloak.fullname" .) -}}
{{- end -}}
{{- end }}

{{/*
Whether POSIX / UMS features are enabled.
*/}}
{{- define "keycloak.posix.enabled" -}}
{{- .Values.posix.enabled -}}
{{- end }}

{{/*
Secret name for POSIX / OIDC / GMS client credentials.
*/}}
{{- define "keycloak.posixSecretName" -}}
{{- if .Values.secrets.existingSecret -}}
{{- .Values.secrets.existingSecret -}}
{{- else -}}
{{- printf "%s-posix" (include "keycloak.fullname" .) -}}
{{- end -}}
{{- end }}

{{/*
Secret name for SKAIAM IdP client credentials.
*/}}
{{- define "keycloak.skaiamSecretName" -}}
{{- if .Values.secrets.skaiamExistingSecret -}}
{{- .Values.secrets.skaiamExistingSecret -}}
{{- else -}}
{{- include "keycloak.posixSecretName" . -}}
{{- end -}}
{{- end }}

{{/*
ConfigMap name for keycloak.conf (POSIX SPI settings).
*/}}
{{- define "keycloak.keycloakConfConfigMapName" -}}
{{- printf "%s-keycloak-conf" (include "keycloak.fullname" .) -}}
{{- end }}

{{/*
ConfigMap name for UMS master-realm import.
*/}}
{{- define "keycloak.umsRealmConfigMapName" -}}
{{- printf "%s-ums-realm" (include "keycloak.fullname" .) -}}
{{- end }}

{{/*
Public base URL for POSIX REST; falls back to keycloak.hostname when unset.
*/}}
{{- define "keycloak.posixPublicBaseUrl" -}}
{{- if .Values.posix.publicBaseUrl -}}
{{- .Values.posix.publicBaseUrl -}}
{{- else -}}
{{- .Values.keycloak.hostname -}}
{{- end -}}
{{- end }}
