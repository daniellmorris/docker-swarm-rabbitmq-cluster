#!/bin/bash

# Exit on error
set -e

echo "Starting bootstrap process..."

# 1. Check for Docker
if ! command -v docker &> /dev/null; then
    echo "Error: docker is not installed."
    exit 1
fi

# 2. Check for Swarm and initialize if needed
SWARM_STATUS=$(docker info --format '{{.Swarm.LocalNodeState}}')

if [ "$SWARM_STATUS" != "active" ]; then
    echo "Swarm is not initialized. Initializing..."
    docker swarm init
else
    echo "Swarm is already active."
fi

# 3. Create secrets
echo "Creating secrets from files in secrets..."

# Ensure secrets directory exists and has some default files if they don't exist
# This is mainly for demonstration/safety so the script doesn't fail on missing files
mkdir -p secrets

if [ ! -f secrets/rmq-rmqadmin-password ]; then
    echo "admin" > secrets/rmq-rmqadmin-password
    echo "Created default rabbitmq_rmqadmin_password"
fi

# Create dummy certificates if they don't exist (RabbitMQ will need real ones for production)
for f in ca_certificate.pem server_certificate.pem server_key.pem; do
    if [ ! -f "secrets/$f" ]; then
        echo "dummy content for $f" > "secrets/$f"
        echo "Created default $f"
    fi
done

# Use docker stack deploy to create secrets without starting a service
# Actually, it's better to just create them if they don't exist
# But the user asked to see 'secrets' directory.

# Helper function to create secret if it doesn't exist
create_secret() {
    local name=$1
    local file=$2
    if docker secret ls | grep -q "$name"; then
        echo "Secret $name already exists, skipping."
    else
        echo "Creating secret $name from $file"
        docker secret create "$name" "$file"
    fi
}

create_secret "rabbitmq_rmqadmin_password" "secrets/rmq-rmqadmin-password"
create_secret "ca_certificate.pem" "secrets/ca_certificate.pem"
create_secret "server_certificate.pem" "secrets/server_certificate.pem"
create_secret "server_key.pem" "secrets/server_key.pem"

echo "Secrets creation completed."

# 4. Build the image (optional but recommended since we changed it to rabbitmq-cluster:latest)
echo "Building RabbitMQ custom image..."
docker build -t rabbitmq-cluster:latest ./rabbitmq/

echo "Bootstrap completed successfully!"
echo "You can now start the stack with: ./x-deploy.sh"
