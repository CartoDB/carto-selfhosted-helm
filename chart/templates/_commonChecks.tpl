{{/* vim: set filetype=helm: */}}

{{/*
Return common collectors for preflights and support-bundle.
Pass the root context, or (merge (dict "preInstall" true) .) from the preflight, which runs before the release's Secrets exist.
*/}}
{{- define "carto.replicated.commonChecks.collectors" }}
  - runPod:
      collectorName: tenant-requirements-check
      name: tenant-requirements-check
      namespace: {{ .Release.Namespace | quote }}
      {{/*
      The pod runs every validator sequentially and only emits results once the whole pass
      finishes, so this budget must cover image pull plus the slowest full run. Keep headroom:
      too tight and transient image-pull/egress latency trips a false timeout that blocks install.
      */}}
      timeout: 300s
      podSpec:
        {{- if include "carto.podIdentity.enabled" . }}
        serviceAccountName: {{ template "carto.commonSA.serviceAccountName" . }}
        {{- end }}
        {{- with (include "common.images.renderPullSecrets" (dict "images" (list .Values.tenantRequirementsChecker.image) "context" $)) }}{{ . | nindent 8 }}{{- end }}
        restartPolicy: Never
        securityContext: {{- toYaml .Values.tenantRequirementsChecker.podSecurityContext | nindent 10 }}
        initContainers:
          - name: init-tenant-requirements-check
            image: {{ template "carto.tenantRequirementsChecker.collectorImage" . }}
            imagePullPolicy: {{ .Values.tenantRequirementsChecker.image.pullPolicy }}
            securityContext: {{- toYaml .Values.tenantRequirementsChecker.containerSecurityContext | nindent 14 }}
            resources: {{- toYaml .Values.tenantRequirementsChecker.resources | nindent 14 }}
            command: ["/bin/bash", "-c"]
            args:
              - |
                #!/bin/bash

                set -e

                # This script is used to transform environment variables in files
                # How to use it?
                # 1. Set the environment variables with the content of the files you want to create (e.g. MY__FILE_CONTENT="my content")
                # 2. Set the environment variables with the path of the files you want to create (e.g. MY__FILE_PATH="/path/to/my/file")
                # 3. Run the script

                # Extract the list of unique prefixes variables to transform in files (All ended with _FILE_CONTENT but only pick before the __FILE_CONTENT)
                PREFIXES=$(env | grep __FILE_CONTENT | awk -F__ '{print $1}' | sort | uniq)


                # Check that all prefixes have a corresponding __FILE_PATH
                for PREFIX in $PREFIXES; do
                  if [ -z "$(env | grep ${PREFIX}__FILE_PATH)" ]; then
                    echo "No path found for prefix $PREFIX"
                    exit 1
                  fi
                done

                # Transform the variables into files
                for PREFIX in $PREFIXES; do
                  FILE_PATH=$(env | grep "${PREFIX}__FILE_PATH" | awk -F= '{print $2}')
                  FILE_CONTENT=""

                  if [ "$(env | grep -c "${PREFIX}__FILE_CONTENT")" -eq 1 ]; then
                    FILE_CONTENT_VAR="${PREFIX}__FILE_CONTENT"
                    FILE_CONTENT=$(eval "echo \$$FILE_CONTENT_VAR")
                  else
                    for VAR_NAME in $(env | grep "${PREFIX}__FILE_CONTENT" | awk -F= '{print $1}' | sort -V); do
                      FILE_CONTENT="${FILE_CONTENT}$(eval "echo \$$VAR_NAME")"
                    done
                  fi

                  # Try decoding the content; if it succeeds, write decoded; else write raw
                  if echo "$FILE_CONTENT" | base64 -d >/dev/null 2>&1; then
                    echo "$FILE_CONTENT" | base64 -d > "$FILE_PATH"
                  else
                    echo "$FILE_CONTENT" > "$FILE_PATH"
                  fi
                done
            env:
              {{- if (include "carto.imagePullCheck.enabled" .) }}
              - name: IMAGE_PULL_CHECK_KEY__FILE_CONTENT
                {{- if .preInstall }}
                value: {{ include "carto.imagePullCredential.key" . | b64enc | quote }}
                {{- else }}
                valueFrom:
                  secretKeyRef:
                    name: {{ include "carto.google.secretName" . | quote }}
                    key: {{ include "carto.google.secretKey" . | quote }}
                {{- end }}
              - name: IMAGE_PULL_CHECK_KEY__FILE_PATH
                value: {{ include "carto.imagePullCheck.keyPath" . }}
              {{- end }}
              {{- if not .Values.commonBackendServiceAccount.enableGCPWorkloadIdentity }}
              {{- if eq .Values.cartoSecrets.defaultGoogleServiceAccount.existingSecret.name "" }}
              - name: DEFAULT_SERVICE_ACCOUNT_KEY__FILE_CONTENT
                value: {{ .Values.cartoSecrets.defaultGoogleServiceAccount.value | b64enc | quote }}
              {{- else }}
              - name: DEFAULT_SERVICE_ACCOUNT_KEY__FILE_CONTENT
                valueFrom:
                  secretKeyRef:
                    name: {{ .Values.cartoSecrets.defaultGoogleServiceAccount.existingSecret.name | quote }}
                    key: {{ .Values.cartoSecrets.defaultGoogleServiceAccount.existingSecret.key | quote }}
              {{- end }}
              - name: DEFAULT_SERVICE_ACCOUNT_KEY__FILE_PATH
                value: {{ include "carto.google.secretMountAbsolutePath" . }}
              {{- if ( include "carto.googleCloudStorageServiceAccountKey.used" . ) }}
              {{- if eq .Values.appSecrets.googleCloudStorageServiceAccountKey.existingSecret.name "" }}
              - name: STORAGE_SERVICE_ACCOUNT_KEY__FILE_CONTENT
                value: {{ .Values.appSecrets.googleCloudStorageServiceAccountKey.value | b64enc | quote }}
              {{- else }}
              - name: STORAGE_SERVICE_ACCOUNT_KEY__FILE_CONTENT
                valueFrom:
                  secretKeyRef:
                    name: {{ .Values.appSecrets.googleCloudStorageServiceAccountKey.existingSecret.name | quote }}
                    key: {{ .Values.appSecrets.googleCloudStorageServiceAccountKey.existingSecret.key | quote }}
              {{- end }}
              - name: STORAGE_SERVICE_ACCOUNT_KEY__FILE_PATH
                value: {{ include "carto.googleCloudStorageServiceAccountKey.secretMountAbsolutePath" . }}
              {{- end }}
              {{- end }}
              {{- if and .Values.externalPostgresql.sslEnabled .Values.externalPostgresql.sslCA }}
              {{/* We need to split the SSL CA content in chunks of 10000 characters */}}
              {{- include "carto.tenantRequirementsChecker.externalPostgresql.sslCA" . }}
              - name: POSTGRES_SSL_CA__FILE_PATH
                value: {{ include "carto.postgresql.configMapMountAbsolutePath" . }}
              {{- end }}
              {{- if and .Values.externalRedis.tlsEnabled .Values.externalRedis.tlsCA }}
              - name: REDIS_TLS_CA__FILE_CONTENT
                value: {{ .Values.externalRedis.tlsCA | b64enc | quote }}
              - name: REDIS_TLS_CA__FILE_PATH
                value: {{ include "carto.redis.configMapMountAbsolutePath" . }}
              {{- end }}
              {{- if (include "carto.trustedCACerts.hasInline" .) }}
              - name: PROXY_SSL_CA__FILE_CONTENT
                value: {{ include "carto.trustedCACerts.bundle" . | b64enc | quote }}
              - name: PROXY_SSL_CA__FILE_PATH
                value: {{ include "carto.trustedCACerts.configMapMountAbsolutePath" . }}
              {{- end }}
              {{- if and .Values.router.tlsCertificates.certificateValueBase64 .Values.router.tlsCertificates.privateKeyValueBase64 }}
              - name: ROUTER_SSL_CERT__FILE_CONTENT
                value: {{ .Values.router.tlsCertificates.certificateValueBase64 | quote }}
              - name: ROUTER_SSL_CERT__FILE_PATH
                value: "/etc/ssl/certs/cert.crt"
              - name: ROUTER_SSL_CERT_KEY__FILE_CONTENT
                value: {{ .Values.router.tlsCertificates.privateKeyValueBase64 | quote }}
              - name: ROUTER_SSL_CERT_KEY__FILE_PATH
                value: "/etc/ssl/certs/cert.key"
              {{- end }}
              {{- if (include "carto.smtp.ca.enabled" .) }}
              - name: SMTP_CA__FILE_CONTENT
                value: {{ .Values.appConfigValues.disconnected.smtp.ca | b64enc | quote }}
              - name: SMTP_CA__FILE_PATH
                value: {{ include "carto.smtp.configMapMountAbsolutePath" . }}
              {{- end }}
            volumeMounts:
              - name: gcp-default-service-account-key
                mountPath: {{ include "carto.google.secretMountDir" . }}
                readOnly: false
              {{- if ( include "carto.googleCloudStorageServiceAccountKey.used" . ) }}
              - name: gcp-buckets-service-account-key
                mountPath: {{ include "carto.googleCloudStorageServiceAccountKey.secretMountDir" . }}
                readOnly: false
              {{- end }}
              {{- if and .Values.externalPostgresql.sslEnabled .Values.externalPostgresql.sslCA }}
              - name: postgresql-ssl-ca
                mountPath: {{ include "carto.postgresql.configMapMountDir" . }}
                readOnly: false
              {{- end }}
              {{- if and .Values.externalRedis.tlsEnabled .Values.externalRedis.tlsCA }}
              - name: redis-tls-ca
                mountPath: {{ include "carto.redis.configMapMountDir" . }}
                readOnly: false
              {{- end }}
              {{- if (include "carto.trustedCACerts.hasInline" .) }}
              - name: trusted-ca-certs
                mountPath: {{ include "carto.trustedCACerts.configMapMountDir" . }}
                readOnly: false
              {{- end }}
              {{- if and .Values.router.tlsCertificates.certificateValueBase64 .Values.router.tlsCertificates.privateKeyValueBase64 }}
              - name: router-tls-cert-and-key
                mountPath: /etc/ssl/certs/
                readOnly: false
              {{- end }}
              {{- if (include "carto.smtp.ca.enabled" .) }}
              - name: smtp-ca
                mountPath: {{ include "carto.smtp.configMapMountDir" . }}
                readOnly: false
              {{- end }}
        containers:
          - name: run-tenants-requirements-check
            image: {{ template "carto.tenantRequirementsChecker.collectorImage" . }}
            imagePullPolicy: {{ .Values.tenantRequirementsChecker.image.pullPolicy }}
            securityContext: {{- toYaml .Values.tenantRequirementsChecker.containerSecurityContext | nindent 14 }}
            resources: {{- toYaml .Values.tenantRequirementsChecker.resources | nindent 14 }}
            env:
              {{- if .Values.externalPostgresql.awsEksPodIdentityEnabled }}
              - name: CARTO_SELFHOSTED_AWS_EKS_POD_IDENTITY_METADATA_DB_ENABLED
                value: "true"
              - name: CARTO_SELFHOSTED_AWS_RDS_METADATA_REGION
                value: {{ .Values.externalPostgresql.awsRdsRegion | quote }}
              {{- end }}
              {{- if .Values.appConfigValues.awsEksPodIdentityBucketsEnabled }}
              - name: CARTO_SELFHOSTED_AWS_EKS_POD_IDENTITY_S3_ENABLED
                value: "true"
              {{- end }}
              {{- if (include "carto.featureFlags.enabled" .) }}
              - name: OVERRIDDEN_FEATURE_FLAGS
                value: {{ include "carto.featureFlags.overriddenFeatureFlags" . | quote }}
              {{- end }}
              {{- with (include "carto.tenantRequirementsChecker.enabledPreflights" .) }}
              - name: ENABLED_PREFLIGHTS
                value: {{ . | quote }}
              {{- end }}
              {{- if (include "carto.imagePullCheck.enabled" .) }}
              - name: IMAGE_PULL_CHECK_IMAGE
                value: {{ include "carto.tenantRequirementsChecker.image" . | quote }}
              - name: IMAGE_PULL_CHECK_KEY_FILE
                value: {{ include "carto.imagePullCheck.keyPath" . }}
              {{- end }}
              {{- with (include "carto.nats.clientEnv" (dict "context" $ "optional" true)) }}{{ . | nindent 14 }}{{- end }}
              - name: PUBSUB_PROJECT_ID
                value: {{ .Values.cartoConfigValues.selfHostedGcpProjectId | quote }}
              - name: PUBSUB_CUSTOM_DOMAIN
                value: {{ .Values.cartoConfigValues.pubsubDomain | quote }}
              - name: TENANT_REQUIREMENTS_CHECKER_PUBSUB_TENANT_BUS_TOPIC
                value: projects/{{ .Values.cartoConfigValues.selfHostedGcpProjectId }}/topics/tenant-bus
              - name: TENANT_REQUIREMENTS_CHECKER_PUBSUB_TENANT_BUS_SUBSCRIPTION
                value: projects/{{ .Values.cartoConfigValues.selfHostedGcpProjectId }}/subscriptions/tenant-bus-tenant-requirements-checker-sub
            {{- include "carto.replicated.tenantRequirementsChecker.customerValues" . | nindent 12 }}
            {{- include "carto.replicated.tenantRequirementsChecker.customerSecrets" . | nindent 12 }}
            volumeMounts:
              - name: gcp-default-service-account-key
                mountPath: {{ include "carto.google.secretMountDir" . }}
                readOnly: true
              {{- if ( include "carto.googleCloudStorageServiceAccountKey.used" . ) }}
              - name: gcp-buckets-service-account-key
                mountPath: {{ include "carto.googleCloudStorageServiceAccountKey.secretMountDir" . }}
                readOnly: true
              {{- end }}
              {{- if and .Values.externalPostgresql.sslEnabled .Values.externalPostgresql.sslCA }}
              - name: postgresql-ssl-ca
                mountPath: {{ include "carto.postgresql.configMapMountDir" . }}
                readOnly: true
              {{- end }}
              {{- if and .Values.externalRedis.tlsEnabled .Values.externalRedis.tlsCA }}
              - name: redis-tls-ca
                mountPath: {{ include "carto.redis.configMapMountDir" . }}
                readOnly: true
              {{- end }}
              {{- if (include "carto.trustedCACerts.enabled" .) }}
              - name: trusted-ca-certs
                mountPath: {{ include "carto.trustedCACerts.configMapMountDir" . }}
                readOnly: true
              {{- end }}
              {{- if and .Values.router.tlsCertificates.certificateValueBase64 .Values.router.tlsCertificates.privateKeyValueBase64 }}
              - name: router-tls-cert-and-key
                mountPath: /etc/ssl/certs/
                readOnly: true
              {{- end }}
              {{- if (include "carto.smtp.ca.enabled" .) }}
              - name: smtp-ca
                mountPath: {{ include "carto.smtp.configMapMountDir" . }}
                readOnly: true
              {{- end }}
        volumes:
          - name: gcp-default-service-account-key
            emptyDir:
              sizeLimit: 8Mi
          {{- if ( include "carto.googleCloudStorageServiceAccountKey.used" . ) }}
          - name: gcp-buckets-service-account-key
            emptyDir:
              sizeLimit: 8Mi
          {{- end }}
          {{- if and .Values.externalPostgresql.sslEnabled .Values.externalPostgresql.sslCA }}
          - name: postgresql-ssl-ca
            emptyDir:
              sizeLimit: 8Mi
          {{- end }}
          {{- if and .Values.externalRedis.tlsEnabled .Values.externalRedis.tlsCA }}
          - name: redis-tls-ca
            emptyDir:
              sizeLimit: 8Mi
          {{- end }}
          {{- if (include "carto.trustedCACerts.hasInline" .) }}
          - name: trusted-ca-certs
            emptyDir:
              sizeLimit: 1Mi
          {{- else if (include "carto.trustedCACerts.enabled" .) }}
          - name: trusted-ca-certs
            configMap:
              name: {{ include "carto.trustedCACerts.configMapName" . }}
          {{- end }}
          {{- if and .Values.router.tlsCertificates.certificateValueBase64 .Values.router.tlsCertificates.privateKeyValueBase64 }}
          - name: router-tls-cert-and-key
            emptyDir:
              sizeLimit: 1Mi
          {{- end }}
          {{- if (include "carto.smtp.ca.enabled" .) }}
          - name: smtp-ca
            emptyDir:
              sizeLimit: 1Mi
          {{- end }}
{{- /* KOTS only. */}}
{{- if .Values.replicated.enabled }}
  - registryImages:
      namespace: {{ .Release.Namespace | quote }}
      {{/*
        We cannot use the imagePullSecrets template that we have because the registryImages collector needs a single imagePullSecret.
      */}}
      imagePullSecret:
        name: carto-registry
      images:
        - {{ template "carto.accountsWww.image" . }}
        - {{ template "carto.cdnInvalidatorSub.image" . }}
        - {{ template "carto.httpCache.image" . }}
        - {{ template "carto.importApi.image" . }}
        - {{ template "carto.importWorker.image" . }}
        - {{ template "carto.ldsApi.image" . }}
        - {{ template "carto.mapsApi.image" . }}
        - {{ template "carto.notifier.image" . }}
        - {{ template "carto.router.image" . }}
        - {{ template "carto.sqlWorker.image" . }}
        - {{ template "carto.workspaceApi.image" . }}
        - {{ template "carto.workspaceMigrations.image" . }}
        - {{ template "carto.workspaceSubscriber.image" . }}
        - {{ template "carto.workspaceWww.image" . }}
        - {{ template "carto.tenantRequirementsChecker.image" . }}
        {{- if (include "carto.disconnected.enabled" .) }}
        - {{ template "carto.authApi.image" . }}
        - {{ template "carto.authMigrations.image" . }}
        - {{ template "carto.accountsApi.image" . }}
        - {{ template "carto.accountsSubscriber.image" . }}
        - {{ template "carto.accountsMigrations.image" . }}
        - {{ template "carto.nats.image" . }}
        {{- end }}
{{- end }}
{{- end -}}

