# SPDX-FileCopyrightText: The helm-charts Authors
# SPDX-License-Identifier: 0BSD

# Print, one per line, every chart with changes since its latest release tag:
# the charts a push to main releases. Each chart is measured against its own
# last release rather than against the triggering push, so a change whose
# release run was cancelled while pending or failed is picked up by the next
# run. A chart without a release tag is always printed; the release loop skips
# it while its appVersion is the 0.0.0 placeholder.
#   SHA  the commit to release (default HEAD)
sha="${SHA:-HEAD}"

for dir in charts/*/; do
  name="$(basename "$dir")"
  # The common library chart is a file:// dependency and is never published.
  [ "$name" = common ] && continue
  # Release tags are <chart>-<CalVer>; the digit keeps a chart whose name
  # extends this one (tik-backend for tik) out of the match.
  prev="$(git tag --list "${name}-[0-9]*" --sort=-creatordate | head -1)"
  if [ -z "$prev" ]; then
    echo "$name"
    continue
  fi
  # The rendered README is a build artifact and its template is docs only, so
  # neither makes a release on its own.
  if [ -n "$(git diff --name-only "$prev" "$sha" -- "charts/${name}/" \
    ":(exclude)charts/${name}/README.md" ":(exclude)charts/${name}/README.md.gotmpl")" ]; then
    echo "$name"
  fi
done
