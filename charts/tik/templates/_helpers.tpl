{{- /*
SPDX-FileCopyrightText: The helm-charts Authors
SPDX-License-Identifier: 0BSD
*/ -}}

{{- /* The component label of the pod that serves the HTTP board — the `tik
       backend` supervisor in backend mode, the standalone `tik serve` board in
       split mode. The Service and NetworkPolicy select on this so they target
       whichever mode is active. */ -}}
{{- define "tik.httpComponent" -}}
{{- if eq .Values.mode "backend" }}backend{{ else }}board{{ end -}}
{{- end -}}

{{- /* The mail-ingest container, shared by the IMAP --watch Deployment and the
       POP3 CronJob. Expects a dict: root (the chart context $), args (the tik
       argument list). It signs events, so it mounts the store read-write, the
       rendered config ConfigMap at /etc/tik, the signing key at /etc/tik/keys
       (TIK_KEY), and — when set — the mailbox password Secret at
       /etc/tik/secrets so the config's {:file …} spec resolves it. */ -}}
{{- define "tik.ingestContainer" -}}
- name: ingest
  image: "{{ .root.Values.image.registry }}/{{ .root.Values.image.repository }}:{{ default .root.Chart.AppVersion .root.Values.image.tag }}"
  imagePullPolicy: {{ .root.Values.image.pullPolicy }}
  # The image entrypoint is tik-server, which serves the store and refuses
  # client verbs such as bridge; the tik CLI beside it in the image runs them.
  command:
    - /usr/local/bin/tik
  args:
    {{- toYaml .args | nindent 4 }}
  env:
    - name: TIK_ROOT
      value: /var/lib/tik
    - name: TIK_KEY
      value: /etc/tik/keys/{{ .root.Values.ingest.signingKeySecret.keyFile }}
  volumeMounts:
    - name: store
      mountPath: /var/lib/tik
    - name: config
      mountPath: /etc/tik/tik-ingest.edn
      subPath: tik-ingest.edn
      readOnly: true
    - name: signing-key
      mountPath: /etc/tik/keys
      readOnly: true
    {{- if .root.Values.ingest.passwordSecret.name }}
    - name: mailbox-password
      mountPath: /etc/tik/secrets
      readOnly: true
    {{- end }}
    - name: tmp
      mountPath: /tmp
  resources:
    requests:
      cpu: {{ .root.Values.ingest.resources.cpu }}
      memory: {{ .root.Values.ingest.resources.memory }}
      ephemeral-storage: {{ .root.Values.ingest.resources.ephemeralStorage }}
    limits:
      cpu: {{ .root.Values.ingest.resources.cpu }}
      memory: {{ .root.Values.ingest.resources.memory }}
      ephemeral-storage: {{ .root.Values.ingest.resources.ephemeralStorage }}
  securityContext:
    runAsNonRoot: true
    runAsGroup: 12345
    runAsUser: 12345
    allowPrivilegeEscalation: false
    readOnlyRootFilesystem: true
    capabilities:
      drop:
        - ALL
    seccompProfile:
      type: RuntimeDefault
{{- end -}}

{{- /* The volumes the ingest container mounts. Expects the chart context $. */ -}}
{{- define "tik.ingestVolumes" -}}
- name: store
  {{- if .Values.persistence.enabled }}
  persistentVolumeClaim:
    claimName: {{ .Release.Name }}-store
  {{- else }}
  emptyDir:
    sizeLimit: {{ .Values.persistence.size }}
  {{- end }}
- name: config
  configMap:
    name: {{ .Release.Name }}-ingest
- name: signing-key
  secret:
    secretName: {{ required "ingest.signingKeySecret.name is required when ingest.enabled is true" .Values.ingest.signingKeySecret.name }}
    defaultMode: 0400
    # optional so a missing secret does not block the pod at start (the
    # watcher retries and logs); the Secret must still exist for real signing.
    optional: true
{{- if .Values.ingest.passwordSecret.name }}
- name: mailbox-password
  secret:
    secretName: {{ .Values.ingest.passwordSecret.name }}
    defaultMode: 0400
    optional: true
{{- end }}
- name: tmp
  emptyDir:
    sizeLimit: 64Mi
{{- end -}}

{{- /*
tik.storeScope classifies how far the store's volume reaches: "node" for a
ReadWriteOnce PVC (one node may mount it, any number of pods there), "pod" for
ReadWriteOncePod (one pod in the cluster), and "" when nothing constrains
placement (ReadWriteMany, ReadOnlyMany only, or an emptyDir per pod).
*/ -}}
{{- define "tik.storeScope" -}}
{{- $modes := .Values.persistence.accessModes | default list -}}
{{- if not .Values.persistence.enabled -}}
{{- else if has "ReadWriteMany" $modes -}}
{{- else if has "ReadWriteOncePod" $modes -}}pod
{{- else if has "ReadWriteOnce" $modes -}}node
{{- end -}}
{{- end -}}

{{- /*
tik.storeAffinity requires a pod onto the node of any running store-mounting
pod of the release. The scheduler does not filter nodes on ReadWriteOnce
attachment, so without it a pod lands elsewhere and hangs on Multi-Attach.
The selector omits the component label so the board, the IMAP ingester and the
POP3 poller all match one another, and omits the version labels so the surge
pod of an upgrade joins the old pods. Every such pod carries these labels, so
the first one matches its own term and the scheduler admits it anywhere.
Finished Job pods are not considered by the scheduler and pin nothing.
*/ -}}
{{- define "tik.storeAffinity" -}}
podAffinity:
  requiredDuringSchedulingIgnoredDuringExecution:
    - labelSelector:
        matchLabels:
          app.kubernetes.io/name: {{ .Chart.Name }}
          app.kubernetes.io/instance: {{ .Release.Name }}
          app.kubernetes.io/part-of: {{ .Chart.Name }}
      topologyKey: kubernetes.io/hostname
{{- end -}}
