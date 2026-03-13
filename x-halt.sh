#!/bin/bash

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
else
    echo "No Docker Swarm stack 'rmq' found."
fi

echo "Stack 'rmq' has been halted. Secrets and images remain in place."
echo "You can re-deploy the stack with: ./x-deploy.sh"
