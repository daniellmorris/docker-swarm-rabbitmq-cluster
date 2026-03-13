#!/bin/bash
#
# x-teardown.sh
#
# Description:
#   Removes the RabbitMQ stack, secrets, and images, performing a complete cleanup.
#   Performs the following actions:
#   1. Removes the Docker Swarm stack 'rmq'.
#   2. Cleans up associated Docker volumes.
#   3. Deletes Docker secrets.
#   4. Removes the custom RabbitMQ image.
#
# Usage:
#   ./x-teardown.sh
#
# Author: eric@issfl.com
# Date: 2026-03-13
# License: MIT
#

# Exit on error
set -e

# Retry mechanism for volume removal
# Parameters:
#   $1: List of volumes to remove
#   $2: Max retries (default: 3)
#   $3: Pause in seconds (default: 5)
retry_volume_rm() {
    local volumes=$1
    local max_retries=${2:-3}
    local pause=${3:-5}
    local count=0

    if [ -z "$volumes" ]; then
        return 0
    fi

    echo "Attempting to remove volumes: $volumes"
    while [ $count -lt $max_retries ]; do
        if docker volume rm $volumes 2>/dev/null; then
            echo "Successfully removed volumes."
            return 0
        fi
        count=$((count + 1))
        if [ $count -lt $max_retries ]; then
            echo "Volume removal failed. Retrying in $pause seconds... (Attempt $count of $max_retries)"
            sleep $pause
        fi
    done

    echo "Failed to remove some volumes after $max_retries attempts. Continuing anyway..."
    return 1
}

echo "Starting teardown process..."

# 1. Remove Docker Swarm stack
echo "Removing Docker Swarm stack 'rmq'..."
if docker stack ls | grep -q "rmq"; then
    docker stack rm rmq
    
    # Wait for the services to be removed to avoid conflicts when removing secrets and networks
    echo "Waiting for stack services and containers to terminate..."
    while [ "$(docker ps --filter label=com.docker.stack.namespace=rmq -q | wc -l)" -gt 0 ]; do
        sleep 2
        echo -n "."
    done
    echo "Stack services and containers removed."
fi

# 1.1 Remove volumes
# We do this OUTSIDE the 'if stack exists' check because sometimes the stack is already gone
# but the volumes remain, and we want teardown to be idempotent and thorough.
echo "Cleaning up volumes..."
# Identify volumes by label (standard for Swarm)
STACK_VOLUMES=$(docker volume ls -q --filter label=com.docker.stack.namespace=rmq)
if [ -n "$STACK_VOLUMES" ]; then
    echo "Removing volumes identified by label..."
    retry_volume_rm "$STACK_VOLUMES"
fi

# Fallback 1: Identify volumes by name prefix (rmq_)
# This covers cases where labels might be missing or unusual naming conventions
RMQ_VOLUMES=$(docker volume ls -q | grep "^rmq_")
if [ -n "$RMQ_VOLUMES" ]; then
    echo "Removing remaining volumes with 'rmq_' prefix..."
    retry_volume_rm "$RMQ_VOLUMES"
fi

# Fallback 2: Identify volumes by directory-based prefix
DIR_VOLUMES=$(docker volume ls -q | grep "docker-swarm-rabbitmq-cluster_rmq")
if [ -n "$DIR_VOLUMES" ]; then
    echo "Removing volumes with directory-based prefix..."
    retry_volume_rm "$DIR_VOLUMES"
fi

# 2. Remove Docker secrets
# List of secrets defined in x-bootstrap.sh and rabbitmq-cluster-stack.yml
SECRETS=("rabbitmq_rmqadmin_password" "rabbitmq_erlang_cookie" "ca_certificate.pem" "server_certificate.pem" "server_key.pem")

echo "Removing Docker secrets..."
for secret in "${SECRETS[@]}"; do
    if docker secret ls | grep -q "$secret"; then
        echo "Removing secret: $secret"
        docker secret rm "$secret"
    else
        echo "Secret $secret not found."
    fi
done

# 3. Cleanup local build image (optional, but keep it for cleanliness as it was built in bootstrap)
if docker image ls | grep -q "rabbitmq-cluster"; then
    echo "Removing custom RabbitMQ image: rabbitmq-cluster:latest"
    # Ensure any lingering containers using this image are stopped/removed before deleting the image
    docker ps -a -q --filter ancestor=rabbitmq-cluster:latest | xargs -r docker rm -f
    docker rmi rabbitmq-cluster:latest || echo "Warning: Could not remove image rabbitmq-cluster:latest (it might be in use)."
fi

echo "Teardown completed successfully!"
