{{/* vim: set filetype=helm: */}}

{{/*
Return the version of the chart without removing `-*` from the version
*/}}
{{- define "chart.version" -}}
{{- regexReplaceAll "-*" .Chart.Version "" -}}
{{- end -}}

{{/*
Get the user defined LoadBalancerIP for this release.
Note, returns 127.0.0.1 if using ClusterIP.
*/}}
{{- define "carto.serviceIP" -}}
{{- if eq .Values.router.service.type "ClusterIP" -}}
127.0.0.1
{{- else -}}
{{- .Values.router.service.loadBalancerIP | default "" -}}
{{- end -}}
{{- end -}}

{{/*
Gets the host to be used for this application.
If not using ClusterIP, or if a host or LoadBalancerIP is not defined, the value will be empty.
*/}}
{{- define "carto.baseUrl" -}}
{{- $host := include "carto.serviceIP" . -}}

{{- $port := "" -}}
{{- $servicePortString := printf "%v" .Values.router.service.ports.http -}}
{{- if and (ne $servicePortString "80") (ne $servicePortString "443") -}}
{{- $port = printf ":%s" $servicePortString -}}
{{- end -}}

{{- $defaultUrl := "" -}}
{{- if $host -}}
{{- $defaultUrl = printf "%s%s" $host $port -}}
{{- end -}}

{{- default $defaultUrl (printf "%s" .Values.appConfigValues.selfHostedDomain) -}}
{{- end -}}

{{/*
Association between env secret and path of the secret in values.yaml
*/}}
{{- define "carto._utils.secretAssociation" -}}
BIGQUERY_OAUTH2_CLIENT_SECRET: appSecrets.bigqueryOauth2ClientSecret
CARTO_SELFHOSTED_INSTANCE_ID: cartoSecrets.instanceId
ENCRYPTION_SECRET_KEY: cartoSecrets.encryptionSecretKey
IMPORT_ACCESSKEYID: appSecrets.awsAccessKeyId
IMPORT_AWS_ACCESS_KEY_ID: appSecrets.importAwsAccessKeyId
IMPORT_AWS_SECRET_ACCESS_KEY: appSecrets.importAwsSecretAccessKey
IMPORT_JWT_SECRET: cartoSecrets.jwtApiSecret
IMPORT_SECRETACCESSKEY: appSecrets.awsAccessKeySecret
IMPORT_STORAGE_ACCESSKEY: appSecrets.azureStorageAccessKey
GITBOOK_API_TOKEN: cartoSecrets.gitbookApiToken
EXPORTS_S3_BUCKET_ACCESS_KEY_ID: appSecrets.exportAwsAccessKeyId
EXPORTS_S3_BUCKET_SECRET_ACCESS_KEY: appSecrets.exportAwsSecretAccessKey
GOOGLE_MAPS_API_KEY: appSecrets.googleMapsApiKey
LDS_JWT_SECRET: cartoSecrets.jwtApiSecret
LDS_PROVIDER_HERE_API_KEY: appSecrets.ldsHereApiKey
LDS_PROVIDER_MAPBOX_API_KEY: appSecrets.ldsMapboxApiKey
LDS_PROVIDER_TOMTOM_API_KEY: appSecrets.ldsTomTomApiKey
LDS_PROVIDER_GOOGLE_API_KEY: appSecrets.ldsGoogleApiKey
LDS_PROVIDER_TRAVELTIME_API_KEY: appSecrets.ldsTravelTimeApiKey
LDS_PROVIDER_TRAVELTIME_APP_ID: appSecrets.ldsTravelTimeAppId
LAUNCHDARKLY_SDK_KEY: cartoSecrets.launchDarklySdkKey
MAPS_API_V3_JWT_SECRET: cartoSecrets.jwtApiSecret
OTEL_EXPORTER_OTLP_HEADERS: appSecrets.openTelemetryHeaders
REACT_APP_VITALLY_TOKEN: cartoSecrets.vitallyToken
VARNISH_DEBUG_SECRET: cartoSecrets.varnishDebugSecret
VARNISH_PURGE_SECRET: cartoSecrets.varnishPurgeSecret
WORKSPACE_IMPORTS_ACCESSKEYID: appSecrets.awsAccessKeyId
WORKSPACE_IMPORTS_SECRETACCESSKEY: appSecrets.awsAccessKeySecret
WORKSPACE_IMPORTS_STORAGE_ACCESSKEY: appSecrets.azureStorageAccessKey
WORKSPACE_JWT_SECRET: cartoSecrets.jwtApiSecret
WORKSPACE_LITELLM_API_KEY: cartoSecrets.litellmMasterKey
WORKSPACE_THUMBNAILS_ACCESSKEYID: appSecrets.awsAccessKeyId
WORKSPACE_THUMBNAILS_SECRETACCESSKEY: appSecrets.awsAccessKeySecret
WORKSPACE_THUMBNAILS_STORAGE_ACCESSKEY: appSecrets.azureStorageAccessKey
LITELLM_JWT_SECRET: cartoSecrets.jwtApiSecret
LITELLM_MASTER_KEY: cartoSecrets.litellmMasterKey
LITELLM_SALT_KEY: cartoSecrets.litellmSaltKey
AI_OPENAI_API_KEY: cartoSecrets.litellmMasterKey
GEMINI_API_KEY: cartoSecrets.geminiApiKey
CARTO_INTERNAL_SERVICE_TOKEN: cartoSecrets.authApiInternalServiceToken
CARTO_SMTP_PASSWORD: appSecrets.smtpPassword
NATS_AUTH_TOKEN: cartoSecrets.natsAuthToken
{{- end -}}

{{/*
Generate secret file content for a variable if a existingSecret.name is not provided
*/}}
{{- define "carto._utils.generateSecretObject" -}}
{{- $var := .var -}}
{{- $context := .context -}}
{{- $mapSecrets := include "carto._utils.secretAssociation" . | fromYaml -}}
{{- $key := get $mapSecrets $var -}}
{{- $secretGroupName := regexReplaceAll "\\..*" $key "" -}}
{{- $secretEntryName := regexReplaceAll ".*\\." $key "" -}}
{{- $secretGroup := get $context.Values $secretGroupName -}}
{{- $secretEntry := get $secretGroup $secretEntryName -}}
{{- $secretValue := $secretEntry.value -}}
{{- $secretExistingName := $secretEntry.existingSecret.name -}}
{{- $secretExistingKey := $secretEntry.existingSecret.key -}}

{{/*
{{ get $mapSecrets $key }}({{ $key }})={{ $secretValue }}:{{ $secretExistingName }}:{{ $secretExistingKey }}:
*/}}
{{- if not $secretExistingName }}
{{ $var }}: {{ $secretValue | b64enc | quote }}  # {{ $key }}.value
{{- end }}
{{- end -}}

{{/*
Generate a secret file content for multiple variables
*/}}
{{- define "carto._utils.generateSecretObjects" -}}
{{- $vars := .vars -}}
{{- $context := .context -}}
{{- range $vars -}}
{{ include "carto._utils.generateSecretObject" (dict "var" . "context" $context ) }}
{{- end }}
{{- end -}}

{{/*
Generate the secret def of one secret to be used in pods definitions
*/}}
{{- define "carto._utils.generateSecretDef" -}}
{{- $var := .var -}}
{{- $context := .context -}}
{{- $mapSecrets := include "carto._utils.secretAssociation" . | fromYaml -}}
{{- $key := get $mapSecrets $var -}}
{{- $secretGroupName := regexReplaceAll "\\..*" $key "" -}}
{{- $secretEntryName := regexReplaceAll ".*\\." $key "" -}}
{{- $secretGroup := get $context.Values $secretGroupName -}}
{{- $secretEntry := get $secretGroup $secretEntryName -}}
{{- $secretValue := $secretEntry.value -}}
{{- $secretExistingName := $secretEntry.existingSecret.name -}}
{{- $secretExistingKey := $secretEntry.existingSecret.key -}}

{{/*
{{ get $mapSecrets $key }}({{ $key }})={{ $secretValue }}:{{ $secretExistingName }}:{{ $secretExistingKey }}:
*/}}
{{- if $secretExistingName }}
- name: {{ $var }}
  valueFrom:
    secretKeyRef:
      name: {{ $secretExistingName | quote }}  # {{ $key }}.existingSecret.name
      key: {{ $secretExistingKey | quote }}    # {{ $key }}.existingSecret.key
{{- end }}
{{- end -}}

{{/*
Generate the secret def to be used in pods definitions
*/}}
{{- define "carto._utils.generateSecretDefs" -}}
{{- $vars := .vars -}}
{{- $context := .context -}}
{{- range $vars -}}
{{ include "carto._utils.generateSecretDef" (dict "var" . "context" $context ) }}
{{- end }}
{{- end -}}

{{/*
As a replacement for "common.images.image" that forces you to set image.tag value
*/}}
{{- define "carto.images.image" -}}
{{- $registryName := .imageRoot.registry -}}
{{- $repositoryName := .imageRoot.repository -}}
{{- $tag := (coalesce .imageRoot.tag .Chart.AppVersion) | toString -}}
{{- /* Release candidate images are published as rc-<appVersion>. An explicit tag is used as given. */ -}}
{{- if and (not .imageRoot.tag) (regexMatch "-rc\\.[0-9]+$" $tag) -}}
{{- $tag = printf "rc-%s" $tag -}}
{{- end -}}
{{- if .global }}
    {{- if .global.imageRegistry }}
     {{- $registryName = .global.imageRegistry -}}
    {{- end -}}
{{- end -}}
{{- if $registryName }}
{{- printf "%s/%s:%s" $registryName $repositoryName $tag -}}
{{- else -}}
{{- printf "%s:%s" $repositoryName $tag -}}
{{- end -}}
{{- end -}}

{{/*
Return true if a `appSecrets.googleCloudStorageServiceAccountKey` is specified in any way
*/}}
{{- define "carto.googleCloudStorageServiceAccountKey.used" -}}
{{- if or (.Values.appSecrets.googleCloudStorageServiceAccountKey.existingSecret.name) (.Values.appSecrets.googleCloudStorageServiceAccountKey.value) }}
true
{{- end -}}
{{- end -}}