{{/*
Every preflight tenant-requirements-checker accepts in ENABLED_PREFLIGHTS, with the validator its
results are logged under. The checker rejects an ENABLED_PREFLIGHTS name it does not know, and on
disconnected installs reports a preflight missing here as skipped, so a new checker preflight must be
added here in the same release.
*/}}
{{- define "carto.tenantRequirementsChecker.preflights" -}}
workspace-database: WorkspaceDatabaseValidator
accounts-database: AccountsDatabaseValidator
ai-database: AiDatabaseValidator
buckets: BucketsValidator
service-account: ServiceAccountValidator
redis: RedisValidator
pubsub: PubSubValidator
egress-requirements: EgressRequirementsValidator
certificates: CertificatesValidator
feature-flags: FeatureFlagsValidator
smtp: SmtpValidator
image-registry: ImageRegistryValidator
{{- end -}}

{{/*
Preflights the checker leaves out, reporting their checks as skipped, and the analyzers drop.
Disconnected installs run the event bus in-cluster and reach no internet endpoint, so the Pub/Sub
publish/listen check, every egress check and the service account check (which reads a Google Cloud
Storage bucket) would block an air-gapped install.
*/}}
{{- define "carto.tenantRequirementsChecker.excludedPreflights" -}}
{{- if (include "carto.disconnected.enabled" .) -}}
{{- list "egress-requirements" "service-account" "pubsub" | toYaml -}}
{{- else -}}
[]
{{- end -}}
{{- end -}}

