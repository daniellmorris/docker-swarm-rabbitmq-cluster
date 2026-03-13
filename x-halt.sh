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

echo "Stopping the RabbitMQ stack 'rmq'..."

# 1. Remove Docker Swarm stack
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

    # Optionally remove volumes as well to ensure a fresh cluster on next deploy
    # Note: volumes are shared between nodes in this specific setup if they use the same name?
    # No, each node has its own volume now.
    if [[ "$1" == "--volumes" ]]; then
        echo "Removing volumes for stack 'rmq'..."
        # Identify volumes by label (standard for Swarm)
        STACK_VOLUMES=$(docker volume ls -q --filter label=com.docker.stack.namespace=rmq)
        if [ -n "$STACK_VOLUMES" ]; then
            echo "Removing volumes identified by label: $STACK_VOLUMES"
            docker volume rm -f $STACK_VOLUMES || true
        fi

        # Fallback 1: Identify volumes by name prefix (rmq_)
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
    fi
else
    echo "No Docker Swarm stack 'rmq' found."
fi

echo "Stack 'rmq' has been halted. Secrets and images remain in place."
echo "You can re-deploy the stack with: ./x-deploy.sh"
echo "To also remove volumes, run: ./x-halt.sh --volumes"
