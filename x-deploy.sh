#!/bin/bash

# Exit on error
set -e

echo "Deploying RabbitMQ stack using Docker Swarm..."

# 1. Check for Docker
if ! command -v docker &> /dev/null; then
    echo "Error: docker is not installed."
    exit 1
fi

# 2. Check for Swarm
SWARM_STATUS=$(docker info --format '{{.Swarm.LocalNodeState}}')

if [ "$SWARM_STATUS" != "active" ]; then
    echo "Error: Swarm is not initialized. Please run ./x-bootstrap.sh first."
    exit 1
fi

# 3. Check if secrets exist
SECRETS=("rabbitmq_rmqadmin_password" "ca_certificate.pem" "server_certificate.pem" "server_key.pem")
for secret in "${SECRETS[@]}"; do
    if ! docker secret ls | grep -q "$secret"; then
        echo "Error: Secret $secret not found. Please run ./x-bootstrap.sh first."
        exit 1
    fi
done

# 4. Check if custom image exists
if ! docker image ls | grep -q "rabbitmq-cluster"; then
    echo "Error: Custom image 'rabbitmq-cluster:latest' not found. Please run ./x-bootstrap.sh first."
    exit 1
fi

# 5. Deploy the stack
echo "Running: docker stack deploy -c rabbitmq-cluster-stack.yml rmq"
docker stack deploy -c rabbitmq-cluster-stack.yml rmq

echo "Deployment command issued successfully!"
echo "You can check the status with: docker service ls"
echo "Or check logs with: docker service logs -f rmq_message-broker"
