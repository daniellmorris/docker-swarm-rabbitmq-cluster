#!/bin/sh
#
# rabbitmq/init.sh
#
# Description:
#   Custom entrypoint script for the RabbitMQ cluster container.
#   Performs the following actions:
#   1. Sets up the Erlang cookie from the Docker secret.
#   2. Waits for the RabbitMQ server to be ready.
#   3. Triggers Ansible provisioning on 'rmq-node1' for automated configuration.
#   4. Starts the RabbitMQ server.
#
# Usage:
#   This script is typically used as the container entrypoint in Docker.
#
# Author: eric@issfl.com
# Date: 2026-03-13
# License: MIT
#

run_ansible() {
  ansible-playbook ${PROVISIONING_CONTAINER_PATH}/ansible-config-at-up.yml  \
    -i ${PROVISIONING_CONTAINER_PATH}/inventory
  # Get status for the Ansible command
  ansible_result=$?
  # Fail the container if provisioning fails
  if [ $ansible_result -ne 0 ]; then
    echo "Ansible Provisioning Failed!!"
    kill -9 `cat $RABBITMQ_PID_FILE`
  else
    # All done, output a help string.
    echo "*** Log in the Management UI at https://localhost:15671 ***"
  fi
}

# Fire off some initial setup in a shell in the bkg so that
# RMQ server continues to start up
( \
  # The work we're doing requires RMQ to be ready, so we wait.
  # We use a long timeout to ensure RMQ has time to start and sync Mnesia
  rabbitmqctl wait --timeout 300 $RABBITMQ_PID_FILE ; \
  
  # Only run provisioning on node 1 to avoid race conditions in the cluster
  if [ "$HOSTNAME" = "rmq-node1" ]; then
    run_ansible ; \
  else
    echo "Skipping Ansible provisioning on $HOSTNAME (only runs on rmq-node1)"
    echo "*** Log in the Management UI at https://localhost:15671 ***"
  fi
) &

# $@ is used to pass arguments to the rabbitmq-server command.
# For example if you use it like this: docker run -d rabbitmq arg1 arg2,
# it will be as you run in the container rabbitmq-server arg1 arg2

# Ensure Erlang cookie is set from the secret
if [ -f /tmp/secrets/rabbitmq_erlang_cookie ]; then
    cp /tmp/secrets/rabbitmq_erlang_cookie /var/lib/rabbitmq/.erlang.cookie
    chmod 600 /var/lib/rabbitmq/.erlang.cookie
    chown rabbitmq:rabbitmq /var/lib/rabbitmq/.erlang.cookie
fi

rabbitmq-server "$@"