{{/*
ENABLED_PREFLIGHTS for the checker: every preflight but the excluded ones, or empty to run them all.
*/}}
{{- define "carto.tenantRequirementsChecker.enabledPreflights" -}}
{{- $excluded := include "carto.tenantRequirementsChecker.excludedPreflights" . | fromYamlArray -}}
{{- if $excluded -}}
{{- $enabled := list -}}
{{- range $name, $_ := include "carto.tenantRequirementsChecker.preflights" . | fromYaml -}}
{{- if not (has $name $excluded) -}}
{{- $enabled = append $enabled $name -}}
{{- end -}}
{{- end -}}
{{- join "," $enabled -}}
{{- end -}}
{{- end -}}

{{/*
Return common analyzers for preflights and support-bundle.
NOTE: Remember that with the ingress testing mode the components are not deployed, so take it into account when adding a new preflight!!
*/}}
{{- define "carto.replicated.commonChecks.analyzers" }}
  {{- $preflightsDict := dict
      "WorkspaceDatabaseValidator" (list "Check_database_connection" "Check_database_encoding" "Check_user_has_right_permissions" "Check_database_version")
      "ServiceAccountValidator" (list "Check_valid_service_account")
      "BucketsValidator" (list "Check_assets_bucket" "Check_temp_bucket")
      "EgressRequirementsValidator" (list "Check_CARTO_Auth_connectivity" "Check_PubSub_connectivity" "Check_Google_Storage_connectivity" "Check_release_channels_connectivity" "Check_Google_Storage_connectivity" "Check_CARTO_images_registry_connectivity" "Check_TomTom_connectivity" "Check_TravelTime_connectivity")
      "PubSubValidator" (list "Check_publish_and_listen_to_topic")
  }}
  {{- $checkerPreflights := include "carto.tenantRequirementsChecker.preflights" . | fromYaml }}
  {{- range $name := include "carto.tenantRequirementsChecker.excludedPreflights" . | fromYamlArray }}
  {{- $_ := unset $preflightsDict (get $checkerPreflights $name) -}}
  {{- end }}
  
  {{/* Add optional analyzers to the preflightsDict */}}

  {{- $preflightOptionalList := list
      "Check_TravelTime_connectivity"
      "Check_TomTom_connectivity"
  }}

  {{/*
  When an S3-compatible split-horizon external URL is configured, the checker also emits the
  browser-facing (external) bucket checks. They are non-authoritative (CORS is enforced by the
  browser, not by the checker), so they are registered as warn outcomes rather than fail.
  */}}
  {{- if and (eq .Values.appConfigValues.storageProvider "s3") .Values.appConfigValues.s3ExternalUrl }}
  {{- $_ := set $preflightsDict "BucketsValidator" (list "Check_assets_bucket" "Check_temp_bucket" "Check_assets_bucket_external" "Check_temp_bucket_external") -}}
  {{- $preflightOptionalList = append $preflightOptionalList "Check_assets_bucket_external" -}}
  {{- $preflightOptionalList = append $preflightOptionalList "Check_temp_bucket_external" -}}
  {{- end }}

  {{/*
  Browser direct uploads/downloads hit the bucket host (a different origin than the app) on
  every storage provider, so the bucket needs a CORS policy allowing the app origin. The
  checker probes this with a live OPTIONS preflight; these checks always run and block install
  (fail, not warn) because import and asset flows are broken without a correct CORS policy.
  */}}
  {{- $_ := set $preflightsDict "BucketsValidator" (concat (index $preflightsDict "BucketsValidator") (list "Check_assets_bucket_CORS_sanity_check" "Check_temp_bucket_CORS_sanity_check")) -}}

  {{/*
  We push conditionally new analyzers for the feature flags if the customer defined overridden feature flags
  */}}
  {{- if (include "carto.featureFlags.enabled" .) }}
  {{- $_ := set $preflightsDict "FeatureFlagsValidator" (list "Check_valid_feature_flags") -}}
  {{- end }}
  {{/*
  */}}
  {{/*
  We push conditionally new analyzers for the certs provided if they're provided for: Postgres, Redis and Router SSL
  */}}
  {{- $certChecks := list }}
  {{- if and .Values.router.tlsCertificates.certificateValueBase64 .Values.router.tlsCertificates.privateKeyValueBase64 }}
  {{- $certChecks = append $certChecks "Check_Router_certificate" }}
  {{- end }}
  {{- if and .Values.externalPostgresql.sslEnabled .Values.externalPostgresql.sslCA }}
  {{- $certChecks = append $certChecks "Check_Postgres_certificate" }}
  {{- end }}
  {{- if and .Values.externalRedis.tlsEnabled .Values.externalRedis.tlsCA }}
  {{- $certChecks = append $certChecks "Check_Redis_certificate" }}
  {{- end }}
  {{- if gt (len $certChecks) 0 }}
  {{- $_ := set $preflightsDict "CertificatesValidator" $certChecks -}}
  {{- end }}
  {{/*
  We just need to add the RedisValidator to the preflightsDict if the externalRedis is enabled
  */}}
  {{- if not .Values.internalRedis.enabled }}
  {{- $_ := set $preflightsDict "RedisValidator" (list "Check_redis_connection" "Check_redis_multiple_databases_support") }}
  {{- end }}
  {{/*
  The aiProxy/LiteLLM database (externalPostgresql.aiProxyDatabaseName) is a customer-precreated
  database on the platform PostgreSQL, used only when AI features are enabled; fail early if unreachable.
  */}}
  {{- if .Values.appConfigValues.aiFeaturesEnabled }}
  {{- $_ := set $preflightsDict "AiDatabaseValidator" (list "Check_AI_proxy_database_connection") -}}
  {{- end }}
  {{/*
  A rejected image pull key warns instead of blocking the install.
  */}}
  {{- if (include "carto.imagePullCheck.enabled" .) }}
  {{- $_ := set $preflightsDict "ImageRegistryValidator" (list "Check_CARTO_images_registry_authentication") -}}
  {{- $preflightOptionalList = append $preflightOptionalList "Check_CARTO_images_registry_authentication" -}}
  {{- end }}
  {{/*
  Disconnected mode requires the pre-created accounts database (same PostgreSQL and credentials
  as the workspace one, separate database); fail early if it is missing or unreachable.
  */}}
  {{- if (include "carto.disconnected.enabled" .) }}
  {{- $_ := set $preflightsDict "AccountsDatabaseValidator" (list "Check_accounts_database_connection") -}}
  {{/*
  SMTP is optional: with no relay configured the check passes as "email disabled", so it only
  blocks when a configured relay is unreachable or misconfigured.
  */}}
  {{- $_ := set $preflightsDict "SmtpValidator" (list "Check_SMTP_connection") -}}
  {{- end }}
  {{- range $preflight, $preflightChecks  := $preflightsDict }}
  {{- range $preflightCheckName := $preflightChecks }}
  - jsonCompare:
      checkName: {{ $preflightCheckName | replace "_" " " }}
      fileName: tenant-requirements-check/tenant-requirements-check.log
      path: "{{ $preflight }}.{{ $preflightCheckName }}.status"
      value: |
        "passed"
      outcomes:
        - pass:
            when: "true"
            message: "{{ printf "{{ .%s.%s.info }}" $preflight $preflightCheckName }}"
      {{- if has $preflightCheckName $preflightOptionalList}}
        - warn:
            when: "false"
            message: "{{ printf "{{ .%s.%s.info }}" $preflight $preflightCheckName }}"
      {{- else }}
        - fail:
            when: "false"
            message: "{{ printf "{{ .%s.%s.info }}" $preflight $preflightCheckName }}"
      {{- end }}  
  {{- end }}
  {{- end }}
  {{/*
  Warns when the checker log has no registry authentication result.
  */}}
  {{- if (include "carto.imagePullCheck.enabled" .) }}
  - textAnalyze:
      checkName: "CARTO images registry authentication was checked (if not, the checker did not run or does not include this check)"
      fileName: tenant-requirements-check/tenant-requirements-check.log
      regex: Check_CARTO_images_registry_authentication
      outcomes:
        - pass:
            when: "true"
            message: The checker ran the registry authentication check.
        - warn:
            when: "false"
            message: The registry authentication was not checked. The checker did not run or does not include this check.
  {{- end }}
  {{/*
  Commented until replicated fixes this: https://github.com/replicated-collab/carto-replicated/issues/30
  */}}
  # - registryImages:
  #   checkName: Carto Registry Images
  #    outcomes:
  #      - fail:
  #          when: "missing > 0"
  #          message: Images are missing from registry
  #      - warn:
  #          when: "errors > 0"
  #          message: Failed to check if images are present in registry
  #      - pass:
  #          message: All Carto images are available
  {{/*
  We only can run the following preflight checks and get the platform distribution when a cluster role is created.
  Otherwise, we cannot obtain this info
  */}}
  {{- if ne .Values.replicated.platformDistribution "" }}
  - clusterVersion:
      outcomes:
        - fail:
            when: "< 1.29.0"
            message: The application requires Kubernetes 1.29.0 or later, and recommends 1.30.0 or later.
            uri: https://kubernetes.io/releases
        - warn:
            when: "< 1.30.0"
            message: Your cluster meets the minimum version of Kubernetes, but we recommend you update to 1.30.0 or later.
            uri: https://kubernetes.io/releases
        - pass:
            message: Your cluster meets the recommended and required versions of Kubernetes.
  - containerRuntime:
      outcomes:
        - pass:
            when: "== containerd"
            message: containerd container runtime was found.
        - fail:
            message: Did not find containerd container runtime.
  - distribution:
      outcomes:
        - fail:
            when: "== docker-desktop"
            message: The application does not support Docker Desktop clusters.
        - fail:
            when: "== microk8s"
            message: The application does not support MicroK8s clusters.
        - fail:
            when: "== minikube"
            message: The application does not support minikube clusters.
        - fail:
            when: "== digitalocean"
            message: The application does not support digitalocean platform.
        - pass:
            when: "== eks"
            message: EKS is a supported distribution.
        - pass:
            when: "== gke"
            message: GKE is a supported distribution.
        - pass:
            when: "== aks"
            message: AKS is a supported distribution.
        - pass:
            when: "== openShift"
            message: OpenShift is a supported distribution.
        # Will be supported in the future
        - pass:
            when: "== embedded-cluster"
            message: Using single VM deployment.
        - warn:
            message: Unable to determine the distribution of Kubernetes.
  - nodeResources:
      checkName: The cluster should contain at least 6 cores
      outcomes:
        - fail:
            when: "sum(cpuCapacity) < 6"
            message: The cluster must contain at least 6 cores. ➡️ Ignore if you have auto-scale enabled in your cluster.
        - pass:
            message: There are at least 6 cores in the cluster.
  - nodeResources:
      checkName: The cluster should contain at least 16 Gi of RAM memory
      outcomes:
        - fail:
            when: "sum(memoryAllocatable) < 16Gi"
            message: The cluster must contain at least 16Gi of RAM memory. ➡️ Ignore if you have auto-scale enabled in your cluster.
        - pass:
            message: There are at least 16 Gi in the cluster.
  {{- end }}
  {{- if .Values.gateway.enabled }}
  - customResourceDefinition:
      checkName: Gateway API available
      customResourceDefinitionName: gateways.gateway.networking.k8s.io
      outcomes:
        - fail:
            message: Gateway API is not enabled for your cluster. Please enable it to continue.
        - pass:
            message: Gateway API is enabled for your cluster.
  {{- end }}
  {{/*
  The checker pod name is fixed, so a pod left by an interrupted or concurrent run blocks the next one.
  */}}
  - textAnalyze:
      checkName: No checker pod left from an earlier run
      fileName: cluster-resources/pods/{{ .Release.Namespace }}.json
      regex: '"name":\s*"tenant-requirements-check"'
      ignoreIfNoFiles: true
      outcomes:
        - warn:
            when: "true"
            message: "A tenant-requirements-check pod from an earlier or concurrent run exists in namespace {{ .Release.Namespace }}, so the checks did not run. Delete it with `kubectl delete pod tenant-requirements-check -n {{ .Release.Namespace }}` and run them again."
        - pass:
            when: "false"
            message: No checker pod was left from an earlier run.
{{- end -}}