{{/*
Return the proper GCP Buckets Service Account Key Secret name
*/}}
{{- define "carto.googleCloudStorageServiceAccountKey.secretName" -}}
{{- if .Values.appSecrets.googleCloudStorageServiceAccountKey.existingSecret.name }}
{{- .Values.appSecrets.googleCloudStorageServiceAccountKey.existingSecret.name -}}
{{- else -}}
{{- printf "%s-gcp-buckets-service-account" (include "common.names.fullname" .) -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper GCP Buckets Service Account Key Secret key
*/}}
{{- define "carto.googleCloudStorageServiceAccountKey.secretKey" -}}
{{- if .Values.appSecrets.googleCloudStorageServiceAccountKey.existingSecret.key -}}
{{- .Values.appSecrets.googleCloudStorageServiceAccountKey.existingSecret.key -}}
{{- else -}}
{{- print "key.json" -}}
{{- end -}}
{{- end -}}

{{/*
Return the directory where the GCP Buckets Service Account Key Secret will  be mounted
*/}}
{{- define "carto.googleCloudStorageServiceAccountKey.secretMountDir" -}}
{{- print "/usr/src/certs/gcp-buckets-service-account" -}}
{{- end -}}

{{/*
Return the filename where the GCP Buckets Service Account Key Secret will be mounted
*/}}
{{- define "carto.googleCloudStorageServiceAccountKey.secretMountFilename" -}}
{{- print "key.json" -}}
{{- end -}}

{{/*
Return the absolute path where the GCP Buckets Service Account Key Secret will be mounted
*/}}
{{- define "carto.googleCloudStorageServiceAccountKey.secretMountAbsolutePath" -}}
{{- printf "%s/%s" (include "carto.googleCloudStorageServiceAccountKey.secretMountDir" .) (include "carto.googleCloudStorageServiceAccountKey.secretMountFilename" .) -}}
{{- end -}}

