#!/usr/bin/env bash
#
# Lists the tags published on Docker Hub for a repository, with their last update date and architectures.
#
# Usage: list-images.sh [<namespace>/<repository>]

set -euo pipefail

IMAGE="${1:-impactwave/php-fpm-apache-with-extensions}"
if [ "$IMAGE" = "--help" ] || [ "$IMAGE" = "-h" ]; then
  echo "Usage: $(basename "$0") [<namespace>/<repository>]  (default: impactwave/php-fpm-apache-with-extensions)"
  exit 0
fi

url="https://hub.docker.com/v2/namespaces/${IMAGE%%/*}/repositories/${IMAGE#*/}/tags?page_size=100"
while [ -n "$url" ] && [ "$url" != "null" ]; do
  page=$(curl -fsS "$url")
  jq -r '.results[] | [.name, .last_updated[0:10], ([.images[].architecture | select(. != "unknown")] | join(","))]
         | @tsv' <<<"$page"
  url=$(jq -r '.next' <<<"$page")
done | sort -V | column -t -s $'\t'
