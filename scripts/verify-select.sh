# SPDX-FileCopyrightText: The helm-charts Authors
# SPDX-License-Identifier: 0BSD
# shellcheck shell=bash

# Print, one per line, the chart directories the PR gate verifies. ct reports
# the charts whose files changed, but the CRDs and ClusterRoles of the
# controller charts are generated at package time and the static gates run
# through scripts outside charts/, so a change to one of those generators or
# to the gate configuration selects every chart.
#   BASE  the branch the PR merges into (default origin/main)
base="${BASE:-origin/main}"

generators=(
  'hack/vendor-*.sh'
  scripts/chart-static.sh
  scripts/verify-select.sh
  ct.yaml
  .breto.edn
)

merge_base="$(git merge-base "$base" HEAD)"
if [ -n "$(git diff --name-only "$merge_base" HEAD -- "${generators[@]}")" ]; then
  for dir in charts/*/; do
    [ -f "${dir}Chart.yaml" ] && echo "${dir%/}"
  done
  exit 0
fi
ct list-changed --config ct.yaml
