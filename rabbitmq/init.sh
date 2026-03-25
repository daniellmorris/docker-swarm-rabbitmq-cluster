#!/bin/sh
#
# rabbitmq/init.sh
#
# Description:
#   Custom entrypoint script for the RabbitMQ cluster container.
#   Performs the following actions:
#   1. Sets up the Erlang cookie from the Docker secret.
#   2. Triggers Ansible provisioning on 'rmq-node1' for automated configuration.
#   3. Starts the RabbitMQ server.
#
# Author: eric@issfl.com
# Date: 2026-03-13
# License: MIT
#

# --- 1. Environment Setup ---

# Get current hostname (short name)
HOSTNAME_SHORT=${SERVICE_NODE_NAME:-$(hostname -s)}
# Default node name to short name for simpler Swarm resolution
export RABBITMQ_NODENAME="rabbit@${HOSTNAME_SHORT}"

# --- 2. Cookie and Permissions ---

if [ -f /tmp/secrets/rabbitmq_erlang_cookie ]; then
    echo "Applying Erlang cookie from secrets..."
    cp /tmp/secrets/rabbitmq_erlang_cookie /var/lib/rabbitmq/.erlang.cookie
    chmod 600 /var/lib/rabbitmq/.erlang.cookie
    if [ "$(id -u)" = "0" ]; then
        chown rabbitmq:rabbitmq /var/lib/rabbitmq/.erlang.cookie
    fi
fi

# --- 3. Provisioning Logic ---

run_ansible() {
  echo "Starting Ansible provisioning on node 1..."
  ansible-playbook ${PROVISIONING_CONTAINER_PATH}/ansible-config-at-up.yml  \
    -i ${PROVISIONING_CONTAINER_PATH}/inventory
  
  if [ $? -ne 0 ]; then
    echo "Ansible Provisioning Failed!!"
    [ -f "$RABBITMQ_PID_FILE" ] && kill -15 $(cat "$RABBITMQ_PID_FILE")
  else
    echo "*** Log in the Management UI at https://localhost:15671 ***"
  fi
}

# Background subshell inherits the exported environment variables
(
  echo "Waiting for RabbitMQ node '$RABBITMQ_NODENAME' to be ready (PID file: $RABBITMQ_PID_FILE)..."
  # Increased timeout from 300 to 600 seconds to ensure node-1 provisioning doesn't
  # fail prematurely if nodes are performing Mnesia recovery/sync.
  rabbitmqctl wait --timeout 600 "$RABBITMQ_PID_FILE"
  
  case "$HOSTNAME_SHORT" in
    rmq-node1)
        run_ansible
        ;;
    *)
        echo "Skipping Ansible provisioning on $HOSTNAME_SHORT (only runs on rmq-node1)"
        echo "*** Log in the Management UI at https://localhost:15671 ***"
        ;;
  esac
) &

# --- 4. Start Server ---

echo "Current node IP: $IP_ADDR"
echo "Starting RabbitMQ Server as node $RABBITMQ_NODENAME..."
exec rabbitmq-server "$@"