{{/*
Return customer values to use in preflights and support-bundle
*/}}
{{- define "carto.replicated.tenantRequirementsChecker.customerValues" }}
  - name: CARTO_SELFHOSTED_VERSION
    value: {{ .Chart.AppVersion | quote }}
  - name: CARTO_SELFHOSTED_DOMAIN
    value: {{ .Values.appConfigValues.selfHostedDomain | quote }}
  - name: REDIS_CACHE_PREFIX 
    value: "onprem"
  - name: REDIS_HOST
    value: {{ include "carto.redis.host" . | quote }}
  - name: REDIS_PORT
    value: {{ include "carto.redis.port" . | quote }}
  - name: REDIS_DB
    value: "0"
  - name: LITELLM_REDIS_DB
    value: "1"
  - name: REDIS_TLS_ENABLED
    value: {{ .Values.externalRedis.tlsEnabled | quote }}
  {{- if and .Values.externalRedis.tlsEnabled .Values.externalRedis.tlsCA }}
  - name: REDIS_TLS_CA
    value: {{ include "carto.redis.configMapMountAbsolutePath" . }}
  {{- end }}
  - name: WORKSPACE_POSTGRES_HOST
    value: {{ include "carto.postgresql.host" . | quote }}
  - name: WORKSPACE_POSTGRES_PORT
    value: {{ include "carto.postgresql.port" . | quote }}
  - name: WORKSPACE_POSTGRES_DB
    value: {{ include "carto.postgresql.databaseName" . | quote }}
  - name: WORKSPACE_POSTGRES_USER
    value: {{ include "carto.postgresql.user" . | quote }}
  - name: WORKSPACE_POSTGRES_SSL_ENABLED
    value: {{ .Values.externalPostgresql.sslEnabled | quote }}
  {{- if and .Values.externalPostgresql.sslEnabled .Values.externalPostgresql.sslCA }}
  - name: WORKSPACE_POSTGRES_SSL_CA
    value: {{ include "carto.postgresql.configMapMountAbsolutePath" . }}
  {{- end }}
  {{- if .Values.appConfigValues.aiFeaturesEnabled }}
  - name: AIPROXY_POSTGRES_DB
    value: {{ .Values.externalPostgresql.aiProxyDatabaseName | quote }}
  {{- end }}
  {{- if (include "carto.disconnected.enabled" .) }}
  - name: ACCOUNTS_POSTGRES_DB
    value: {{ .Values.externalPostgresql.accountsDatabaseName | quote }}
  {{- end }}
  {{- range $name, $value := (include "carto.smtp.env" . | fromYaml) }}
  - name: {{ $name }}
    value: {{ $value | quote }}
  {{- end }}
  - name: WORKSPACE_TENANT_ID
    value: {{ .Values.cartoConfigValues.selfHostedTenantId | quote }}
  {{- if not .Values.commonBackendServiceAccount.enableGCPWorkloadIdentity }}
  - name: GOOGLE_APPLICATION_CREDENTIALS
    value: {{ include "carto.google.secretMountAbsolutePath" . }}
  {{- end }}
  - name: WORKSPACE_THUMBNAILS_BUCKET
    value: {{ .Values.appConfigValues.workspaceThumbnailsBucket | quote }}
  - name: WORKSPACE_IMPORTS_BUCKET
    value: {{ .Values.appConfigValues.workspaceImportsBucket | quote }}
  - name: WORKSPACE_THUMBNAILS_PROVIDER
    value: {{ .Values.appConfigValues.storageProvider | quote }}
  - name: WORKSPACE_IMPORTS_PROVIDER
    value: {{ .Values.appConfigValues.storageProvider | quote }}
  - name: WORKSPACE_THUMBNAILS_PUBLIC
    value: {{ .Values.appConfigValues.workspaceThumbnailsPublic | quote }}
  - name: WORKSPACE_IMPORTS_PUBLIC
    value: {{ .Values.appConfigValues.workspaceImportsPublic | quote }}
  {{- if eq .Values.appConfigValues.storageProvider "gcp" }}
  {{- if .Values.appConfigValues.googleCloudStorageProjectId }}
  - name: WORKSPACE_IMPORTS_PROJECTID
    value: {{ .Values.appConfigValues.googleCloudStorageProjectId | quote }}
  - name: WORKSPACE_THUMBNAILS_PROJECTID
    value: {{ .Values.appConfigValues.googleCloudStorageProjectId | quote }}
  {{- end }}
  {{- if ( include "carto.googleCloudStorageServiceAccountKey.used" . ) }}
  - name: WORKSPACE_IMPORTS_KEYFILENAME
    value: {{ include "carto.googleCloudStorageServiceAccountKey.secretMountAbsolutePath" . }}
  - name: WORKSPACE_THUMBNAILS_KEYFILENAME
    value: {{ include "carto.googleCloudStorageServiceAccountKey.secretMountAbsolutePath" . }}
  {{- else }}
  {{- if not .Values.commonBackendServiceAccount.enableGCPWorkloadIdentity }}
  - name: WORKSPACE_IMPORTS_KEYFILENAME
    value: {{ include "carto.google.secretMountAbsolutePath" . }}
  - name: WORKSPACE_THUMBNAILS_KEYFILENAME
    value: {{ include "carto.google.secretMountAbsolutePath" . }}
  {{- end }}
  {{- end }}
  {{- end }}
  {{- if eq .Values.appConfigValues.storageProvider "s3" }}
  - name: WORKSPACE_THUMBNAILS_REGION
    value: {{ .Values.appConfigValues.awsS3Region | quote }}
  - name: WORKSPACE_IMPORTS_REGION
    value: {{ .Values.appConfigValues.awsS3Region | quote }}
  {{- if .Values.appConfigValues.s3Endpoint }}
  - name: WORKSPACE_THUMBNAILS_ENDPOINT
    value: {{ .Values.appConfigValues.s3Endpoint | quote }}
  - name: WORKSPACE_IMPORTS_ENDPOINT
    value: {{ .Values.appConfigValues.s3Endpoint | quote }}
  {{- end }}
  {{- if .Values.appConfigValues.s3ExternalUrl }}
  - name: WORKSPACE_THUMBNAILS_EXTERNAL_URL
    value: {{ .Values.appConfigValues.s3ExternalUrl | quote }}
  - name: WORKSPACE_IMPORTS_EXTERNAL_URL
    value: {{ .Values.appConfigValues.s3ExternalUrl | quote }}
  {{- end }}
  {{- if .Values.appConfigValues.s3ForcePathStyle }}
  - name: WORKSPACE_THUMBNAILS_FORCE_PATH_STYLE
    value: {{ .Values.appConfigValues.s3ForcePathStyle | quote }}
  - name: WORKSPACE_IMPORTS_FORCE_PATH_STYLE
    value: {{ .Values.appConfigValues.s3ForcePathStyle | quote }}
  {{- end }}
  {{- end }}
  {{- if eq .Values.appConfigValues.storageProvider "azure-blob" }}
  - name: WORKSPACE_THUMBNAILS_STORAGE_ACCOUNT
    value: {{ .Values.appConfigValues.azureStorageAccount | quote }}
  - name: WORKSPACE_IMPORTS_STORAGE_ACCOUNT
    value: {{ .Values.appConfigValues.azureStorageAccount | quote }}
  {{- end }}
  {{- if (include "carto.trustedCACerts.enabled" .) }}
  - name: NODE_EXTRA_CA_CERTS
    value: {{ include "carto.trustedCACerts.configMapMountAbsolutePath" . | quote }}
  {{- end }}
  {{- if .Values.externalProxy.enabled }}
  - name: HTTP_PROXY
    value: {{ include "carto.proxy.computedConnectionString" . | quote }}
  - name: http_proxy
    value: {{ include "carto.proxy.computedConnectionString" . | quote }}
  - name: HTTPS_PROXY
    value: {{ include "carto.proxy.computedConnectionString" . | quote }}
  - name: https_proxy
    value: {{ include "carto.proxy.computedConnectionString" . | quote }}
  - name: GRPC_PROXY
    value: {{ include "carto.proxy.computedConnectionString" . | quote }}
  - name: grpc_proxy
    value: {{ include "carto.proxy.computedConnectionString" . | quote }}
  - name: NODE_TLS_REJECT_UNAUTHORIZED
    value: {{ ternary "1" "0" .Values.externalProxy.sslRejectUnauthorized | quote }}
  {{- if gt (len .Values.externalProxy.excludedDomains) 0 }}
  - name: NO_PROXY
    value: {{ join "," .Values.externalProxy.excludedDomains | quote }}
  - name: no_proxy
    value: {{ join "," .Values.externalProxy.excludedDomains | quote }}
  {{- end }}
  {{- end }}
  {{- if and .Values.router.tlsCertificates.certificateValueBase64 .Values.router.tlsCertificates.privateKeyValueBase64 }}
  - name: ROUTER_SSL_CERT
    value: "/etc/ssl/certs/cert.crt"
  - name: ROUTER_SSL_CERT_KEY
    value: "/etc/ssl/certs/cert.key"
  {{- end }}
{{- end -}}

