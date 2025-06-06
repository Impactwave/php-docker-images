#!/bin/bash

# Default values
DOCKER_HUB_USERNAME=${DOCKER_HUB_USERNAME:-""}
IMAGE_NAME=${IMAGE_NAME:-"php-fpm-apache-with-extensions"}
PLATFORMS=${PLATFORMS:-"linux/amd64,linux/arm64"}
LOCAL_BUILD=false
USE_ALPINE=false

# Help function
show_help() {
    echo "Usage: $0 -v PHP_VERSION [-u DOCKER_HUB_USERNAME] [-i IMAGE_NAME] [-p PLATFORMS] [-l] [-a]"
    echo
    echo "Options:"
    echo "  -v PHP_VERSION          PHP version to build (e.g., 8.2)"
    echo "  -u DOCKER_HUB_USERNAME  Docker Hub username (required unless -l is used)"
    echo "  -i IMAGE_NAME           Image name (default: ${IMAGE_NAME})"
    echo "  -p PLATFORMS            Platforms to build for (default: ${PLATFORMS})"
    echo "  -l                      Local build only, no push to Docker Hub"
    echo "  -a                      Use Alpine-based image (smaller but may have compatibility issues)"
    echo "  -h                      Show this help message"
    echo "  -c                      Cleanup (if given, no other action is performed)"
    exit 1
}

# Parse command line arguments
while getopts "v:u:i:p:hlac" opt; do
    case $opt in
        v) PHP_VERSION="$OPTARG";;
        u) DOCKER_HUB_USERNAME="$OPTARG";;
        i) IMAGE_NAME="$OPTARG";;
        p) PLATFORMS="$OPTARG";;
        l) LOCAL_BUILD=true;;
        a) USE_ALPINE=true;;
        h) show_help;;
        c) docker buildx rm php-image-builder; echo "Cleanup done."; exit 0;;
        \?) echo "Invalid option -$OPTARG" >&2; exit 1;;
    esac
done

# Validate required parameters
if [ -z "$PHP_VERSION" ]; then
    echo "Error: PHP version is required"
    show_help
fi

# Validate Docker Hub username only if not doing local build
if [ "$LOCAL_BUILD" = false ] && [ -z "$DOCKER_HUB_USERNAME" ]; then
    echo "Error: Docker Hub username is required unless doing local build (-l)"
    show_help
fi

# Validate PHP version format
if ! [[ "$PHP_VERSION" =~ ^[0-9]+\.[0-9]+$ ]]; then
    echo "Error: Invalid PHP version format. Use format like '8.2'"
    exit 1
fi

# Set image name and Dockerfile based on variant
DOCKERFILE="template/Dockerfile"
TAG_SUFFIX=""
if [ "$USE_ALPINE" = true ]; then
    DOCKERFILE="template/Dockerfile.alpine"
    TAG_SUFFIX="-alpine"
fi

# Set full image name based on build type and variant
if [ "$LOCAL_BUILD" = true ]; then
    FULL_IMAGE_NAME="${IMAGE_NAME}:${PHP_VERSION}${TAG_SUFFIX}"
else
    FULL_IMAGE_NAME="${DOCKER_HUB_USERNAME}/${IMAGE_NAME}:${PHP_VERSION}${TAG_SUFFIX}"
    
    # Check if user is logged in to Docker Hub
    if ! jq -e '.auths | has("https://index.docker.io/v1/")' ~/.docker/config.json >/dev/null; then
        echo "Please log in to Docker Hub first using 'docker login'"
        exit 1
    fi
fi

# Enable Docker BuildKit
export DOCKER_BUILDKIT=1

# Build and push the image
if [ "$USE_ALPINE" = true ]; then
    echo "Building Alpine-based image for PHP ${PHP_VERSION}..."
else
    echo "Building image for PHP ${PHP_VERSION}..."
fi

# Check if builder exists, create only if it doesn't
if ! docker buildx inspect php-image-builder >/dev/null 2>&1; then
    docker buildx create --name php-image-builder --driver docker-container --bootstrap
fi
docker buildx use php-image-builder

# Build command varies based on local vs remote build
if [ "$LOCAL_BUILD" = true ]; then
    echo "Performing local build..."
    docker buildx build \
        --platform ${PLATFORMS} \
        --build-arg PHP_VERSION=${PHP_VERSION} \
        -t ${FULL_IMAGE_NAME} \
        --load \
        -f ${DOCKERFILE} \
        .
else
    echo "Building and pushing to Docker Hub..."
    docker buildx build \
        --platform ${PLATFORMS} \
        --build-arg PHP_VERSION=${PHP_VERSION} \
        -t ${FULL_IMAGE_NAME} \
        --push \
        -f ${DOCKERFILE} \
        .
fi

# Check if the build was successful
if [ $? -eq 0 ]; then
    if [ "$LOCAL_BUILD" = true ]; then
        echo "Successfully built ${FULL_IMAGE_NAME} locally"
    else
        echo "Successfully built and pushed ${FULL_IMAGE_NAME}"
    fi
else
    echo "Build failed"
fi

# No clean up is performed by default, to allow building multiple PHP versions faster.
# The user can cleanup by running the script with the -c flag.

echo "Done."
