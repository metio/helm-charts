#!/usr/bin/env bash
# SPDX-FileCopyrightText: The helm-charts Authors
# SPDX-License-Identifier: 0BSD
#
# Vendor a controller's CRDs into its chart at the given image version, so the
# chart's CRDs and the image it deploys move together. CRDs are a build artifact
# (gitignored): packaging and every CI job that renders or installs a chart runs
# this on the fly. Prefer the Chart.yaml-driven wrapper hack/vendor-chart-crds.sh
# over calling this directly; also runnable by hand:
#
#   hack/vendor-crds.sh ghcr.io/metio/jaas 2026.6.16
set -euo pipefail

image="${1:?usage: vendor-crds.sh <image> <version>}"
version="${2:?usage: vendor-crds.sh <image> <version>}"

# image -> (chart dir, source repo, CRD source directory within that repo).
case "$image" in
  ghcr.io/metio/jaas)
    chart="jaas"; repo="metio/jaas"; crd_dir="config/crd/bases" ;;
  ghcr.io/metio/stageset-controller)
    chart="stageset-controller"; repo="metio/stageset-controller"; crd_dir="config/crd" ;;
  *)
    echo "vendor-crds: unknown image '$image'" >&2; exit 1 ;;
esac

root="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=hack/vendor-fetch.sh
. "$root/hack/vendor-fetch.sh"
templates="$root/charts/$chart/templates"
ref="$version"   # metio release tags are the bare calendar version (no 'v')

# Authenticate the GitHub API call when a token is available (bump.yml and the
# verify gate both export GH_TOKEN). Unauthenticated requests share a 60/hour
# per-IP budget that a busy runner can exhaust, surfacing as a spurious 404/403.
auth=()
[ -n "${GH_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $GH_TOKEN")

header() {
  # Go-template SPDX + rationale header prepended to every vendored CRD. The
  # raw controller-gen body (which begins with '---') follows verbatim.
  cat <<'EOF'
{{- /*
SPDX-FileCopyrightText: The helm-charts Authors
SPDX-License-Identifier: 0BSD

CRDs live under templates/ (not crds/) so `helm upgrade` applies schema
changes automatically. The `helm.sh/resource-policy: keep` annotation keeps
`helm uninstall` from wiping the CRD (and every bound custom resource) — an
operator who genuinely wants them gone deletes the CRD by hand. Vendored at
package time from the source repo by hack/vendor-crds.sh and pinned to the
chart's appVersion, so they always match the deployed image. Gated on
.Values.crds.create
(default true) so the CRDs can be managed out-of-band — e.g. CI's chart-testing
installs the same chart once per ci values file, and a cluster-scoped
keep-policy CRD owned by the first release can't be re-adopted by the next.
*/ -}}
EOF
}

# Build the new set in a staging dir and swap it in only after EVERY fetch has
# succeeded. A per-file raw fetch can fail mid-loop (rate limit, transient 5xx);
# writing in place — or deleting the old set up front — would then leave the
# chart's CRDs half-written or half-deleted. Staging keeps the live tree intact
# until the whole vendor is known-good.
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

# List the CRD files in the source repo at this tag via the contents API.
fetch "https://api.github.com/repos/$repo/contents/$crd_dir?ref=$ref" "$stage/files.json" "${auth[@]}"
files="$(jq -r '.[] | select(.name | endswith(".yaml")) | .name' "$stage/files.json")"

[ -n "$files" ] || { echo "vendor-crds: no CRDs found in $repo/$crd_dir@$ref" >&2; exit 1; }

for file in $files; do
  # plural is the trailing segment of <group>_<plural>.yaml
  plural="${file##*_}"; plural="${plural%.yaml}"
  fetch "https://raw.githubusercontent.com/$repo/$ref/$crd_dir/$file" "$stage/source.yaml"
  # Inject the keep annotation directly after controller-gen's own annotation,
  # matching its two-space-under-annotations indentation.
  body="$(sed '/controller-gen.kubebuilder.io\/version:/a\    helm.sh/resource-policy: keep' "$stage/source.yaml")"
  # Fail loudly if the keep annotation wasn't injected — controller-gen changing
  # or dropping the anchor line would otherwise silently strip it, and a CRD
  # without resource-policy: keep is wiped (with every bound custom resource) on
  # `helm uninstall`. A bash substring match rather than `printf | grep -q`:
  # grep -q closes the pipe on the first match, and for a large CRD body printf
  # is still writing, so it takes SIGPIPE and pipefail turns the whole pipeline
  # non-zero even though the annotation is present.
  case "$body" in
    *"helm.sh/resource-policy: keep"*) : ;;
    *) echo "vendor-crds: failed to inject keep annotation into $file" >&2; exit 1 ;;
  esac
  {
    header
    printf '%s\n' '{{- if .Values.crds.create }}'
    printf '%s\n' "$body"
    printf '%s\n' '{{- end }}'
  } > "$stage/crd-$plural.yaml"
done

# Every fetch succeeded. Drop the old vendored set (so a CRD removed upstream
# disappears from the chart — without this an orphan crd-<old>.yaml lingers, the
# CRD-sync gate's git diff stays clean, and the chart ships a CRD the deployed
# binary no longer serves) and move the freshly staged set in. $templates is
# derived from the validated $chart and is never empty.
rm -f "$templates"/crd-*.yaml
for staged in "$stage"/crd-*.yaml; do
  base="$(basename "$staged")"
  mv "$staged" "$templates/$base"
  echo "vendored $repo/$crd_dir into charts/$chart/templates/$base"
done
