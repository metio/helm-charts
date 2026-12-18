{{- /*
SPDX-FileCopyrightText: The helm-charts Authors
SPDX-License-Identifier: 0BSD
*/ -}}

{{- /* The labels every object carries. Expects a dict: root (the chart
       context $), component (server or bridge). */ -}}
{{- define "pasejo.labels" -}}
app.kubernetes.io/name: {{ .root.Chart.Name }}
app.kubernetes.io/component: {{ .component }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/version: {{ .root.Chart.AppVersion | quote }}
app.kubernetes.io/part-of: {{ .root.Chart.Name }}
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
helm.sh/chart: {{ .root.Chart.Name }}-{{ .root.Chart.Version | replace "+" "_" }}
{{- end -}}

{{- /* The labels a selector matches on. spec.selector.matchLabels is
       immutable, so it carries none of the labels that change with a release
       (version, managed-by, helm.sh/chart). Expects the same dict as
       pasejo.labels. */ -}}
{{- define "pasejo.selectorLabels" -}}
app.kubernetes.io/name: {{ .root.Chart.Name }}
app.kubernetes.io/component: {{ .component }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/part-of: {{ .root.Chart.Name }}
{{- end -}}

{{- /* The image reference of a component. Expects a dict: root, image (the
       component's image values). */ -}}
{{- define "pasejo.image" -}}
{{ .root.Values.image.registry }}/{{ .image.repository }}:{{ default .root.Chart.AppVersion .image.tag }}
{{- end -}}

{{- define "pasejo.server.name" -}}
{{ .Release.Name }}-server
{{- end -}}

{{- define "pasejo.server.serviceAccountName" -}}
{{ .Values.server.serviceAccount.name | default (include "pasejo.server.name" .) }}
{{- end -}}

{{- define "pasejo.server.secretName" -}}
{{ .Values.server.masterKey.existingSecret | default (include "pasejo.server.name" .) }}
{{- end -}}

{{- define "pasejo.bridge.name" -}}
{{ .Release.Name }}-bridge
{{- end -}}

{{- define "pasejo.bridge.serviceAccountName" -}}
{{ .Values.bridge.serviceAccount.name | default (include "pasejo.bridge.name" .) }}
{{- end -}}

{{- define "pasejo.bridge.deviceSecretName" -}}
{{ .Values.bridge.deviceSecret.name | default (printf "%s-bridge-device" .Release.Name) }}
{{- end -}}

{{- /* Whether the server runs more than one replica: only on PostgreSQL, since
       a SQLite file has exactly one writer. */ -}}
{{- define "pasejo.server.scales" -}}
{{- if eq .Values.server.database.type "postgres" }}true{{ end -}}
{{- end -}}

{{- /* The server's database_url. TOML basic strings and JSON strings share
       their escapes, so toJson quotes every string value of the config. */ -}}
{{- define "pasejo.server.databaseUrl" -}}
{{- $db := .Values.server.database -}}
{{- if $db.url -}}
{{ $db.url }}
{{- else if eq $db.type "postgres" -}}
postgres://{{ $db.postgres.host }}:{{ $db.postgres.port }}/{{ $db.postgres.name }}?sslmode={{ $db.postgres.sslMode }}
{{- else -}}
sqlite:///var/lib/pasejo-server/pasejo.db?mode=rwc
{{- end -}}
{{- end -}}

{{- /* The restricted container securityContext both components share: the
       images' own nonroot account. */ -}}
{{- define "pasejo.containerSecurityContext" -}}
runAsNonRoot: true
runAsUser: 65532
runAsGroup: 65532
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities:
  drop:
    - ALL
seccompProfile:
  type: RuntimeDefault
{{- end -}}

{{- /* The pod securityContext both components share. fsGroup lets the
       nonroot account read the Secret files at mode 0440 and write a freshly
       provisioned SQLite volume. */ -}}
{{- define "pasejo.podSecurityContext" -}}
runAsNonRoot: true
runAsUser: 65532
runAsGroup: 65532
fsGroup: 65532
fsGroupChangePolicy: OnRootMismatch
seccompProfile:
  type: RuntimeDefault
{{- end -}}

{{- /* Resource requests mirrored as limits. Expects the resources values. */ -}}
{{- define "pasejo.resources" -}}
requests:
  cpu: {{ .cpu }}
  memory: {{ .memory }}
  ephemeral-storage: {{ .ephemeralStorage }}
limits:
  cpu: {{ .cpu }}
  memory: {{ .memory }}
  ephemeral-storage: {{ .ephemeralStorage }}
{{- end -}}

{{- /* The server the bridge signs in to: bridge.server, or the server Service
       of this release when the release runs one. */ -}}
{{- define "pasejo.bridge.server" -}}
{{- if .Values.bridge.server -}}
{{ .Values.bridge.server }}
{{- else if .Values.server.enabled -}}
http://{{ include "pasejo.server.name" . }}.{{ .Release.Namespace }}.svc:{{ .Values.server.ports.http }}
{{- else -}}
{{ fail "bridge.server is required when bridge.enabled is true and server.enabled is false" }}
{{- end -}}
{{- end -}}
