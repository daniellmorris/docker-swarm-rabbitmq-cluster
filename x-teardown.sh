#!/bin/bash

# Exit on error
set -e

echo "Starting teardown process..."

# 1. Remove Docker Swarm stack
if docker stack ls | grep -q "rmq"; then
    echo "Removing Docker Swarm stack 'rmq'..."
    docker stack rm rmq
    
    # Wait for the services to be removed to avoid conflicts when removing secrets and networks
    echo "Waiting for stack services and containers to terminate..."
    while [ "$(docker ps --filter label=com.docker.stack.namespace=rmq -q | wc -l)" -gt 0 ]; do
        sleep 2
        echo -n "."
    done
    echo "Stack services and containers removed."
else
    echo "No Docker Swarm stack 'rmq' found."
fi

# 2. Remove Docker secrets
# List of secrets defined in x-bootstrap.sh and rabbitmq-cluster-stack.yml
SECRETS=("rabbitmq_rmqadmin_password" "ca_certificate.pem" "server_certificate.pem" "server_key.pem")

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