{{/*
Create the name of the service account to use for Carto common deployments to connect to google apis
*/}}
{{- define "carto.commonSA.serviceAccountName" -}}
{{- if .Values.commonBackendServiceAccount.create -}}
{{- printf "%s-common-backend" (.Chart.Name) | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{ default "default" .Values.commonBackendServiceAccount.name }}
{{- end -}}
{{- end -}}

{{/*
Check if any Pod Identity feature is enabled
Returns "true" if any Pod Identity feature is enabled, empty string otherwise
*/}}
{{- define "carto.podIdentity.enabled" -}}
{{- if or .Values.commonBackendServiceAccount.enableGCPWorkloadIdentity .Values.externalPostgresql.awsEksPodIdentityEnabled .Values.appConfigValues.awsEksPodIdentityBucketsEnabled -}}
true
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto lds-api full name
*/}}
{{- define "carto.ldsApi.fullname" -}}
{{- printf "%s-lds-api" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto lds-api image name
*/}}
{{- define "carto.ldsApi.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.ldsApi.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto lds-api ConfigMap name
*/}}
{{- define "carto.ldsApi.configmapName" -}}
{{- if .Values.ldsApi.existingConfigMap -}}
{{- .Values.ldsApi.existingConfigMap -}}
{{- else -}}
{{- include "carto.ldsApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto lds-api Secret name
*/}}
{{- define "carto.ldsApi.secretName" -}}
{{- if .Values.ldsApi.existingSecret -}}
{{- .Values.ldsApi.existingSecret -}}
{{- else -}}
{{- include "carto.ldsApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return Carto lds-api node options
*/}}
{{- define "carto.ldsApi.nodeOptions" -}}
{{- if eq (.Values.ldsApi.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.ldsApi.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.ldsApi.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.ldsApi.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto import-worker full name
*/}}
{{- define "carto.importWorker.fullname" -}}
{{- printf "%s-import-worker" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto import-worker image name
*/}}
{{- define "carto.importWorker.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.importWorker.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto import-worker ConfigMap name
*/}}
{{- define "carto.importWorker.configmapName" -}}
{{- if .Values.importWorker.existingConfigMap -}}
{{- .Values.importWorker.existingConfigMap -}}
{{- else -}}
{{- include "carto.importWorker.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto import-worker Secret name
*/}}
{{- define "carto.importWorker.secretName" -}}
{{- if .Values.importWorker.existingSecret -}}
{{- .Values.importWorker.existingSecret -}}
{{- else -}}
{{- include "carto.importWorker.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return Carto import-worker node options
*/}}
{{- define "carto.importWorker.nodeOptions" -}}
{{- if eq (.Values.importWorker.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.importWorker.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.importWorker.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.importWorker.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto import-api full name
*/}}
{{- define "carto.importApi.fullname" -}}
{{- printf "%s-import-api" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto import-api image name
*/}}
{{- define "carto.importApi.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.importApi.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto import-api ConfigMap name
*/}}
{{- define "carto.importApi.configmapName" -}}
{{- if .Values.importApi.existingConfigMap -}}
{{- .Values.importApi.existingConfigMap -}}
{{- else -}}
{{- include "carto.importApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto import-api Secret name
*/}}
{{- define "carto.importApi.secretName" -}}
{{- if .Values.importApi.existingSecret -}}
{{- .Values.importApi.existingSecret -}}
{{- else -}}
{{- include "carto.importApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return Carto import-api node options
*/}}
{{- define "carto.importApi.nodeOptions" -}}
{{- if eq (.Values.importApi.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.importApi.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.importApi.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.importApi.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto maps-api full name
*/}}
{{- define "carto.mapsApi.fullname" -}}
{{- printf "%s-maps-api" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto maps-api image name
*/}}
{{- define "carto.mapsApi.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.mapsApi.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto maps-api ConfigMap name
*/}}
{{- define "carto.mapsApi.configmapName" -}}
{{- if .Values.mapsApi.existingConfigMap -}}
{{- .Values.mapsApi.existingConfigMap -}}
{{- else -}}
{{- include "carto.mapsApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto maps-api Secret name
*/}}
{{- define "carto.mapsApi.secretName" -}}
{{- if .Values.mapsApi.existingSecret -}}
{{- .Values.mapsApi.existingSecret -}}
{{- else -}}
{{- include "carto.mapsApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return Carto maps-api node options
*/}}
{{- define "carto.mapsApi.nodeOptions" -}}
{{- if eq (.Values.mapsApi.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.mapsApi.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.mapsApi.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.mapsApi.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto public-events-api full name
*/}}
{{- define "carto.publicEventsApi.fullname" -}}
{{- printf "%s-public-events-api" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto public-events-api image name
*/}}
{{- define "carto.publicEventsApi.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.publicEventsApi.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto public-events-api ConfigMap name
*/}}
{{- define "carto.publicEventsApi.configmapName" -}}
{{- if .Values.publicEventsApi.existingConfigMap -}}
{{- .Values.publicEventsApi.existingConfigMap -}}
{{- else -}}
{{- include "carto.publicEventsApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto public-events-api Secret name
*/}}
{{- define "carto.publicEventsApi.secretName" -}}
{{- if .Values.publicEventsApi.existingSecret -}}
{{- .Values.publicEventsApi.existingSecret -}}
{{- else -}}
{{- include "carto.publicEventsApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return Carto public-events-api node options
*/}}
{{- define "carto.publicEventsApi.nodeOptions" -}}
{{- if eq (.Values.publicEventsApi.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.publicEventsApi.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.publicEventsApi.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.publicEventsApi.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto sql-worker full name
*/}}
{{- define "carto.sqlWorker.fullname" -}}
{{- printf "%s-sql-worker" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto sql-worker image name
*/}}
{{- define "carto.sqlWorker.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.sqlWorker.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto sql-worker ConfigMap name
*/}}
{{- define "carto.sqlWorker.configmapName" -}}
{{- if .Values.sqlWorker.existingConfigMap -}}
{{- .Values.sqlWorker.existingConfigMap -}}
{{- else -}}
{{- include "carto.sqlWorker.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto sql-worker Secret name
*/}}
{{- define "carto.sqlWorker.secretName" -}}
{{- if .Values.sqlWorker.existingSecret -}}
{{- .Values.sqlWorker.existingSecret -}}
{{- else -}}
{{- include "carto.sqlWorker.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return Carto sql-worker node options
*/}}
{{- define "carto.sqlWorker.nodeOptions" -}}
{{- if eq (.Values.sqlWorker.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.sqlWorker.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.sqlWorker.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.sqlWorker.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto workspace-subscriber full name
*/}}
{{- define "carto.workspaceSubscriber.fullname" -}}
{{- printf "%s-workspace-subscriber" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto workspace-subscriber image name
*/}}
{{- define "carto.workspaceSubscriber.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.workspaceSubscriber.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto workspace-subscriber ConfigMap name
*/}}
{{- define "carto.workspaceSubscriber.configmapName" -}}
{{- if .Values.workspaceSubscriber.existingConfigMap -}}
{{- .Values.workspaceSubscriber.existingConfigMap -}}
{{- else -}}
{{- include "carto.workspaceSubscriber.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto workspace-subscriber Secret name
*/}}
{{- define "carto.workspaceSubscriber.secretName" -}}
{{- if .Values.workspaceSubscriber.existingSecret -}}
{{- .Values.workspaceSubscriber.existingSecret -}}
{{- else -}}
{{- include "carto.workspaceSubscriber.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return Carto workspace-subscriber node options
*/}}
{{- define "carto.workspaceSubscriber.nodeOptions" -}}
{{- if eq (.Values.workspaceSubscriber.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.workspaceSubscriber.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.workspaceSubscriber.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.workspaceSubscriber.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto workspace-api full name
*/}}
{{- define "carto.workspaceApi.fullname" -}}
{{- printf "%s-workspace-api" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto workspaceApi image name
*/}}
{{- define "carto.workspaceApi.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.workspaceApi.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto workspace-api ConfigMap name
*/}}
{{- define "carto.workspaceApi.configmapName" -}}
{{- if .Values.workspaceApi.existingConfigMap -}}
{{- .Values.workspaceApi.existingConfigMap -}}
{{- else -}}
{{- include "carto.workspaceApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto workspace-api Secret name
*/}}
{{- define "carto.workspaceApi.secretName" -}}
{{- if .Values.workspaceApi.existingSecret -}}
{{- .Values.workspaceApi.existingSecret -}}
{{- else -}}
{{- include "carto.workspaceApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return Carto workspace-api node options
*/}}
{{- define "carto.workspaceApi.nodeOptions" -}}
{{- if eq (.Values.workspaceApi.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.workspaceApi.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.workspaceApi.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.workspaceApi.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{/*
In case you're using an Azure Postgres as an external database you should add two additional parameters
- internalUser: the same as regular user but without the "@db-name" suffix required by Azure connection
- internalAdminuser: the same as adminUser but without the "@db-name" suffix required by Azure connection
Return default user and adminUser values in case the connection it's NOT to an Azure Postgres
*/}}
{{- define "carto.postgresql.internalUser" -}}
{{ default .Values.externalPostgresql.user .Values.externalPostgresql.internalUser }}
{{- end -}}
{{- define "carto.postgresql.internalAdminUser" -}}
{{ default .Values.externalPostgresql.adminUser .Values.externalPostgresql.internalAdminUser }}
{{- end -}}

{{/*
Return the proper Carto workspace-www full name
*/}}
{{- define "carto.workspaceWww.fullname" -}}
{{- printf "%s-workspace-www" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto workspace-www image name
*/}}
{{- define "carto.workspaceWww.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.workspaceWww.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto workspace-www ConfigMap name
*/}}
{{- define "carto.workspaceWww.configmapName" -}}
{{- if .Values.workspaceWww.existingConfigMap -}}
{{- .Values.workspaceWww.existingConfigMap -}}
{{- else -}}
{{- include "carto.workspaceWww.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto workspace-www Secret name
*/}}
{{- define "carto.workspaceWww.secretName" -}}
{{- if .Values.workspaceWww.existingSecret -}}
{{- .Values.workspaceWww.existingSecret -}}
{{- else -}}
{{- include "carto.workspaceWww.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Create the name of the service account to use for the workspace-www deployment
*/}}
{{- define "carto.workspaceWww.serviceAccountName" -}}
{{- if .Values.workspaceWww.serviceAccount.create -}}
{{ default (include "carto.workspaceWww.fullname" .) .Values.workspaceWww.serviceAccount.name }}
{{- else -}}
{{ default "default" .Values.workspaceWww.serviceAccount.name }}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto accounts-www full name
*/}}
{{- define "carto.accountsWww.fullname" -}}
{{- printf "%s-accounts-www" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto accounts-www image name
*/}}
{{- define "carto.accountsWww.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.accountsWww.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto accounts-www ConfigMap name
*/}}
{{- define "carto.accountsWww.configmapName" -}}
{{- if .Values.accountsWww.existingConfigMap -}}
{{- .Values.accountsWww.existingConfigMap -}}
{{- else -}}
{{- include "carto.accountsWww.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto accounts-www Secret name
*/}}
{{- define "carto.accountsWww.secretName" -}}
{{- if .Values.accountsWww.existingSecret -}}
{{- .Values.accountsWww.existingSecret -}}
{{- else -}}
{{- include "carto.accountsWww.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Create the name of the service account to use for the accounts-www deployment
*/}}
{{- define "carto.accountsWww.serviceAccountName" -}}
{{- if .Values.accountsWww.serviceAccount.create -}}
{{ default (include "carto.accountsWww.fullname" .) .Values.accountsWww.serviceAccount.name }}
{{- else -}}
{{ default "default" .Values.accountsWww.serviceAccount.name }}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto router full name
*/}}
{{- define "carto.router.fullname" -}}
{{- printf "%s-router" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto router image name
*/}}
{{- define "carto.router.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.router.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto router-metrics image name
*/}}
{{- define "carto.routerMetrics.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.routerMetrics.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto router ConfigMap name
*/}}
{{- define "carto.router.configmapName" -}}
{{- if .Values.router.existingConfigMap -}}
{{- .Values.router.existingConfigMap -}}
{{- else -}}
{{- include "carto.router.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto router Secret name
*/}}
{{- define "carto.router.secretName" -}}
{{- if .Values.router.existingSecret -}}
{{- .Values.router.existingSecret -}}
{{- else -}}
{{- include "carto.router.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Create the name of the service account to use for the router deployment
*/}}
{{- define "carto.router.serviceAccountName" -}}
{{- if .Values.router.serviceAccount.create -}}
{{ default (include "carto.router.fullname" .) .Values.router.serviceAccount.name }}
{{- else -}}
{{ default "default" .Values.router.serviceAccount.name }}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto gateway full name
*/}}
{{- define "carto.gateway.fullname" -}}
{{- printf "%s-gateway" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto http-cache full name
*/}}
{{- define "carto.httpCache.fullname" -}}
{{- printf "%s-http-cache" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the name of the headless http-cache control Service
*/}}
{{- define "carto.httpCache.controlServiceName" -}}
{{- printf "%s-http-cache-control" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return true when purges must be sent to every http-cache replica.
Derived from the replica count, never set directly: with more than one
replica, purging through the regular Service clears only one of them.
*/}}
{{- define "carto.httpCache.fanoutEnabled" -}}
{{- if and .Values.appConfigValues.httpCacheEnabled (not .Values.cartoConfigValues.onlyRunRouter) (gt (int .Values.httpCache.replicaCount) 1) -}}
true
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto http-cache image name
*/}}
{{- define "carto.httpCache.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.httpCache.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto http-cache ConfigMap name
*/}}
{{- define "carto.httpCache.configmapName" -}}
{{- if .Values.httpCache.existingConfigMap -}}
{{- .Values.httpCache.existingConfigMap -}}
{{- else -}}
{{- include "carto.httpCache.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto http-cache Secret name
*/}}
{{- define "carto.httpCache.secretName" -}}
{{- if .Values.httpCache.existingSecret -}}
{{- .Values.httpCache.existingSecret -}}
{{- else -}}
{{- include "carto.httpCache.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Create the name of the service account to use for the http-cache deployment
*/}}
{{- define "carto.httpCache.serviceAccountName" -}}
{{- if .Values.httpCache.serviceAccount.create -}}
{{ default (include "carto.httpCache.fullname" .) .Values.httpCache.serviceAccount.name }}
{{- else -}}
{{ default "default" .Values.httpCache.serviceAccount.name }}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto notifier full name
*/}}
{{- define "carto.notifier.fullname" -}}
{{- printf "%s-notifier" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the name of the headless notifier control Service
*/}}
{{- define "carto.notifier.controlServiceName" -}}
{{- printf "%s-notifier-control" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return true when events must be published to every notifier replica.
Derived from the replica count, never set directly: with more than one
replica, publishing through the regular Service reaches only one of them.
*/}}
{{- define "carto.notifier.fanoutEnabled" -}}
{{- if gt (int .Values.notifier.replicaCount) 1 -}}
true
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto notifier image name
*/}}
{{- define "carto.notifier.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.notifier.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto notifier ConfigMap name
*/}}
{{- define "carto.notifier.configmapName" -}}
{{- if .Values.notifier.existingConfigMap -}}
{{- .Values.notifier.existingConfigMap -}}
{{- else -}}
{{- include "carto.notifier.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Create the name of the service account to use for the notifier deployment
*/}}
{{- define "carto.notifier.serviceAccountName" -}}
{{- if .Values.notifier.serviceAccount.create -}}
{{ default (include "carto.notifier.fullname" .) .Values.notifier.serviceAccount.name }}
{{- else -}}
{{ default "default" .Values.notifier.serviceAccount.name }}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto cdn-invalidator-sub full name
*/}}
{{- define "carto.cdnInvalidatorSub.fullname" -}}
{{- printf "%s-cdn-invalidator-sub" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Return the proper Carto cdn-invalidator-sub image name
*/}}
{{- define "carto.cdnInvalidatorSub.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.cdnInvalidatorSub.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto cdn-invalidator-sub ConfigMap name
*/}}
{{- define "carto.cdnInvalidatorSub.configmapName" -}}
{{- if .Values.cdnInvalidatorSub.existingConfigMap -}}
{{- .Values.cdnInvalidatorSub.existingConfigMap -}}
{{- else -}}
{{- include "carto.cdnInvalidatorSub.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto cdn-invalidator-sub Secret name
*/}}
{{- define "carto.cdnInvalidatorSub.secretName" -}}
{{- if .Values.cdnInvalidatorSub.existingSecret -}}
{{- .Values.cdnInvalidatorSub.existingSecret -}}
{{- else -}}
{{- include "carto.cdnInvalidatorSub.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return Carto cdn-invalidator-sub node options
*/}}
{{- define "carto.cdnInvalidatorSub.nodeOptions" -}}
{{- if eq (.Values.cdnInvalidatorSub.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.cdnInvalidatorSub.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.cdnInvalidatorSub.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.cdnInvalidatorSub.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto workspace-db image name
*/}}
{{- define "carto.workspaceMigrations.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.workspaceMigrations.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Carto tenant-requirements-checker image name
*/}}
{{- define "carto.tenantRequirementsChecker.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.tenantRequirementsChecker.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proper Docker Image Registry Secret Names.
Pass the root context, or (dict "context" $ "hook" true) from a pre-install or pre-upgrade hook, which runs before the chart's image pull Secret exists.
*/}}
{{- define "carto.imagePullSecrets" -}}
{{- $ctx := . -}}
{{- $credential := "carto.imagePullCredential.secretName" -}}
{{- if .hook -}}
{{- $ctx = .context -}}
{{- $credential = "carto.imagePullCredential.hookSecretName" -}}
{{- end -}}
{{- with $ctx -}}
{{- $images := list .Values.accountsWww.image .Values.importApi.image .Values.importWorker.image .Values.ldsApi.image .Values.mapsApi.image .Values.router.image .Values.httpCache.image .Values.cdnInvalidatorSub.image  .Values.workspaceApi.image .Values.workspaceSubscriber.image .Values.workspaceWww.image .Values.workspaceMigrations.image .Values.internalRedis.image .Values.nats.image .Values.aiApi.image .Values.aiProxy.image .Values.authApi.image .Values.authMigrations.image .Values.accountsApi.image .Values.accountsSubscriber.image .Values.accountsMigrations.image -}}
{{- if (include "carto.imagePullCredential.enabled" .) -}}
{{- $images = append $images (dict "pullSecrets" (list (include $credential .))) -}}
{{- end -}}
{{- include "common.images.renderPullSecrets" (dict "images" $images "context" .) -}}
{{- end -}}
{{- end -}}

{{/*
Return the CARTO service account key that pulls CARTO images
*/}}
{{- define "carto.imagePullCredential.key" -}}
{{- .Values.cartoSecrets.defaultGoogleServiceAccount.value | default "" | trim -}}
{{- end -}}

{{/*
Return "true" when the chart renders its own image pull Secret for the CARTO registry. KOTS installs pull through the Replicated proxy instead.
*/}}
{{- define "carto.imagePullCredential.enabled" -}}
{{- if and (not .Values.replicated.enabled) (include "carto.imagePullCredential.key" .) -}}
true
{{- end -}}
{{- end -}}

{{/*
Return the name of the chart's image pull Secret
*/}}
{{- define "carto.imagePullCredential.secretName" -}}
{{- printf "%s-image-pull" (include "common.names.fullname" .) -}}
{{- end -}}

{{/*
Return the name of the copy of the image pull Secret that the pre-install and pre-upgrade hooks pull with
*/}}
{{- define "carto.imagePullCredential.hookSecretName" -}}
{{- printf "%s-image-pull-hook" (include "common.names.fullname" .) -}}
{{- end -}}

{{/*
Return the dockerconfigjson that authenticates the CARTO repositories on both registry hosts with the CARTO service account key.
The keys carry the repository path: the kubelet matches images by prefix, so a mirror on the same host (global.imageRegistry) never gets this key.
*/}}
{{- define "carto.imagePullCredential.dockerConfigJson" -}}
{{- $key := include "carto.imagePullCredential.key" . -}}
{{- $auth := dict "username" "_json_key" "password" $key "auth" (printf "_json_key:%s" $key | b64enc) -}}
{{- dict "auths" (dict "us-docker.pkg.dev/carto-onprem-artifacts" $auth "gcr.io/carto-onprem-artifacts" $auth) | toJson -}}
{{- end -}}

{{/*
Return "true" when a connected Helm install takes the checker image from the CARTO registry, not from a mirror (global.imageRegistry)
*/}}
{{- define "carto.tenantRequirementsChecker.usesCartoRegistry" -}}
{{- $image := include "carto.tenantRequirementsChecker.image" . -}}
{{- if and (not .Values.replicated.enabled) (not (include "carto.disconnected.enabled" .)) (or (hasPrefix "us-docker.pkg.dev/carto-onprem-artifacts/" $image) (hasPrefix "gcr.io/carto-onprem-artifacts/" $image)) -}}
true
{{- end -}}
{{- end -}}

{{/*
Return the image that the preflight and support bundle checker pod runs: the public copy on the CARTO registry, so the pod
starts without a pull credential, or the configured image on KOTS, a mirror, a disconnected install or a custom repository.
*/}}
{{- define "carto.tenantRequirementsChecker.collectorImage" -}}
{{- if and (include "carto.tenantRequirementsChecker.usesCartoRegistry" .) (eq .Values.tenantRequirementsChecker.image.repository "tenant-requirements-checker") -}}
{{- include "carto.images.image" (dict "imageRoot" (dict "registry" "us-docker.pkg.dev/carto-onprem-artifacts/public" "repository" "tenant-requirements-checker" "tag" .Values.tenantRequirementsChecker.image.tag) "Chart" .Chart) -}}
{{- else -}}
{{- include "carto.tenantRequirementsChecker.image" . -}}
{{- end -}}
{{- end -}}

{{/*
Return "true" when the checker verifies that the CARTO service account key set in the values authenticates against the CARTO registry
*/}}
{{- define "carto.imagePullCheck.enabled" -}}
{{- if and (include "carto.imagePullCredential.enabled" .) (not .Values.cartoSecrets.defaultGoogleServiceAccount.existingSecret.name) (include "carto.tenantRequirementsChecker.usesCartoRegistry" .) -}}
true
{{- end -}}
{{- end -}}

{{/*
Return the path of the image pull key file that the preflight checker reads
*/}}
{{- define "carto.imagePullCheck.keyPath" -}}
{{- printf "%s/image-pull-check-key.json" (include "carto.google.secretMountDir" .) -}}
{{- end -}}

{{/*
Return a warning when a Helm install has no credential to pull the CARTO images, or nothing when it has one or pulls another way
*/}}
{{- define "carto.imagePullCredential.missingWarning" -}}
{{- $perImagePullSecrets := false -}}
{{- range $name, $component := .Values -}}
{{- if and (kindIs "map" $component) (kindIs "map" $component.image) $component.image.pullSecrets -}}
{{- $perImagePullSecrets = true -}}
{{- end -}}
{{- end -}}
{{- if not (or .Values.replicated.enabled .Values.global.imageRegistry .Values.global.imagePullSecrets $perImagePullSecrets (include "carto.imagePullCredential.enabled" .)) -}}
{{- if .Values.cartoSecrets.defaultGoogleServiceAccount.existingSecret.name -}}
The CARTO service account is read from an existing Secret, which the chart cannot use to pull images.
Create an image pull secret from it and list it in `global.imagePullSecrets`.
{{- else -}}
No CARTO service account is set, so the chart cannot create the image pull secret.
Use the `carto-secrets.yaml` file from your customer package.
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Google Secret => Default Google Service Account
*/}}

