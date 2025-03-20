#!/bin/bash

# Check if the required environment variables are passed as arguments
if [ ! -z "$1" ]; then
    DOCKER_HUB_USERNAME="$1"
fi

# Check if DOCKER_HUB_USERNAME is set
if [ -z "$DOCKER_HUB_USERNAME" ] || [ "$1" == "--help" ]; then
    echo "Syntax: $(basename $0) [--help] [<DOCKER_HUB_USERNAME>]
Optional environment variables: DOCKER_HUB_USERNAME"
    exit 0
fi

# Fetch the list of repositories from Docker Hub
REPOS=$(curl -s "https://hub.docker.com/v2/repositories/$DOCKER_HUB_USERNAME/")

# Check if the request was successful
if [ $? -ne 0 ]; then
    echo "Error fetching repositories from Docker Hub."
    exit 1
fi

# Parse and display the repository names with their tags
for REPO in $(echo "$REPOS" | jq -r '.results[].name'); do
    echo "
Repo: $REPO"
    TAGS=$(curl -s "https://hub.docker.com/v2/repositories/$DOCKER_HUB_USERNAME/$REPO/tags/")
    echo -e "Tags: $(echo "$TAGS" | jq -r '.results[].name' | tr '\n' ' ')"
    echo
done
