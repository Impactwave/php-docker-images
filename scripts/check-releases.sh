#!/usr/bin/env bash
#
# Decides which images must be (re)built.
#
# For every PHP minor version that php.net lists as active, it compares the latest patch release with the
# images already published on Docker Hub:
#   - "build":   our image for that exact patch version does not exist yet, and the official php:<version>-fpm
#                image it is based on is already available;
#   - "pending": php.net has released the version, but the official Docker image is not published yet
#                (this is normal for a few hours after a release; the next scheduled run picks it up);
#   - "current": our image is up to date.
# An image published without some extensions, because they did not support its PHP version yet (see the Dockerfile),
# is also rebuilt as soon as at least one of them becomes available.
#
# Prints a JSON object {"build": [...], "pending": [...], "current": [...]} to stdout, where each entry is
# {"minor": "8.4", "version": "8.4.29"}. Progress messages go to stderr.
#
# Requires curl, jq, and Docker (to read image labels and to query install-php-extensions).
#
# It never looks at, or touches, images for minor versions that are no longer active.

set -euo pipefail

ACTIVE_URL="https://www.php.net/releases/active.php"
HUB_API="https://hub.docker.com/v2/namespaces"
BASE_VARIANT="fpm"
MISSING_LABEL="com.impactwave.php.missing-extensions"
IPE_URL="https://github.com/mlocati/install-php-extensions/releases/latest/download/install-php-extensions"

usage() {
  cat >&2 <<EOF
Usage: $(basename "$0") [--force] [--only "8.3 8.4"] <dockerhub-namespace>/<repository>

  --force   Rebuild every selected version, even if its image is already published.
  --only    Restrict to the given space- or comma-separated list of minor versions.

Example: $(basename "$0") impactwave/php-fpm-apache-with-extensions
EOF
  exit 1
}

FORCE=false
ONLY=""
IMAGE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --force) FORCE=true ;;
    --only) shift; ONLY="${1:-}" ;;
    -h|--help) usage ;;
    -*) echo "Unknown option: $1" >&2; usage ;;
    *) IMAGE="$1" ;;
  esac
  shift
done
[[ "$IMAGE" =~ ^[a-z0-9._-]+/[a-z0-9._-]+$ ]] || usage
NAMESPACE="${IMAGE%%/*}"
REPOSITORY="${IMAGE#*/}"
ONLY="${ONLY//,/ }"

# Returns success if the tag exists on Docker Hub, failure if it does not, and aborts on any other answer
# (we must never mistake an API outage for a missing image, or the opposite).
tag_exists() {
  local namespace="$1" repository="$2" tag="$3" status
  status=$(curl -sS -o /dev/null -w '%{http_code}' --retry 3 --retry-all-errors \
    "$HUB_API/$namespace/repositories/$repository/tags/$tag")
  case "$status" in
    200) return 0 ;;
    404) return 1 ;;
    *) echo "Error: Docker Hub answered HTTP $status for $namespace/$repository:$tag" >&2; exit 2 ;;
  esac
}

# Prints the extensions recorded as missing in a published image (comma-separated; empty if none).
missing_extensions() {
  docker buildx imagetools inspect "$1" --format '{{json .Image}}' |
    jq -r --arg name "$MISSING_LABEL" '[.. | objects | select(has("config")) | .config.Labels[$name]?] | first // ""'
}

# Prints those of the given extensions (comma-separated) that install-php-extensions now supports on a PHP version.
now_supported() {
  local version="$1" extensions="$2"
  docker run --rm -e "IPE_URL=$IPE_URL" -e "EXTENSIONS=$extensions" "php:$version-$BASE_VARIANT" sh -c '
    curl -fsSL --retry 3 -o /tmp/ipe "$IPE_URL" && chmod +x /tmp/ipe || exit 2
    for extension in $(echo "$EXTENSIONS" | tr , " "); do
      if /tmp/ipe --show-options "$extension" >/dev/null 2>/tmp/error; then
        echo "$extension"
      elif ! grep -q "is not supported on PHP" /tmp/error; then
        cat /tmp/error >&2; exit 2
      fi
    done' | paste -sd, -
}

echo "Fetching active PHP releases from $ACTIVE_URL" >&2
active_json=$(curl -fsS --retry 3 --retry-all-errors "$ACTIVE_URL")
# The response is {"8": {"8.4": {"version": "8.4.29", ...}, ...}, ...}; keep only well-formed versions.
releases=$(jq -r '[.[] | to_entries[] | select(.value.version | test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))
                   | "\(.key) \(.value.version)"] | sort_by(split(" ")[0] | split(".") | map(tonumber)) | .[]' \
  <<<"$active_json")
if [ -z "$releases" ]; then
  echo "Error: no active PHP releases found; the format of $ACTIVE_URL may have changed." >&2
  exit 2
fi

build=() pending=() current=()
while read -r minor version; do
  [ "${version%.*}" = "$minor" ] || { echo "Error: version $version does not belong to $minor" >&2; exit 2; }
  if [ -n "$ONLY" ] && [[ " $ONLY " != *" $minor "* ]]; then
    continue
  fi
  entry=$(jq -cn --arg minor "$minor" --arg version "$version" '{minor: $minor, version: $version}')
  if [ "$FORCE" = false ] && tag_exists "$NAMESPACE" "$REPOSITORY" "$version"; then
    missing=$(missing_extensions "$IMAGE:$version")
    if [ -z "$missing" ]; then
      echo "  $minor: $IMAGE:$version is up to date" >&2
      current+=("$entry")
      continue
    fi
    available=$(now_supported "$version" "$missing")
    if [ -z "$available" ]; then
      echo "  $minor: $IMAGE:$version is up to date (still without $missing)" >&2
      current+=("$entry")
    else
      echo "  $minor: $version must be rebuilt to add $available" >&2
      build+=("$entry")
    fi
  elif tag_exists library php "$version-$BASE_VARIANT"; then
    echo "  $minor: $version must be built" >&2
    build+=("$entry")
  else
    echo "  $minor: $version is released, but php:$version-$BASE_VARIANT is not on Docker Hub yet" >&2
    pending+=("$entry")
  fi
done <<<"$releases"

to_array() { if [ $# -eq 0 ]; then echo '[]'; else printf '%s\n' "$@" | jq -cs .; fi; }
jq -cn --argjson build "$(to_array "${build[@]+"${build[@]}"}")" \
       --argjson pending "$(to_array "${pending[@]+"${pending[@]}"}")" \
       --argjson current "$(to_array "${current[@]+"${current[@]}"}")" \
       '{build: $build, pending: $pending, current: $current}'