{{/*
Return the proper Carto Google Secret name
*/}}
{{- define "carto.google.secretName" -}}
{{- if .Values.cartoSecrets.defaultGoogleServiceAccount.existingSecret.name -}}
{{- .Values.cartoSecrets.defaultGoogleServiceAccount.existingSecret.name -}}
{{- else -}}
{{- printf "%s-gcp-default-service-account" (include "common.names.fullname" .) -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto Google Secret key
*/}}
{{- define "carto.google.secretKey" -}}
{{- if .Values.cartoSecrets.defaultGoogleServiceAccount.existingSecret.name -}}
{{- .Values.cartoSecrets.defaultGoogleServiceAccount.existingSecret.key -}}
{{- else -}}
{{- print "key.json" -}}
{{- end -}}
{{- end -}}

{{/*
Return the directory where the Google Secret will be mounted
*/}}
{{- define "carto.google.secretMountDir" -}}
{{- print "/usr/src/certs/gcp-default-service-account" -}}
{{- end -}}

{{/*
Return the filename where the Google Secret will be mounted
*/}}
{{- define "carto.google.secretMountFilename" -}}
{{- print "key.json" -}}
{{- end -}}

{{/*
Return the absolute path where the Google Secret will be mounted
*/}}
{{- define "carto.google.secretMountAbsolutePath" -}}
{{- printf "%s/%s" (include "carto.google.secretMountDir" .) (include "carto.google.secretMountFilename" .) -}}
{{- end -}}

{{/*
Return the proper Carto TLS Secret name
FIXME: Deprecated in favor of router.tlsCertificates and gateway.tlsCertificates
TODO: We have to regenerate the secret if the private key changes
*/}}
{{- define "carto.tlsCerts.secretName" -}}
{{- include "carto.tlsCerts.duplicatedValueValidator" . -}}
{{- if .Values.tlsCerts.existingSecret.name -}}
{{- .Values.tlsCerts.existingSecret.name -}}
{{- else if (empty .Values.router.tlsCertificates.certificateValueBase64) -}}
{{/*
    Preserved the original behaviour in case someone use the default secret name without explicitly define that parameter
*/}}
{{- printf "%s-tls" (include "common.names.fullname" .) -}}
{{- else -}}
{{- printf "%s-tls-%s" (include "common.names.fullname" .) (.Values.router.tlsCertificates.certificateValueBase64 | sha256sum | substr 0 5) -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto TLS secret key for the TLS cert
FIXME: Deprecated in favor of router.tlsCertificates and gateway.tlsCertificates
*/}}
{{- define "carto.tlsCerts.secretCertKey" -}}
{{- if .Values.tlsCerts.existingSecret.name -}}
{{- .Values.tlsCerts.existingSecret.certKey -}}
{{- else -}}
{{- print "tls.crt" -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto TLS secret key for the TLS key
FIXME: Deprecated in favor of router.tlsCertificates and gateway.tlsCertificates
*/}}
{{- define "carto.tlsCerts.secretKeyKey" -}}
{{- if .Values.tlsCerts.existingSecret.name -}}
{{- .Values.tlsCerts.existingSecret.keyKey -}}
{{- else -}}
{{- print "tls.key" -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto Router TLS Secret name
*/}}
{{- define "carto.router.tlsCertificates.secretName" -}}
{{- printf "%s-tls-%s" (include "common.names.fullname" .) (.Values.router.tlsCertificates.certificateValueBase64 | sha256sum | substr 0 5) -}}
{{- end -}}

{{/*
Return the proper Carto Gateway custom TLS Secret name
*/}}
{{- define "carto.gateway.tlsCertificates.customSSLCerts.secretName" -}}
{{- printf "%s-tls-%s" (include "common.names.fullname" .) (.Values.gateway.tlsCertificates.customSSLCerts.certificateValueBase64 | sha256sum | substr 0 5) -}}
{{- end -}}

{{/*
Create a default fully qualified postgresql name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
*/}}
{{- define "carto.postgresql.fullname" -}}
{{- include "common.names.dependency.fullname" (dict "chartName" "postgresql" "chartValues" .Values.internalPostgresql "context" $) -}}
{{- end -}}

{{/*
Get the Postgresql credentials secret.
*/}}
{{- define "carto.postgresql.secretName" -}}
{{- if and (.Values.internalPostgresql.enabled) (not .Values.internalPostgresql.auth.existingSecret) -}}
    {{- printf "%s" (include "carto.postgresql.fullname" .) -}}
{{- else if and (.Values.internalPostgresql.enabled) (.Values.internalPostgresql.auth.existingSecret) -}}
    {{- printf "%s" .Values.internalPostgresql.auth.existingSecret -}}
{{- else }}
    {{- if .Values.externalPostgresql.existingSecret -}}
        {{- printf "%s" .Values.externalPostgresql.existingSecret -}}
    {{- else -}}
        {{ printf "%s-%s" .Release.Name "externalpostgresql" }}
    {{- end -}}
{{- end -}}
{{- end -}}

