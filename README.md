<!--
SPDX-FileCopyrightText: The helm-charts Authors
SPDX-License-Identifier: 0BSD
-->

# helm-charts

The central repository for every [metio](https://github.com/metio) Helm chart.
Source repositories build and publish container **images**; this repository
builds and publishes the **charts** that deploy them. The two are versioned and
released independently.

See [`docs/design.md`](docs/design.md) for the full design — layout, versioning,
CRD provenance, CI, and release flow.

## Charts

| Chart | Deploys | OCI artifact | ArtifactHub |
|---|---|---|---|
| [`jaas`](charts/jaas) | [JaaS](https://github.com/metio/jaas) — Jsonnet-as-a-Service | `oci://ghcr.io/metio/helm-charts/jaas` | [jaas](https://artifacthub.io/packages/helm/jaas/jaas) |
| [`stageset-controller`](charts/stageset-controller) | [stageset-controller](https://github.com/metio/stageset-controller) — ordered, gated Flux deployments | `oci://ghcr.io/metio/helm-charts/stageset-controller` | [stageset-controller](https://artifacthub.io/packages/helm/stageset-controller/stageset-controller) |
| [`joi`](charts/joi) | [jsonnet-oci-images](https://github.com/metio/jsonnet-oci-images) as Flux `OCIRepository` + JaaS `JsonnetLibrary` pairs | `oci://ghcr.io/metio/helm-charts/joi` | [joi](https://artifacthub.io/packages/helm/jsonnet-oci-images/joi) |
| [`tik`](charts/tik) | [tik](https://github.com/metio/tik) — process tracker as append-only, content-addressed event logs (stage derived, never stored) | `oci://ghcr.io/metio/helm-charts/tik` | [tik](https://artifacthub.io/packages/helm/tik/tik) |
| [`pasejo`](charts/pasejo) | [pasejo](https://github.com/metio/pasejo) — `pasejo-server`, the self-hosted sync server, and `pasejo-bridge`, which serves secrets to external-secrets-operator | `oci://ghcr.io/metio/helm-charts/pasejo` | — |

Install a chart straight from its OCI location:

```sh
helm upgrade --install jaas oci://ghcr.io/metio/helm-charts/jaas
```

Each release is cosign-signed; the GitHub Release for a chart version carries the
exact `cosign verify` command and a link to that chart's `MIGRATIONS.md`.

## Versioning

A chart's `version` is calendar-plus-time (`%Y.%-m.%-d+%H%M%S`, e.g.
`2026.6.16+142305`) stamped at release; its `appVersion` is the image it deploys,
committed and bumped by Renovate. A chart is re-released only when its templates
change or its `appVersion` advances.

## Development

The toolchain is a [breto](https://github.com/metio/breto) environment
([`.breto.edn`](.breto.edn)) built from the shared groups of
[metio/toolchains](https://github.com/metio/toolchains), so a local run and CI
resolve the same versions. Run any gate through it:

```sh
breto run chart-static jaas   # ct lint + unittest + helm-docs + kube-score + kubeconform
helm unittest charts/jaas     # template assertions + snapshots
helm-schema -c charts/jaas -k additionalProperties  # regenerate values.schema.json
helm template release-x charts/jaas                 # render a chart with defaults
```

The tools are on `PATH` once `breto env` (or the `breto hook` prompt hook) has
loaded the environment.

## License

[0BSD](LICENSES/0BSD.txt).
