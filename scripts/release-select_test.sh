# SPDX-FileCopyrightText: The helm-charts Authors
# SPDX-License-Identifier: 0BSD

# Tests of scripts/release-select.sh against throwaway git repositories. Each
# case builds a history of chart commits and release tags, runs the selector at
# HEAD and compares the chart set it prints.
selector="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/release-select.sh"
failures=0
# Lightweight tags take their commit's date as creatordate, which orders
# a chart's tags; one commit a minute keeps that order strict.
clock=1767225600
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

new_repo() {
  repo="$work/$1"
  git init -q -b main "$repo"
  git -C "$repo" config user.name test
  git -C "$repo" config user.email test@example.invalid
  git -C "$repo" config commit.gpgsign false
  git -C "$repo" config tag.gpgsign false
}

# touch_chart <chart> <file>: commit a change to one file of a chart.
touch_chart() {
  mkdir -p "$repo/charts/$1"
  echo "$RANDOM$RANDOM" >>"$repo/charts/$1/$2"
  clock=$((clock + 60))
  git -C "$repo" add -A
  GIT_COMMITTER_DATE="@$clock +0000" GIT_AUTHOR_DATE="@$clock +0000" \
    git -C "$repo" commit -q -m "change $1/$2"
}

tag() { git -C "$repo" tag "$1"; }

expect() {
  local name="$1" want="$2" got
  got="$(cd "$repo" && SHA=HEAD bash -euo pipefail "$selector" | sort | tr '\n' ' ' | sed 's/ $//')"
  if [ "$got" = "$want" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name: want [$want], got [$got]"
    failures=$((failures + 1))
  fi
}

# A release run that is cancelled while pending, or fails, leaves its chart
# untagged; the next push touching only another chart must still release it.
new_repo lost-change
touch_chart jaas Chart.yaml
touch_chart tik Chart.yaml
tag jaas-2026.1.1000000
tag tik-2026.1.1000000
touch_chart jaas values.yaml # merge A, run 1 releases jaas
tag jaas-2026.1.2000000
touch_chart tik values.yaml  # merge B, run 2 cancelled or failed
touch_chart joi Chart.yaml   # merge C, run 3 diffs B..C
expect "chart changed in a cancelled or failed run is released by the next run" "joi tik"

# Only charts with commits since their own latest tag are released.
new_repo unchanged
touch_chart jaas Chart.yaml
touch_chart tik Chart.yaml
tag jaas-2026.1.1000000
tag tik-2026.1.1000000
touch_chart tik values.yaml
expect "a chart without commits since its tag is not released" "tik"

# The latest tag bounds the range, not an older one.
new_repo latest-tag
touch_chart jaas Chart.yaml
tag jaas-2026.1.1000000
touch_chart jaas values.yaml
tag jaas-2026.1.2000000
expect "the latest tag of a chart bounds its range" ""

# A chart never released has no tag and is always a candidate; the release
# loop skips it while its appVersion is the 0.0.0 placeholder.
new_repo untagged
touch_chart jaas Chart.yaml
touch_chart joi Chart.yaml
tag jaas-2026.1.1000000
expect "a chart without a release tag is released" "joi"

# The common library chart is a file:// dependency and is never published.
new_repo common
touch_chart common Chart.yaml
touch_chart jaas Chart.yaml
tag jaas-2026.1.1000000
touch_chart common _helpers.tpl
expect "the common library chart is never released" ""

# The rendered README is a build artifact and its template docs only.
new_repo readme
touch_chart jaas Chart.yaml
tag jaas-2026.1.1000000
touch_chart jaas README.md
touch_chart jaas README.md.gotmpl
expect "a README-only change releases nothing" ""

# Tags of a chart whose name extends another's must not bound the shorter one.
new_repo prefix
touch_chart tik Chart.yaml
touch_chart tik-backend Chart.yaml
tag tik-2026.1.1000000
tag tik-backend-2026.1.1000000
touch_chart tik values.yaml
tag tik-backend-2026.1.2000000
expect "another chart's tag sharing the name prefix is ignored" "tik"

[ "$failures" -eq 0 ] || {
  echo "$failures case(s) failed"
  exit 1
}