{{/*
Return the Postgresql password sha256sum
*/}}
{{- define "carto.postgresql.passwordChecksum" -}}
{{- if .Values.internalPostgresql.enabled -}}
{{- print (tpl (toYaml .Values.internalPostgresql.auth.postgresPassword) . | sha256sum ) -}}
{{- else -}}
{{- print (tpl (toYaml .Values.externalPostgresql.password) . | sha256sum ) -}}
{{- end -}}
{{- end -}}

{{/*
Add environment variables to configure database values
*/}}
{{- define "carto.postgresql.host" -}}
{{- ternary (include "carto.postgresql.fullname" .) .Values.externalPostgresql.host .Values.internalPostgresql.enabled -}}
{{- end -}}

{{/*
Add environment variables to configure database values
*/}}
{{- define "carto.postgresql.user" -}}
{{- ternary .Values.internalPostgresql.auth.username .Values.externalPostgresql.user .Values.internalPostgresql.enabled -}}
{{- end -}}

{{/*
Add environment variables to configure database values
*/}}
{{- define "carto.postgresql.adminUser" -}}
{{- ternary "postgres" .Values.externalPostgresql.adminUser .Values.internalPostgresql.enabled -}}
{{- end -}}

{{/*
Add environment variables to configure database values
*/}}
{{- define "carto.postgresql.adminDatabase" -}}
{{- ternary "postgres" .Values.externalPostgresql.adminDatabase .Values.internalPostgresql.enabled -}}
{{- end -}}

{{/*
Add environment variables to configure database values
*/}}
{{- define "carto.postgresql.databaseName" -}}
{{- ternary .Values.internalPostgresql.auth.database .Values.externalPostgresql.database .Values.internalPostgresql.enabled -}}
{{- end -}}

{{/*
Add environment variables to configure database values
*/}}
{{- define "carto.postgresql.secret.key" -}}
{{- if .Values.internalPostgresql.enabled -}}
    {{- printf "%s" "password" -}}
{{- else -}}
    {{- if .Values.externalPostgresql.existingSecret -}}
        {{- if .Values.externalPostgresql.existingSecretPasswordKey -}}
            {{- printf "%s" .Values.externalPostgresql.existingSecretPasswordKey -}}
        {{- else -}}
            {{- printf "%s" "db-password" -}}
        {{- end -}}
    {{- else -}}
        {{- printf "%s" "db-password" -}}
    {{- end -}}
{{- end -}}
{{- end -}}

{{/*
Add environment variables to configure database values
*/}}
{{- define "carto.postgresql.secret.adminKey" -}}
{{- if .Values.internalPostgresql.enabled -}}
    {{- print "postgres-password" -}}
{{- else -}}
    {{- if .Values.externalPostgresql.existingSecret -}}
        {{- if .Values.externalPostgresql.existingSecretAdminPasswordKey -}}
            {{- printf "%s" .Values.externalPostgresql.existingSecretAdminPasswordKey -}}
        {{- else -}}
            {{- print "db-admin-password" -}}
        {{- end -}}
    {{- else -}}
        {{- print "db-admin-password" -}}
    {{- end -}}
{{- end -}}
{{- end -}}

{{/*
Add environment variables to configure database values
*/}}
{{- define "carto.postgresql.port" -}}
{{- ternary "5432" .Values.externalPostgresql.port .Values.internalPostgresql.enabled -}}
{{- end -}}

{{/*
Get the Postgresql config map name
*/}}
{{- define "carto.postgresql.configMapName" -}}
{{- if .Values.internalPostgresql.enabled -}}
  {{- include "carto.postgresql.fullname" . -}}
{{- else }}
  {{- printf "%s-%s" .Release.Name "externalpostgresql" -}}
{{- end -}}
{{- end -}}

{{/*
Return the directory where the Postgresql CA cert will  be mounted
*/}}
{{- define "carto.postgresql.configMapMountDir" -}}
{{- print "/usr/src/certs/postgresql-ssl-ca" -}}
{{- end -}}

{{/*
Return the filename where the Postgresql CA will be mounted
*/}}
{{- define "carto.postgresql.configMapMountFilename" -}}
{{- print "ca.crt" -}}
{{- end -}}

{{/*
Return the absolute path where the Postgresql CA cert will be mounted
*/}}
{{- define "carto.postgresql.configMapMountAbsolutePath" -}}
{{- printf "%s/%s" (include "carto.postgresql.configMapMountDir" .) (include "carto.postgresql.configMapMountFilename" .) -}}
{{- end -}}

{{/*
Create a default fully qualified valkey name.
NOTE: The template name `carto.redis.fullname` is kept for backward compatibility.
*/}}
{{- define "carto.redis.fullname" -}}
{{- include "common.names.dependency.fullname" (dict "chartName" "valkey" "chartValues" .Values.internalRedis "context" $) -}}
{{- end -}}

{{/*
Create carto Image full name for Valkey (formerly Redis).
NOTE: The template name `carto.redis.image` is kept for backward compatibility.
*/}}
{{- define "carto.redis.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.internalRedis.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Add environment variables to configure database values.
Return the hostname that the rest of the CARTO components should use
to reach Valkey (formerly Redis). The env var is still named REDIS_HOST.
*/}}
{{- define "carto.redis.host" -}}
{{- ternary (include "carto.redis.fullname" .) .Values.externalRedis.host .Values.internalRedis.enabled -}}
{{- end -}}

{{/*
Add environment variables to configure database values
*/}}
{{- define "carto.redis.port" -}}
{{- ternary "6379" .Values.externalRedis.port .Values.internalRedis.enabled -}}
{{- end -}}

{{/*
Add environment variables to configure Redis values
*/}}
{{- define "carto.redis.existingsecret.key" -}}
{{- if .Values.internalRedis.enabled -}}
  {{- if .Values.cartoSecrets.redisPassword.existingSecret.name -}}
    {{- print .Values.cartoSecrets.redisPassword.existingSecret.key -}}
  {{- else -}}
    {{- print "redis-password" -}}
  {{- end }}
{{- else -}}
  {{- if .Values.externalRedis.existingSecret -}}
    {{- if .Values.externalRedis.existingSecretPasswordKey -}}
      {{- printf "%s" .Values.externalRedis.existingSecretPasswordKey -}}
    {{- else -}}
      {{- print "redis-password" -}}
    {{- end }}
  {{- else -}}
    {{- print "redis-password" -}}
  {{- end }}
{{- end }}
{{- end }}

{{/*
Get the Redis credentials secret.
*/}}
{{- define "carto.redis.secretName" -}}
{{- if and (.Values.internalRedis.enabled) (not .Values.internalRedis.existingSecret) -}}
    {{- printf "%s" (include "carto.redis.fullname" .) -}}
{{- else if and (.Values.internalRedis.enabled) (.Values.internalRedis.existingSecret) -}}
    {{- printf "%s" .Values.internalRedis.existingSecret -}}
{{- else }}
    {{- if .Values.externalRedis.existingSecret -}}
        {{- printf "%s" .Values.externalRedis.existingSecret -}}
    {{- else -}}
        {{ printf "%s-%s" .Release.Name "externalredis" }}
    {{- end -}}
{{- end -}}
{{- end -}}

{{/*
Get the Redis config map name
*/}}
{{- define "carto.redis.configMapName" -}}
{{- if .Values.internalRedis.enabled -}}
  {{- include "carto.redis.fullname" . -}}
{{- else }}
  {{- printf "%s-%s" .Release.Name "externalredis" -}}
{{- end -}}
{{- end -}}

{{/*
Return the directory where the Redis CA cert will  be mounted
*/}}
{{- define "carto.redis.configMapMountDir" -}}
{{- print "/usr/src/certs/redis-tls-ca" -}}
{{- end -}}

{{/*
Return the filename where the Redis CA will be mounted
*/}}
{{- define "carto.redis.configMapMountFilename" -}}
{{- print "ca.crt" -}}
{{- end -}}

{{/*
Return the absolute path where the Redis CA cert will be mounted
*/}}
{{- define "carto.redis.configMapMountAbsolutePath" -}}
{{- printf "%s/%s" (include "carto.redis.configMapMountDir" .) (include "carto.redis.configMapMountFilename" .) -}}
{{- end -}}

{{/*
Return the Redis password sha256sum
*/}}
{{- define "carto.redis.passwordChecksum" -}}
{{- if .Values.internalRedis.enabled -}}
{{- print (tpl (toYaml (default .Values.internalRedis.auth.password .Values.cartoSecrets.redisPassword.value)) . | sha256sum ) -}}
{{- else -}}
{{- print (tpl (toYaml .Values.externalRedis.password) . | sha256sum ) -}}
{{- end -}}
{{- end -}}

{{/*
Return the proper Carto upgrade check image name
*/}}
{{- define "carto.upgradeCheck.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.upgradeCheck.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Return the proxy connection string if the config does not include the complete URL
*/}}
{{- define "carto.proxy.computedConnectionString" -}}
{{- if .Values.externalProxy.connectionString -}}
{{- printf "%s" .Values.externalProxy.connectionString -}}
{{- else -}}
{{- printf "%s://%s:%d" (lower .Values.externalProxy.type) .Values.externalProxy.host (int .Values.externalProxy.port) -}}
{{- end -}}
{{- end -}}

{{/*
Return "true" when there is inline CA content the chart must write into its own
generated ConfigMap: the new `trustedCACerts.value`, or the deprecated
`externalProxy.sslCA` (the latter only while an external proxy is configured).
This distinguishes the "generate our own ConfigMap" sources from the "mount a
pre-existing ConfigMap" sources.
*/}}
{{- define "carto.trustedCACerts.hasInline" -}}
{{- if or .Values.trustedCACerts.value (and .Values.externalProxy.enabled .Values.externalProxy.sslCA) -}}
true
{{- end -}}
{{- end -}}