{{/*
Return customer secrets to use in preflights and support-bundle
*/}}
{{- define "carto.replicated.tenantRequirementsChecker.customerSecrets" }}
  {{- if eq .Values.externalPostgresql.existingSecret "" }}
  - name: WORKSPACE_POSTGRES_PASSWORD
    value: {{ .Values.externalPostgresql.password | quote }}
  {{- else }}
  - name: WORKSPACE_POSTGRES_PASSWORD
    valueFrom:
      secretKeyRef:
        name: {{ include "carto.postgresql.secretName" . }}
        key: {{ include "carto.postgresql.secret.key" . | quote }}
  {{- end -}}
  {{- if eq .Values.externalRedis.existingSecret "" }}
  - name: REDIS_PASSWORD
    value: {{ .Values.externalRedis.password | quote }}
  {{- else }}
  - name: REDIS_PASSWORD
    valueFrom:
      secretKeyRef:
        name: {{ include "carto.redis.secretName" . }}
        key: {{ include "carto.redis.existingsecret.key" . | quote }}
  {{- end -}}
  {{- if eq .Values.cartoSecrets.launchDarklySdkKey.existingSecret.name "" }}
  - name: LAUNCHDARKLY_SDK_KEY
    value: {{ .Values.cartoSecrets.launchDarklySdkKey.value | quote }}
  {{- else -}}
  {{ include "carto._utils.generateSecretDef" (dict "var" "LAUNCHDARKLY_SDK_KEY" "context" .) | nindent 2 }}
  {{- end -}}
  {{- if (include "carto.smtp.enabled" .) -}}
  {{- if eq .Values.appSecrets.smtpPassword.existingSecret.name "" }}
  - name: CARTO_SMTP_PASSWORD
    value: {{ .Values.appSecrets.smtpPassword.value | quote }}
  {{- else -}}
  {{ include "carto._utils.generateSecretDef" (dict "var" "CARTO_SMTP_PASSWORD" "context" .) | nindent 2 }}
  {{- end -}}
  {{- end -}}
  {{- if eq .Values.appConfigValues.storageProvider "s3" -}}
  {{- if eq .Values.appSecrets.awsAccessKeyId.existingSecret.name "" }}
  - name: WORKSPACE_THUMBNAILS_ACCESSKEYID
    value: {{ .Values.appSecrets.awsAccessKeyId.value | quote }}
  {{- else -}}
  {{ include "carto._utils.generateSecretDef" (dict "var" "WORKSPACE_THUMBNAILS_ACCESSKEYID" "context" .) | nindent 2 }}
  {{- end -}}
  {{- if eq .Values.appSecrets.awsAccessKeyId.existingSecret.name "" }}
  - name: WORKSPACE_IMPORTS_ACCESSKEYID
    value: {{ .Values.appSecrets.awsAccessKeyId.value | quote }}
  {{- else -}}
  {{ include "carto._utils.generateSecretDef" (dict "var" "WORKSPACE_IMPORTS_ACCESSKEYID" "context" .) | nindent 2 }}
  {{- end -}}
  {{- if eq .Values.appSecrets.awsAccessKeySecret.existingSecret.name "" }}
  - name: WORKSPACE_THUMBNAILS_SECRETACCESSKEY
    value: {{ .Values.appSecrets.awsAccessKeySecret.value | quote }}
  {{- else -}}
  {{ include "carto._utils.generateSecretDef" (dict "var" "WORKSPACE_THUMBNAILS_SECRETACCESSKEY" "context" .) | nindent 2 }}
  {{- end -}}
  {{- if eq .Values.appSecrets.awsAccessKeySecret.existingSecret.name "" }}
  - name: WORKSPACE_IMPORTS_SECRETACCESSKEY
    value: {{ .Values.appSecrets.awsAccessKeySecret.value | quote }}
  {{- else -}}
  {{ include "carto._utils.generateSecretDef" (dict "var" "WORKSPACE_IMPORTS_SECRETACCESSKEY" "context" .) | nindent 2 }}
  {{- end -}}
  {{- end -}}
  {{- if eq .Values.appConfigValues.storageProvider "azure-blob" }}
  {{- if eq .Values.appSecrets.azureStorageAccessKey.existingSecret.name "" }}
  - name: WORKSPACE_THUMBNAILS_STORAGE_ACCESSKEY
    value: {{ .Values.appSecrets.azureStorageAccessKey.value | quote }}
  {{- else -}}
  {{ include "carto._utils.generateSecretDef" (dict "var" "WORKSPACE_THUMBNAILS_STORAGE_ACCESSKEY" "context" .) | nindent 2 }}
  {{- end -}}
  {{- if eq .Values.appSecrets.azureStorageAccessKey.existingSecret.name "" }}
  - name: WORKSPACE_IMPORTS_STORAGE_ACCESSKEY
    value: {{ .Values.appSecrets.azureStorageAccessKey.value | quote }}
  {{- else -}}
  {{ include "carto._utils.generateSecretDef" (dict "var" "WORKSPACE_IMPORTS_STORAGE_ACCESSKEY" "context" .) | nindent 2 }}
  {{- end -}}
  {{- end -}}
{{- end -}}


