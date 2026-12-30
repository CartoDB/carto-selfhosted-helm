#!/usr/bin/env bash
# Usage: check-k8s-minor.sh [version]
# Fails when the working tree's Embedded Cluster build is more than one
# Kubernetes minor ahead of the latest full release. With the version being
# published, compares with the full release before it and prints required=true|false.
set -euo pipefail

version="${1:-}"
manifest=manifests/embbeded-cluster.yaml

k8s_minor() {
  yq '.spec.version' - | grep -oE '\+k8s-1\.[0-9]+$' | cut -d. -f2
}

releases=$(gh api --paginate "repos/${GITHUB_REPOSITORY}/releases" \
  --jq '.[] | select((.draft or .prerelease) | not) | .tag_name' |
  grep -E '^[0-9]+\.[0-9]+\.[0-9]+$')

if [ -n "$version" ]; then
  sorted=$(printf '%s\n' "$releases" "$version" | sort -Vu)
  previous=$(awk -v v="$version" '$0 == v { exit } { print }' <<<"$sorted" | tail -n 1)
else
  sorted=$(sort -V <<<"$releases")
  previous=$(tail -n 1 <<<"$sorted")
fi

if [ -z "$previous" ]; then
  echo "::error::No full release found to compare with." >&2
  exit 1
fi

previous_minor=$(gh api -H "Accept: application/vnd.github.raw" \
  "repos/${GITHUB_REPOSITORY}/contents/${manifest}?ref=${previous}" | k8s_minor)
minor=$(k8s_minor <"$manifest")

echo "Kubernetes 1.${previous_minor} in ${previous}, 1.${minor} here." >&2

if ((minor > previous_minor + 1)); then
  echo "::error file=${manifest}::Kubernetes goes from 1.${previous_minor} (${previous}) to 1.${minor}. Embedded Cluster can't skip a minor: publish a full release with 1.$((previous_minor + 1)) first." >&2
  if [ -n "$version" ]; then
    echo "::error::${version} was not published. Mark its GitHub release as a pre-release, or later checks will use it as the baseline." >&2
  fi
  exit 1
fi

if [ -n "$version" ]; then
  # A required release blocks every later one, so a backfilled lower version is never required.
  if ((minor > previous_minor)) && [ "$(tail -n 1 <<<"$sorted")" = "$version" ]; then
    echo "required=true"
  else
    echo "required=false"
  fi
fi
