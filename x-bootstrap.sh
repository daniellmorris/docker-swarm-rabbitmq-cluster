#!/bin/bash
#
# x-bootstrap.sh
#
# Description:
#   Initializes the Docker Swarm environment for the RabbitMQ cluster.
#   Performs the following actions:
#   1. Checks for Docker and initializes Swarm if not active.
#   2. Generates necessary secrets (Erlang cookie, admin password).
#   3. Generates a self-signed CA and server certificates for TLS.
#   4. Creates Docker secrets from the generated files.
#   5. Builds the custom RabbitMQ Docker image.
#
# Usage:
#   ./x-bootstrap.sh
#
# Author: eric@issfl.com
# Date: 2026-03-13
# License: MIT
#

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

if [ ! -f secrets/rmq-erlang-cookie ]; then
    # Create a random 32-character alphanumeric cookie
    LC_ALL=C tr -dc 'a-zA-Z0-9' < /dev/urandom | head -c 32 > secrets/rmq-erlang-cookie
    echo "Created default rmq-erlang-cookie with random string"
fi

if [ ! -f secrets/rmq-rmqadmin-password ]; then
    # Create a random 12-character alphanumeric password
    LC_ALL=C tr -dc 'a-zA-Z0-9' < /dev/urandom | head -c 12 > secrets/rmq-rmqadmin-password
    echo "Created default rabbitmq_rmqadmin_password with random string"
fi

# 3.1. Create CA if it doesn't exist
if [ ! -f secrets/ca_certificate.pem ] || [ ! -f secrets/ca_key.pem ]; then
    echo "CA certificate or key missing. Generating a new CA..."
    openssl req -x509 -newkey rsa:2048 -nodes -keyout secrets/ca_key.pem \
      -out secrets/ca_certificate.pem -days 3650 \
      -subj "/CN=RabbitMQ-CA"
    echo "Created CA certificate and key."
else
    echo "CA certificate and key already exist."
fi

# 3.2. Create Server Certificate and Key if they don't exist
if [ ! -f secrets/server_certificate.pem ] || [ ! -f secrets/server_key.pem ]; then
    echo "Server certificate or key missing. Generating for localhost..."
    
    # Create a config file for SAN (Subject Alternative Name)
    cat > secrets/openssl-server.conf <<EOF
[req]
distinguished_name = req_distinguished_name
req_extensions = v3_req
prompt = no
[req_distinguished_name]
CN = localhost
[v3_req]
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = @alt_names
[alt_names]
DNS.1 = localhost
IP.1 = 127.0.0.1
EOF

    # Generate Server Key and CSR
    openssl req -new -newkey rsa:2048 -nodes -keyout secrets/server_key.pem \
      -out secrets/server_csr.pem -config secrets/openssl-server.conf

    # Sign Server Certificate with CA
    openssl x509 -req -in secrets/server_csr.pem -CA secrets/ca_certificate.pem \
      -CAkey secrets/ca_key.pem -CAcreateserial -out secrets/server_certificate.pem \
      -days 365 -extensions v3_req -extfile secrets/openssl-server.conf

    # Cleanup temporary CSR and config
    rm secrets/server_csr.pem secrets/openssl-server.conf
    echo "Created server certificate and key for localhost."
else
    echo "Server certificate and key already exist."
fi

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
create_secret "rabbitmq_erlang_cookie" "secrets/rmq-erlang-cookie"
create_secret "ca_certificate.pem" "secrets/ca_certificate.pem"
create_secret "server_certificate.pem" "secrets/server_certificate.pem"
create_secret "server_key.pem" "secrets/server_key.pem"

echo "Secrets creation completed."

# 4. Build the image (optional but recommended since we changed it to rabbitmq-cluster:latest)
echo "Building RabbitMQ custom image..."
docker build -t rabbitmq-cluster:latest ./rabbitmq/

echo "Bootstrap completed successfully!"
echo "You can now start the stack with: ./x-deploy.sh"
