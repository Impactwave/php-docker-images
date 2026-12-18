#!/usr/bin/env bash
#
# Builds an image locally, and optionally publishes it to Docker Hub.
# The CI workflow (.github/workflows/build.yml) does not use this script; it is meant for local testing and for
# manual publishing when the CI is unavailable.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DOCKER_HUB_USERNAME=${DOCKER_HUB_USERNAME:-""}
IMAGE_NAME=${IMAGE_NAME:-"php-fpm-apache-with-extensions"}
PLATFORMS=${PLATFORMS:-"linux/amd64,linux/arm64"}
BUILDER=php-image-builder
LOCAL_BUILD=false
USE_ALPINE=false
PHP_VERSION=""

show_help() {
  cat <<EOF
Usage: $(basename "$0") -v PHP_VERSION [-u DOCKER_HUB_USERNAME] [-i IMAGE_NAME] [-p PLATFORMS] [-l] [-a]
       $(basename "$0") -c

Options:
  -v PHP_VERSION          PHP version to build: a minor version (e.g. 8.4) or an exact release (e.g. 8.4.29).
                          An exact release is tagged both as 8.4.29 and as 8.4.
  -u DOCKER_HUB_USERNAME  Docker Hub namespace to publish to (required unless -l is used)
  -i IMAGE_NAME           Image name (default: ${IMAGE_NAME})
  -p PLATFORMS            Platforms to build for (default: ${PLATFORMS}; -l requires a single platform)
  -l                      Local build only: load the image into the local Docker engine, do not publish
  -a                      Use the experimental Alpine-based Dockerfile (tags get an -alpine suffix)
  -c                      Remove the buildx builder created by this script, and exit
  -h                      Show this help message
EOF
  exit 1
}

while getopts "v:u:i:p:hlac" opt; do
  case $opt in
    v) PHP_VERSION="$OPTARG" ;;
    u) DOCKER_HUB_USERNAME="$OPTARG" ;;
    i) IMAGE_NAME="$OPTARG" ;;
    p) PLATFORMS="$OPTARG" ;;
    l) LOCAL_BUILD=true ;;
    a) USE_ALPINE=true ;;
    c) docker buildx rm "$BUILDER"; echo "Cleanup done."; exit 0 ;;
    *) show_help ;;
  esac
done

[ -n "$PHP_VERSION" ] || { echo "Error: PHP version is required"; show_help; }
if ! [[ "$PHP_VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
  echo "Error: invalid PHP version '$PHP_VERSION'. Use a format like 8.4 or 8.4.29"
  exit 1
fi
if [ "$LOCAL_BUILD" = false ] && [ -z "$DOCKER_HUB_USERNAME" ]; then
  echo "Error: Docker Hub username is required unless doing a local build (-l)"
  show_help
fi
if [ "$LOCAL_BUILD" = true ] && [[ "$PLATFORMS" == *,* ]]; then
  # The local image store can only hold one platform per tag.
  PLATFORMS="linux/$(docker version --format '{{.Server.Arch}}')"
  echo "Local build: building for the local platform only ($PLATFORMS)"
fi

DOCKERFILE="$ROOT_DIR/Dockerfile"
SUFFIX=""
if [ "$USE_ALPINE" = true ]; then
  DOCKERFILE="$ROOT_DIR/Dockerfile.alpine"
  SUFFIX="-alpine"
fi

REPO="$IMAGE_NAME"
[ "$LOCAL_BUILD" = true ] || REPO="$DOCKER_HUB_USERNAME/$IMAGE_NAME"
NAMES=("$REPO:$PHP_VERSION$SUFFIX")
MINOR=$(cut -d. -f1-2 <<<"$PHP_VERSION")
[ "$MINOR" = "$PHP_VERSION" ] || NAMES+=("$REPO:$MINOR$SUFFIX")
TAGS=()
for name in "${NAMES[@]}"; do TAGS+=(-t "$name"); done

if ! docker buildx inspect "$BUILDER" >/dev/null 2>&1; then
  docker buildx create --name "$BUILDER" --driver docker-container --bootstrap
fi

if [ "$LOCAL_BUILD" = true ]; then
  OUTPUT=--load
else
  OUTPUT=--push
fi

echo "Building $REPO:$PHP_VERSION$SUFFIX for $PLATFORMS..."
docker buildx build --builder "$BUILDER" \
  --platform "$PLATFORMS" \
  --build-arg "PHP_VERSION=$PHP_VERSION" \
  "${TAGS[@]}" \
  "$OUTPUT" \
  -f "$DOCKERFILE" \
  "$ROOT_DIR"

echo "Done: ${NAMES[*]}"
# The builder is kept, so building further versions reuses its cache. Remove it with -c.
