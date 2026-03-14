#!/bin/bash
#
# x-halt.sh
#
# Description:
#   Stops and removes the RabbitMQ cluster stack from Docker Swarm.
#   Performs the following actions:
#   1. Removes the Swarm stack 'rmq'.
#   2. Optionally removes data volumes if '--volumes' flag is provided.
#   Note: This script keeps images and secrets intact.
#
# Usage:
#   ./x-halt.sh [--volumes]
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

echo "Stopping the RabbitMQ stack 'rmq'..."

# 1. Gracefully shutdown RabbitMQ application on each node (sequentially: 3, 2, 1)
# This ensures that node 1 is the last to stop, making it the primary source of truth for Mnesia on restart.
if docker stack ls | grep -q "rmq"; then
    echo "Initiating graceful shutdown of RabbitMQ applications..."
    for node in 3 2 1; do
        # Introduce delays between node stops to allow the cluster to stabilize
        # We wait longer before stopping node 1 (the source of truth)
        if [ "$node" -eq 2 ]; then
            echo "Waiting 15 seconds before stopping node 2..."
            sleep 15
        elif [ "$node" -eq 1 ]; then
            echo "Waiting 15 seconds before stopping node 1 (primary source of truth)..."
            sleep 15
        fi

        # We find the container for the service in our stack.
        # The filter is by label 'com.docker.swarm.service.name'
        SERVICE_NAME="rmq_rmq-node$node"
        CONTAINER_ID=$(docker ps -q -f "label=com.docker.swarm.service.name=$SERVICE_NAME")
        
        if [ -n "$CONTAINER_ID" ]; then
            echo "Stopping RabbitMQ node $node (container $CONTAINER_ID)..."
            # We use 'stop' which shuts down the entire Erlang VM and the RabbitMQ application.
            # This ensures that other nodes see this node as completely offline, preventing Mnesia confusion on restart.
            docker exec "$CONTAINER_ID" rabbitmqctl stop || true
            echo "Node $node stopped."
        fi
    done
fi

# 2. Remove Docker Swarm stack
if docker stack ls | grep -q "rmq"; then
    echo "Removing Docker Swarm stack 'rmq'..."
    docker stack rm rmq
    
    # Wait for the services to be removed to avoid conflicts if re-deploying quickly
    echo "Waiting for stack services and containers to terminate..."
    while [ "$(docker ps --filter label=com.docker.stack.namespace=rmq -q | wc -l)" -gt 0 ]; do
        sleep 2
        echo -n "."
    done
    echo "Stack services and containers removed."
fi

# 3. Optionally remove volumes as well to ensure a fresh cluster on next deploy
if [[ "$1" == "--volumes" ]]; then
    echo "Cleaning up volumes..."
    # Identify volumes by label (standard for Swarm)
    STACK_VOLUMES=$(docker volume ls -q --filter label=com.docker.stack.namespace=rmq)
    if [ -n "$STACK_VOLUMES" ]; then
        echo "Removing volumes identified by label..."
        retry_volume_rm "$STACK_VOLUMES"
    fi

    # Fallback 1: Identify volumes by name prefix (rmq_)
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
fi

echo "Stack 'rmq' has been halted. Secrets and images remain in place."
echo "You can re-deploy the stack with: ./x-deploy.sh"
echo "To also remove volumes, run: ./x-halt.sh --volumes"
