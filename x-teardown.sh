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
    echo "Removing volumes identified by label: $STACK_VOLUMES"
    docker volume rm -f $STACK_VOLUMES || true
fi

# Fallback 1: Identify volumes by name prefix (rmq_)
# This covers cases where labels might be missing or unusual naming conventions
RMQ_VOLUMES=$(docker volume ls -q | grep "^rmq_")
if [ -n "$RMQ_VOLUMES" ]; then
    echo "Removing remaining volumes with 'rmq_' prefix: $RMQ_VOLUMES"
    docker volume rm -f $RMQ_VOLUMES || true
fi

# Fallback 2: Identify volumes by directory-based prefix
DIR_VOLUMES=$(docker volume ls -q | grep "docker-swarm-rabbitmq-cluster_rmq")
if [ -n "$DIR_VOLUMES" ]; then
    echo "Removing volumes with directory-based prefix: $DIR_VOLUMES"
    docker volume rm -f $DIR_VOLUMES || true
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
