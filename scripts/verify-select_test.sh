# SPDX-FileCopyrightText: The helm-charts Authors
# SPDX-License-Identifier: 0BSD
# shellcheck shell=bash

# Tests of scripts/verify-select.sh against throwaway git repositories. Each
# case branches off main, commits a change and compares the chart set the
# selector prints. ct is replaced by a stub that prints the chart directories
# the branch touched, which is what `ct list-changed` reports.
selector="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/verify-select.sh"
failures=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir "$work/bin"
cat >"$work/bin/ct" <<'STUB'
#!/usr/bin/env bash
git diff --name-only "$(git merge-base main HEAD)" HEAD -- charts/ | cut -d/ -f1-2 | sort -u
STUB
chmod +x "$work/bin/ct"

new_repo() {
  local f chart
  repo="$work/$1"
  git init -q -b main "$repo"
  git -C "$repo" config user.name test
  git -C "$repo" config user.email test@example.invalid
  git -C "$repo" config commit.gpgsign false
  for chart in jaas joi stageset-controller; do
    mkdir -p "$repo/charts/$chart"
    echo "name: $chart" >"$repo/charts/$chart/Chart.yaml"
  done
  mkdir -p "$repo/hack" "$repo/scripts"
  for f in hack/vendor-rbac.sh hack/vendor-crds.sh hack/vendor-chart-crds.sh \
    hack/vendor-fetch.sh hack/gen-joi-values.sh scripts/chart-static.sh ct.yaml .breto.edn README.md; do
    echo initial >"$repo/$f"
  done
  git -C "$repo" add -A
  git -C "$repo" commit -q -m initial
  git -C "$repo" checkout -q -b pr
}

change() {
  local f
  for f in "$@"; do
    mkdir -p "$(dirname "$repo/$f")"
    echo "$RANDOM$RANDOM" >>"$repo/$f"
  done
  git -C "$repo" add -A
  git -C "$repo" commit -q -m "change $*"
}

expect() {
  local name="$1" want="$2" got
  got="$(cd "$repo" && PATH="$work/bin:$PATH" BASE=main bash -euo pipefail "$selector" |
    sort | tr '\n' ' ' | sed 's/ $//')"
  if [ "$got" = "$want" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name: want [$want], got [$got]"
    failures=$((failures + 1))
  fi
}

all="charts/jaas charts/joi charts/stageset-controller"

new_repo chart-only
change charts/joi/values.yaml
expect "a change to one chart selects that chart" "charts/joi"

new_repo docs-only
change README.md
expect "a change outside the charts and their generators selects nothing" ""

for f in hack/vendor-rbac.sh hack/vendor-crds.sh hack/vendor-chart-crds.sh \
  hack/vendor-fetch.sh scripts/chart-static.sh scripts/verify-select.sh ct.yaml .breto.edn; do
  new_repo "gen-$(basename "$f")"
  change "$f"
  expect "a change to $f selects every chart" "$all"
done

new_repo gen-and-chart
change hack/vendor-rbac.sh charts/joi/values.yaml
expect "a generator change with a chart change selects every chart once" "$all"

[ "$failures" -eq 0 ] || exit 1