{{/*
Return "true" when there is any custom CA to trust fleet-wide, from any source.
This is the single source of truth for whether the CA bundle ConfigMap is
created and the `trusted-ca-certs` volume/mount + `NODE_EXTRA_CA_CERTS` env are
rendered.

The new `trustedCACerts.*` sources are intentionally decoupled from
`externalProxy.enabled`, so a private-CA endpoint (e.g. an S3-compatible store)
is trusted even without a proxy. The deprecated `externalProxy.sslCA` /
`externalProxy.sslCAConfigmap` sources stay gated on `externalProxy.enabled`,
matching the historical behaviour they replace.
*/}}
{{- define "carto.trustedCACerts.enabled" -}}
{{- if or .Values.trustedCACerts.value .Values.trustedCACerts.existingConfigmap.name (and .Values.externalProxy.enabled (or .Values.externalProxy.sslCA .Values.externalProxy.sslCAConfigmap.name)) -}}
true
{{- end -}}
{{- end -}}

{{/*
Return the concatenation of every inline custom CA PEM the chart manages, so a
single `NODE_EXTRA_CA_CERTS` file can hold multiple certs. Order: the new
`trustedCACerts.value` first, then the deprecated `externalProxy.sslCA` (kept
working during the transition, only while an external proxy is configured).
Only covers inline sources written into the generated ConfigMap; the existing
ConfigMap sources are mounted directly instead.
*/}}
{{- define "carto.trustedCACerts.bundle" -}}
{{- $certs := list -}}
{{- if .Values.trustedCACerts.value -}}{{- $certs = append $certs .Values.trustedCACerts.value -}}{{- end -}}
{{- if and .Values.externalProxy.enabled .Values.externalProxy.sslCA -}}{{- $certs = append $certs .Values.externalProxy.sslCA -}}{{- end -}}
{{- join "\n" $certs -}}
{{- end -}}

{{/*
Get the trusted CA ConfigMap name. The chart generates its own ConfigMap
(`<release>-trusted-ca-certs`) whenever there is inline CA content; otherwise it
points at the customer-provided ConfigMap (`trustedCACerts.existingConfigmap`
first, then the deprecated `externalProxy.sslCAConfigmap` while a proxy is set).
*/}}
{{- define "carto.trustedCACerts.configMapName" -}}
{{- if (include "carto.trustedCACerts.hasInline" .) -}}
{{- printf "%s-%s" .Release.Name "trusted-ca-certs" -}}
{{- else if .Values.trustedCACerts.existingConfigmap.name -}}
{{- printf "%s" .Values.trustedCACerts.existingConfigmap.name -}}
{{- else if and .Values.externalProxy.enabled .Values.externalProxy.sslCAConfigmap.name -}}
{{- printf "%s" .Values.externalProxy.sslCAConfigmap.name -}}
{{- end -}}
{{- end -}}

{{/*
Return the directory where the trusted CA cert will be mounted
*/}}
{{- define "carto.trustedCACerts.configMapMountDir" -}}
{{- print "/usr/src/certs/trusted-ca-certs" -}}
{{- end -}}

{{/*
Return the filename where the trusted CA will be mounted. The generated
(inline) ConfigMap always uses `ca.crt`; an existing ConfigMap uses its
configured key (`trustedCACerts.existingConfigmap.key`, or the deprecated
`externalProxy.sslCAConfigmap.key`), defaulting to `ca.crt`.
*/}}
{{- define "carto.trustedCACerts.configMapMountFilename" -}}
{{- if (include "carto.trustedCACerts.hasInline" .) -}}
{{- print "ca.crt" -}}
{{- else if .Values.trustedCACerts.existingConfigmap.name -}}
{{- .Values.trustedCACerts.existingConfigmap.key | default "ca.crt" -}}
{{- else if and .Values.externalProxy.enabled .Values.externalProxy.sslCAConfigmap.name -}}
{{- .Values.externalProxy.sslCAConfigmap.key | default "ca.crt" -}}
{{- else -}}
{{- print "ca.crt" -}}
{{- end -}}
{{- end -}}

{{/*
Return the absolute path where the proxy CA cert will be mounted
*/}}
{{- define "carto.trustedCACerts.configMapMountAbsolutePath" -}}
{{- printf "%s/%s" (include "carto.trustedCACerts.configMapMountDir" .) (include "carto.trustedCACerts.configMapMountFilename" .) -}}
{{- end -}}

{{/*
Get the custom feature flags config map name
*/}}
{{- define "carto.featureFlags.configMapName" -}}
{{- printf "%s-%s" .Release.Name "custom-feature-flags" -}}
{{- end -}}

{{/*
Return the directory where the custom feature flags config file will be mounted
*/}}
{{- define "carto.featureFlags.configMapMountDir" -}}
{{- print "/tmp/custom-feature-flags.yaml" -}}
{{- end -}}

{{/*
Effective feature-flag overrides = the operator-provided list plus any flags the
chart auto-enables from deployment config. An auto-enabled flag never clobbers an
explicit operator override of the same flag.

Today the only auto-enabled flag is 2024-private-buckets, switched on when an
S3-compatible endpoint is set: private main buckets need it for markers/branding
to resolve (compat-analysis D-ACL), and it's safe because such a deployment is a
fresh install with no legacy public-URL maps to migrate.
*/}}
{{- define "carto.featureFlags.effectiveOverrides" -}}
{{- $overrides := .Values.cartoConfigValues.featureFlagsOverrides | default list -}}
{{- $result := $overrides -}}
{{- if .Values.appConfigValues.s3Endpoint -}}
{{- $names := list -}}
{{- range $overrides -}}{{- $names = append $names .name -}}{{- end -}}
{{- if not (has "2024-private-buckets" $names) -}}
{{- $result = append $result (dict "name" "2024-private-buckets" "value" true) -}}
{{- end -}}
{{- end -}}
{{- $result | toYaml -}}
{{- end -}}

{{/*
Whether any feature-flag override is in effect (operator-provided or the
S3-compatible auto-injected one). Emits "true" or nothing; use with `eq`.
*/}}
{{- define "carto.featureFlags.enabled" -}}
{{- if or .Values.cartoConfigValues.featureFlagsOverrides .Values.appConfigValues.s3Endpoint -}}
true
{{- end -}}
{{- end -}}

{{/*
Return the list of overridden feature flags as a comma-separated string
*/}}
{{- define "carto.featureFlags.overriddenFeatureFlags" -}}
{{- $overrides := .Values.cartoConfigValues.featureFlagsOverrides | default list -}}
{{- $ffNames := list -}}
{{- range $overrides -}}
{{- $ffNames = append $ffNames .name -}}
{{- end -}}
{{- if .Values.appConfigValues.s3Endpoint -}}
{{- if not (has "2024-private-buckets" $ffNames) -}}
{{- $ffNames = append $ffNames "2024-private-buckets" -}}
{{- end -}}
{{- end -}}
{{- join "," $ffNames -}}
{{- end -}}