{{ define "carto.tenantRequirementsChecker.externalPostgresql.sslCA" }}
  {{- $value := .Values.externalPostgresql.sslCA -}}
  {{- $maxLength := 10000 -}}
  {{- if gt (len $value) $maxLength -}}
    {{- $neededChunks := int (div (len $value) $maxLength | ceil) -}}
    {{- range $i, $chunk := until (add $neededChunks 1 | int) -}}
      {{- $envVarName := printf "POSTGRES_SSL_CA__FILE_CONTENT_%02d" (add $i 1) }}
      {{- $chunk := substr (mul $i $maxLength | int) (mul (add $i 1) $maxLength | int) $value }}
              - name: {{$envVarName}}
                value: {{ $chunk | b64enc }}
    {{- end -}}
  {{- else -}}
  - name: POSTGRES_SSL_CA__FILE_CONTENT
    {{ printf "value: %s" ($value | b64enc | quote) | indent 12 }}
  {{- end -}}
{{ end }}


{{/*
Redactor specs for the support-bundle collectors. Prefer scoped
structured redaction over credential-shape regexes so new secret formats are
covered without maintaining a second secret inventory. Replicated's built-ins
cover common password, token, and AWS credential env names plus connection
string patterns, but are not exhaustive.
The KOTS Admin Console merges only collectors and analyzers from in-cluster
specs and ignores this Redactor, so manifests/kots-redactor.yaml carries a
copy of these rules for KOTS installs; the render-contract test keeps the two
in sync.
Verify changes with chart/tests/test-redactors.sh.
*/}}
{{- define "carto.replicated.commonChecks.redactors" }}
# Provider API keys can surface in collected pod logs as a JSON field, both
# plain ("apiKey":"…") and escaped inside a logged JSON string
# (\"apiKey\":\"…\"), and the name may carry a provider prefix
# (openAiApiKey, x-api-key). Custom-provider keys have no fixed value shape a
# value-pattern rule could target, so match the field name; the prefix stays
# in a capture group so the redacted output keeps the field readable.
- name: api-key-json-fields
  removals:
    regex:
      - redactor: '(?i)((?:["'']|\\")[\w-]*api[_-]?key(?:["'']|\\")\s*:\s*(?:["'']|\\"))(?P<mask>[^"''\\]+)'
