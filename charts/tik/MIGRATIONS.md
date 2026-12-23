<!--
SPDX-FileCopyrightText: The helm-charts Authors
SPDX-License-Identifier: 0BSD
 -->

# Migrations

Operator-facing notes for upgrades that need manual action, newest first. A
release that needs nothing is not listed.

## After tik-2026.12.23120059

**Split mode holds a ReadWriteOnce store's pods on one node.** With
`persistence.accessModes: [ReadWriteOnce]` the board replicas, the IMAP
ingester and the POP3 poller now carry a required podAffinity onto one node, and
the board drops its host spread. That node must have room for all of them. A
release whose storage class really serves several nodes and that spreads board
replicas across them declares `ReadWriteMany`.

**ReadWriteOncePod in split mode takes one board and no ingester.** The render
fails for `replicas.min` or `replicas.max` above 1 or `ingest.enabled: true`.

## After tik-2026.9.28024810

**`ingest.enabled` in `mode: backend` fails the render.** The ingest
Deployment, CronJob and ConfigMap render in `mode: split` only, so the setting
never ran an ingester in backend mode. Set `ingest.enabled: false` and ingest
mail with a bridge pipeline in `backend.config` (with its `mail.edn` in
`backend.files`), or switch to `mode: split`.

**`backend.config` is rendered through `tpl`.** The default board pipeline
serves on `{{ .Values.ports.http }}`. A custom config that hard-codes
`"--port" "7777"` keeps working while `ports.http` stays 7777; reference
`{{ .Values.ports.http }}` instead so the board follows the port the probes and
Service target. A literal `{{` in the config is now read as a template action.