{{/*
Create a default fully qualified ai-api name.
*/}}
{{- define "carto.aiApi.fullname" -}}
{{- printf "%s-ai-api" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* 
Create carto Image full name for aiApi
*/}}
{{- define "carto.aiApi.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.aiApi.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Create the name of the aiApi configmap
*/}}
{{- define "carto.aiApi.configmapName" -}}
{{- if .Values.aiApi.existingConfigMap -}}
{{- .Values.aiApi.existingConfigMap -}}
{{- else -}}
{{- include "carto.aiApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Create the name of the aiApi secret
*/}}
{{- define "carto.aiApi.secretName" -}}
{{- if .Values.aiApi.existingSecret -}}
{{- .Values.aiApi.existingSecret -}}
{{- else -}}
{{- include "carto.aiApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Create aiApi Node options
*/}}
{{- define "carto.aiApi.nodeOptions" -}}
{{- if eq (.Values.aiApi.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.aiApi.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.aiApi.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.aiApi.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{/*
Create a default fully qualified aiProxy name.
*/}}
{{- define "carto.aiProxy.fullname" -}}
{{- printf "%s-aiproxy" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create carto Image full name for aiProxy
*/}}
{{- define "carto.aiProxy.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.aiProxy.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{/*
Create the name of the aiProxy configmap
*/}}
{{- define "carto.aiProxy.configmapName" -}}
{{- if .Values.aiProxy.existingConfigMap -}}
{{- .Values.aiProxy.existingConfigMap -}}
{{- else -}}
{{- include "carto.aiProxy.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Create the name of the aiProxy secret
*/}}
{{- define "carto.aiProxy.secretName" -}}
{{- if .Values.aiProxy.existingSecret -}}
{{- .Values.aiProxy.existingSecret -}}
{{- else -}}
{{- include "carto.aiProxy.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
Return the aiProxy database ssl mode
*/}}
{{- define "carto.aiProxy.databaseSslMode" -}}
{{- if .Values.externalPostgresql.sslEnabled -}}
require
{{- else -}}
disable
{{- end -}}
{{- end -}}

{{/*
Return the aiProxy master key checksum
*/}}
{{- define "carto.aiProxy.masterKeyChecksum" -}}
{{- .Values.cartoSecrets.litellmMasterKey.value | sha256sum -}}
{{- end -}}

{{/*
Return the aiProxy salt key checksum
*/}}
{{- define "carto.aiProxy.saltKeyChecksum" -}}
{{- .Values.cartoSecrets.litellmSaltKey.value | sha256sum -}}
{{- end -}}

{{/*
Return true when the aiProxy database migrations run in a Job instead of in every pod. Not with the bundled
PostgreSQL: the Job is a pre-install hook, and the bundled database does not exist yet when it runs
*/}}
{{- define "carto.aiProxy.migrationJobEnabled" -}}
{{- if not .Values.internalPostgresql.enabled -}}
true
{{- end -}}
{{- end -}}

{{/*
Return the aiProxy environment shared by its ConfigMap and its migration Job: the database connection, the settings
the entrypoint requires in every mode, and the writable paths. Keys used by only one of them stay in that template
*/}}
{{- define "carto.aiProxy.commonEnv" -}}
LITELLM_DATABASE_HOST: {{ include "carto.postgresql.host" . | quote }}
LITELLM_DATABASE_USERNAME: {{ include "carto.postgresql.user" . | quote }}
LITELLM_DATABASE_NAME: {{ .Values.externalPostgresql.aiProxyDatabaseName | quote }}
LITELLM_DATABASE_PORT: {{ include "carto.postgresql.port" . | quote }}
LITELLM_DATABASE_SSL_MODE: {{ include "carto.aiProxy.databaseSslMode" . | quote }}
LITELLM_LOG_LEVEL: {{ ternary "DEBUG" "INFO" (eq .Values.appConfigValues.logLevel "debug") | quote }}
{{- /* Use the model cost map bundled in the image instead of fetching it from GitHub at startup */}}
LITELLM_LOCAL_MODEL_COST_MAP: "True"
{{- /* Stop the Prisma CLI that applies the migrations from calling its public update-check endpoint */}}
CHECKPOINT_DISABLE: "1"
LITELLM_MIGRATION_DIR: "/app/migrations"
LITELLM_REDIS_DB: "1"
LITELLM_REDIS_HOST: {{ include "carto.redis.host" . | quote }}
LITELLM_REDIS_PORT: {{ include "carto.redis.port" . | quote }}
LITELLM_NON_ROOT: "true"
XDG_CACHE_HOME: "/app/cache"
{{- end -}}


{{/*
HTTP Get health check probe
*/}}
{{- define "carto.healthCheckProbe" -}}
httpGet:
  path: /health
  port: http
  httpHeaders:
    - name: Carto-Monitoring
      value: "True"
{{- end -}}

{{/*
Whether this deployment runs in self-hosted disconnected mode. Every disconnected gate must read
this helper instead of the raw value, so the public toggle can evolve without touching templates.
Returns "true" when enabled, empty string (falsy) otherwise.
*/}}
{{- define "carto.disconnected.enabled" -}}
{{- if .Values.appConfigValues.disconnected.enabled -}}true{{- end -}}
{{- end -}}

{{- define "carto.authApi.fullname" -}}
{{- printf "%s-auth-api" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "carto.authApi.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.authApi.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{- define "carto.authApi.configmapName" -}}
{{- if .Values.authApi.existingConfigMap -}}
{{- .Values.authApi.existingConfigMap -}}
{{- else -}}
{{- include "carto.authApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{- define "carto.authApi.secretName" -}}
{{- if .Values.authApi.existingSecret -}}
{{- .Values.authApi.existingSecret -}}
{{- else -}}
{{- include "carto.authApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{/*
auth-api PostgreSQL credentials: dedicated role when set, otherwise the shared platform user.
*/}}
{{- define "carto.authApi.postgresql.user" -}}
{{- if .Values.externalPostgresql.authApiUser -}}
{{- .Values.externalPostgresql.authApiUser -}}
{{- else -}}
{{- include "carto.postgresql.user" . -}}
{{- end -}}
{{- end -}}

{{- define "carto.authApi.postgresql.secretName" -}}
{{- if and .Values.externalPostgresql.existingSecret .Values.externalPostgresql.existingSecretAuthApiPasswordKey -}}
{{- .Values.externalPostgresql.existingSecret -}}
{{- else if .Values.externalPostgresql.authApiPassword -}}
{{- include "carto.authApi.secretName" . -}}
{{- else -}}
{{- include "carto.postgresql.secretName" . -}}
{{- end -}}
{{- end -}}

{{- define "carto.authApi.postgresql.secret.key" -}}
{{- if and .Values.externalPostgresql.existingSecret .Values.externalPostgresql.existingSecretAuthApiPasswordKey -}}
{{- .Values.externalPostgresql.existingSecretAuthApiPasswordKey -}}
{{- else if .Values.externalPostgresql.authApiPassword -}}
{{- printf "ACCOUNTS_POSTGRES_PASSWORD" -}}
{{- else -}}
{{- include "carto.postgresql.secret.key" . -}}
{{- end -}}
{{- end -}}

{{- define "carto.authApi.nodeOptions" -}}
{{- if eq (.Values.authApi.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.authApi.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.authApi.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.authApi.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{- define "carto.authMigrations.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.authMigrations.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{- define "carto.authApi.publicBaseUrl" -}}
{{- printf "https://%s/auth-api" .Values.appConfigValues.selfHostedDomain -}}
{{- end -}}

{{- define "carto.authApi.issuer" -}}
{{- include "carto.authApi.publicBaseUrl" . -}}
{{- end -}}

{{/*
The complete disconnected-mode environment package for backend services. Self-gated: emits
nothing unless disconnected mode is enabled, so consumers include it unconditionally and never
branch on the toggle themselves. The identity variables must be consistent with the auth-api
configmap: commons.validateJwt rejects tokens whose issuer/audience do not match the ones
auth-api mints with.
*/}}
{{- define "carto.disconnected.commonEnv" -}}
{{- if (include "carto.disconnected.enabled" .) -}}
CARTO_INTERNAL_JWKS_URL: "http://{{ include "carto.authApi.fullname" . }}.{{ .Release.Namespace }}.svc.{{ .Values.clusterDomain }}/.well-known/jwks.json"
CARTO_INTERNAL_ISSUER: {{ include "carto.authApi.issuer" . | quote }}
CARTO_AUTH_AUDIENCE: "carto-cloud-native-api"
CARTO_AUTH_NAMESPACE: "http://app.carto.com"
CARTO_AUTH_API_URL: "http://{{ include "carto.authApi.fullname" . }}.{{ .Release.Namespace }}.svc.{{ .Values.clusterDomain }}"
{{- end -}}
{{- end -}}

{{/*
Secret env vars workspace-api adds in disconnected mode: the token its internal dead-letter admin
routes check. A YAML list, for concat with the component's own list.
*/}}
{{- define "carto.workspaceApi.disconnectedSecretVars" -}}
{{- if (include "carto.disconnected.enabled" .) -}}
- CARTO_INTERNAL_SERVICE_TOKEN
{{- end -}}
{{- end -}}

{{- define "carto.nats.fullname" -}}
{{- printf "%s-nats" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "carto.nats.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.nats.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{- define "carto.nats.secretName" -}}
{{- include "carto.nats.fullname" . -}}
{{- end -}}

{{- define "carto.nats.url" -}}
{{- printf "nats://%s.%s.svc.%s:%v" (include "carto.nats.fullname" .) .Release.Namespace .Values.clusterDomain .Values.nats.service.ports.client -}}
{{- end -}}

{{/*
The NATS auth token when cartoSecrets.natsAuthToken.existingSecret is not set: the configured value,
else the one in the chart's Secret (so upgrades keep it), else a new one. Cached in .Values so every
template in a render sees the same token.
*/}}
{{- define "carto.nats.token" -}}
{{- if .Values.cartoSecrets.natsAuthToken.value -}}
{{- .Values.cartoSecrets.natsAuthToken.value | toString -}}
{{- else -}}
{{- if not (hasKey .Values.nats "_generatedToken") -}}
{{- $existing := lookup "v1" "Secret" .Release.Namespace (include "carto.nats.secretName" .) -}}
{{- $stored := "" -}}
{{- if and $existing $existing.data (hasKey $existing.data "NATS_AUTH_TOKEN") -}}
{{- $stored = get $existing.data "NATS_AUTH_TOKEN" | b64dec -}}
{{- end -}}
{{- $_ := set .Values.nats "_generatedToken" ($stored | default (randAlphaNum 48)) -}}
{{- end -}}
{{- .Values.nats._generatedToken -}}
{{- end -}}
{{- end -}}

{{/*
nats.maxPayload in bytes, read the way nats-server reads sizes: K, M and G are powers of 1000; KB,
Ki, KiB (and their M and G forms) are powers of 1024; case-insensitive; a bare integer is bytes.
Empty when the value doesn't parse or is outside 1 byte to 64MB (the server's max_pending).
*/}}
{{- define "carto.nats.maxPayloadBytes" -}}
{{- $raw := .Values.nats.maxPayload -}}
{{- $value := lower (toString $raw) -}}
{{- if kindIs "float64" $raw -}}
{{- $value = ternary (printf "%d" (int64 $raw)) "invalid" (eq $raw (float64 (int64 $raw))) -}}
{{- end -}}
{{- $digits := $value -}}
{{- $multiplier := 1 -}}
{{- range list (list "kib" 1024) (list "ki" 1024) (list "kb" 1024) (list "k" 1000) (list "mib" 1048576) (list "mi" 1048576) (list "mb" 1048576) (list "m" 1000000) (list "gib" 1073741824) (list "gi" 1073741824) (list "gb" 1073741824) (list "g" 1000000000) -}}
{{- if and (eq $multiplier 1) (hasSuffix (first .) $value) -}}
{{- $digits = trimSuffix (first .) $value -}}
{{- $multiplier = last . -}}
{{- end -}}
{{- end -}}
{{- if and $digits (eq (trimAll "0123456789" $digits) "") -}}
{{- $bytes := mul (atoi $digits) $multiplier -}}
{{- if and (gt $bytes 0) (le $bytes 67108864) -}}{{ $bytes }}{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Whether event-bus clients talk to NATS: disconnected mode, unless only the router runs (NATS is not
deployed then).
*/}}
{{- define "carto.nats.clientsEnabled" -}}
{{- if and (include "carto.disconnected.enabled" .) (not .Values.cartoConfigValues.onlyRunRouter) -}}true{{- end -}}
{{- end -}}

{{/*
Pod annotation that restarts an event-bus client when its NATS token changes: the token is read
through a secretKeyRef, which a running pod never re-reads. Same params as carto.nats.clientEnv.
*/}}
{{- define "carto.nats.clientPodAnnotations" -}}
{{- $context := .context -}}
{{- if (include "carto.nats.clientsEnabled" $context) -}}
{{- if $context.Values.cartoSecrets.natsAuthToken.existingSecret.name }}
checksum/nats-token: {{ toYaml $context.Values.cartoSecrets.natsAuthToken.existingSecret | sha256sum }}
{{- else }}
checksum/nats-token: {{ include "carto.nats.token" $context | sha256sum }}
{{- end }}
{{- end -}}
{{- end -}}

{{/*
Env entries for every service that publishes or subscribes to the event bus. Self-gated: emits
nothing unless disconnected mode is enabled, so connected installs keep the services' Pub/Sub
default. The token is read from the NATS Secret rather than copied into each component's Secret.
Params: context, and optional (true where the NATS Secret may not exist yet, as in preflights).
*/}}
{{- define "carto.nats.clientEnv" -}}
{{- $context := .context -}}
{{- if (include "carto.nats.clientsEnabled" $context) -}}
{{- $token := $context.Values.cartoSecrets.natsAuthToken.existingSecret -}}
- name: BACKEND_MESSAGING_TRANSPORT
  value: "nats"
- name: BACKEND_MESSAGING_NATS_URL
  value: {{ include "carto.nats.url" $context | quote }}
- name: BACKEND_MESSAGING_NATS_MAX_PAYLOAD_BYTES
  value: {{ include "carto.nats.maxPayloadBytes" $context | quote }}
- name: BACKEND_MESSAGING_NATS_TOKEN
  valueFrom:
    secretKeyRef:
      {{- if $token.name }}
      name: {{ $token.name | quote }}
      key: {{ $token.key | quote }}
      {{- else }}
      name: {{ include "carto.nats.secretName" $context | quote }}
      key: "NATS_AUTH_TOKEN"
      {{- end }}
      {{- if .optional }}
      optional: true
      {{- end }}
{{- end -}}
{{- end -}}

{{/*
Trace settings of a CARTO backend service. Usage:
  include "carto.openTelemetry.env" (dict "context" $ "prefix" "MAPS_API_V3_")
"prefix" is the service's own settings prefix ("" for the unprefixed OPEN_TELEMETRY_* variables).
Omit it for a service that reads only the standard OTEL_* variables.
With OpenTelemetry disabled, keeps the local trace output of the debug log level.
*/}}
{{- define "carto.openTelemetry.env" -}}
{{- $context := .context -}}
{{- $otel := $context.Values.appConfigValues.openTelemetry -}}
{{- if $otel.enabled -}}
{{- $endpoint := trimSuffix "/" $otel.endpoint -}}
CARTO_TRACING_MODE: "remote"
{{- /* "remote" would also turn on the legacy Honeycomb client, which a collector cannot receive */}}
CARTO_BEELINE_ENABLED: "false"
{{- if hasKey . "prefix" }}
{{ .prefix }}OPEN_TELEMETRY_ENABLED: "true"
{{- /* The service's own endpoint takes precedence over OTEL_EXPORTER_OTLP_ENDPOINT */}}
{{ .prefix }}OPEN_TELEMETRY_TRACES_ENDPOINT: {{ printf "%s/v1/traces" $endpoint | quote }}
{{- /* The services start the SDK only with an API key; the collector ignores the header it is sent in */}}
{{ .prefix }}OPEN_TELEMETRY_API_KEY: "otel-collector"
{{- end }}
OTEL_EXPORTER_OTLP_ENDPOINT: {{ $endpoint | quote }}
{{- /* A started SDK otherwise builds its own OTLP log and metric exporters */}}
OTEL_LOGS_EXPORTER: "none"
OTEL_METRICS_EXPORTER: "none"
{{- with $otel.resourceAttributes }}
OTEL_RESOURCE_ATTRIBUTES: {{ . | quote }}
{{- end }}
{{- with $otel.propagators }}
OTEL_PROPAGATORS: {{ . | quote }}
{{- end }}
{{- with $otel.tracesSampler }}
OTEL_TRACES_SAMPLER: {{ . | quote }}
{{- end }}
{{- with $otel.tracesSamplerArg }}
OTEL_TRACES_SAMPLER_ARG: {{ . | toString | quote }}
{{- end }}
{{- else if eq $context.Values.appConfigValues.logLevel "debug" -}}
CARTO_TRACING_MODE: "local"
{{- end -}}
{{- end -}}

{{/*
Redirect URIs registered on the platform SPA client: workspace-www logs in from the bare origin,
accounts-www from its /acc/ app root. Must match accounts-api's tenant-up updateAuth0App
derivation, which overwrites this seed on the first TenantUp.
*/}}
{{- define "carto.authApi.spaClient.redirectUris" -}}
{{- printf "https://%s,https://%s/acc/" .Values.appConfigValues.selfHostedDomain .Values.appConfigValues.selfHostedDomain -}}
{{- end -}}

{{/*
The disconnected-mode environment package for the SPAs. Self-gated like
carto.disconnected.commonEnv, so consumers include it unconditionally. The authority must be the
issuer auth-api mints with, hence the shared helper — a mismatch fails the OIDC code flow.
*/}}
{{- define "carto.disconnected.wwwEnv" -}}
{{- if (include "carto.disconnected.enabled" .) -}}
REACT_APP_AUTH_PROVIDER: "oidc"
REACT_APP_OIDC_AUTHORITY: {{ include "carto.authApi.issuer" . | quote }}
REACT_APP_OIDC_CLIENT_ID: {{ .Values.appConfigValues.disconnected.spaClient.clientId | quote }}
{{- end -}}
{{- end -}}

{{/*
Shared by import-api, import-worker and the tenant-requirements-checker so the preflight validates the rules the app uses.
*/}}
{{- define "carto.importSources.env" -}}
IMPORT_BLOCK_PRIVATE_SOURCE_HOSTS: {{ .Values.appConfigValues.importBlockPrivateSourceHosts | quote }}
IMPORT_ALLOWED_IP_RANGES: {{ join "," .Values.appConfigValues.importAllowedIpRanges | quote }}
IMPORT_BLOCKED_DOMAINS: {{ join "," .Values.appConfigValues.importBlockedDomains | quote }}
{{- end -}}

{{/*
Shared by accounts-api and the tenant-requirements-checker so the preflight validates the relay the app uses.
*/}}
{{- define "carto.smtp.enabled" -}}
{{- if and (include "carto.disconnected.enabled" .) .Values.appConfigValues.disconnected.smtp.host -}}true{{- end -}}
{{- end -}}

{{- define "carto.smtp.env" -}}
{{- if (include "carto.smtp.enabled" .) -}}
{{- $smtp := .Values.appConfigValues.disconnected.smtp -}}
CARTO_SMTP_HOST: {{ $smtp.host | quote }}
CARTO_SMTP_PORT: {{ $smtp.port | quote }}
CARTO_SMTP_SECURE: {{ $smtp.secure | quote }}
CARTO_SMTP_FROM: {{ $smtp.from | quote }}
CARTO_SMTP_REJECT_UNAUTHORIZED: {{ $smtp.rejectUnauthorized | quote }}
{{- if $smtp.user }}
CARTO_SMTP_USER: {{ $smtp.user | quote }}
{{- end }}
{{- if $smtp.ca }}
CARTO_SMTP_CA: {{ include "carto.smtp.configMapMountAbsolutePath" . | quote }}
{{- end }}
{{- end -}}
{{- end -}}

{{- define "carto.smtp.ca.enabled" -}}
{{- if and (include "carto.smtp.enabled" .) .Values.appConfigValues.disconnected.smtp.ca -}}true{{- end -}}
{{- end -}}

{{- define "carto.smtp.configMapName" -}}
{{- printf "%s-%s" .Release.Name "smtp-ca" -}}
{{- end -}}

{{- define "carto.smtp.configMapMountDir" -}}
{{- print "/usr/src/certs/smtp-ca" -}}
{{- end -}}

{{- define "carto.smtp.configMapMountAbsolutePath" -}}
{{- printf "%s/ca.crt" (include "carto.smtp.configMapMountDir" .) -}}
{{- end -}}

{{/*
Base URL of the in-cluster accounts-api service. It is deployed only on disconnected installs,
which use it in place of CARTO's hosted accounts API.
*/}}
{{- define "carto.accountsApi.internalUrl" -}}
{{- printf "http://%s.%s.svc.%s" (include "carto.accountsApi.fullname" .) .Release.Namespace .Values.clusterDomain -}}
{{- end -}}

{{- define "carto.accountsApi.fullname" -}}
{{- printf "%s-accounts-api" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "carto.accountsApi.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.accountsApi.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{- define "carto.accountsApi.configmapName" -}}
{{- if .Values.accountsApi.existingConfigMap -}}
{{- .Values.accountsApi.existingConfigMap -}}
{{- else -}}
{{- include "carto.accountsApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{- define "carto.accountsApi.secretName" -}}
{{- if .Values.accountsApi.existingSecret -}}
{{- .Values.accountsApi.existingSecret -}}
{{- else -}}
{{- include "carto.accountsApi.fullname" . -}}
{{- end -}}
{{- end -}}

{{- define "carto.accountsApi.nodeOptions" -}}
{{- if eq (.Values.accountsApi.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.accountsApi.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.accountsApi.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.accountsApi.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{- define "carto.accountsSubscriber.fullname" -}}
{{- printf "%s-accounts-subscriber" (include "common.names.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "carto.accountsSubscriber.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.accountsSubscriber.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}

{{- define "carto.accountsSubscriber.nodeOptions" -}}
{{- if eq (.Values.accountsSubscriber.resources.limits.memory | toString | regexFind "[^0-9.]+") ("Mi") -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" (div (mul (.Values.accountsSubscriber.resources.limits.memory | toString | regexFind "[0-9.]+") .Values.accountsSubscriber.nodeProcessMaxOldSpacePercentage) 100) | quote -}}
{{- else -}}
{{- printf "--max-old-space-size=%d --max-semi-space-size=32" .Values.accountsSubscriber.defaultNodeProcessMaxOldSpace | quote -}}
{{- end -}}
{{- end -}}

{{- define "carto.accountsMigrations.image" -}}
{{- include "carto.images.image" (dict "imageRoot" .Values.accountsMigrations.image "global" .Values.global "Chart" .Chart) -}}
{{- end -}}


{{/*
Return the chart-wide topologySpreadConstraints preset (topologySpread) for one component. The
selector matches only that component's pods; pod-template-hash keeps a rollout's old ReplicaSet out
of the count.
Usage: include "carto.topologySpreadConstraints" (dict "component" "<component-label>" "context" $)
*/}}
{{- define "carto.topologySpreadConstraints" -}}
{{- $spread := .context.Values.topologySpread -}}
- maxSkew: {{ $spread.maxSkew }}
  topologyKey: {{ $spread.topologyKey }}
  whenUnsatisfiable: {{ $spread.whenUnsatisfiable }}
  labelSelector:
    matchLabels: {{- include "common.labels.matchLabels" .context | nindent 6 }}
      app.kubernetes.io/component: {{ .component }}
  matchLabelKeys:
    - pod-template-hash
{{- end -}}