# HTTP auth credentials surface wherever a request header is printed: proxy
# and cache debug logs (`Authorization: Basic …`) and pod specs whose probes
# send an auth header (`"value":"Bearer …"`). Match the auth scheme, not the
# credential, so any token behind it is masked.
- name: http-auth-header-values
  removals:
    regex:
      - redactor: '(?i)((?:authorization["'']?\s*[:=]\s*["''\[]?|"value"\s*:\s*")(?:basic|bearer|token|digest|apikey)\s+)(?P<mask>[^"''\s\]\\]+)'
# License values can contain credentials with no stable format. Mask every
# entitlement value while preserving names and surrounding license metadata.
- name: replicated-license-entitlement-values
  fileSelector:
    files:
      - "**/replicated-license-info-stdout.txt"
      - "**/replicated-license-info-stderr.txt"
  removals:
    yamlPath:
      - "entitlements.*.value"
# The pre-install checker must inline values that would otherwise come from
# chart-generated Secrets, which do not exist yet. Mask its complete env
# surface without affecting pod snapshots elsewhere in the bundle.
- name: tenant-requirements-check-env-values
  fileSelector:
    files:
      # In-cluster captures store this file bundle-root-relative (depth 2),
      # which a bare `**/` prefix can never match; keep both forms.
      - "tenant-requirements-check/tenant-requirements-check.json"
      - "**/tenant-requirements-check/tenant-requirements-check.json"
  removals:
    yamlPath:
      - "spec.containers.*.env.*.value"
      - "spec.initContainers.*.env.*.value"
{{- end -}}
