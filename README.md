# Docker Swarm RabbitMQ Cluster

This repository provides a complete, production-inspired RabbitMQ 4.x cluster deployment for Docker Swarm. It automates the complex aspects of cluster formation, secure TLS communication, and post-initialization configuration using Ansible. By leveraging Docker secrets and persistent volumes, it ensures a robust and deterministic environment suitable for both local development and as a baseline for enterprise-grade message queuing infrastructure.

### SUMMARY

| Feature | Description |
| :--- | :--- |
| **Nodes** | 3-node cluster with stable hostnames (`rmq-node1`, `rmq-node2`, `rmq-node3`) |
| **Orchestration** | **Docker Swarm** with overlay networking and secrets management |
| **Discovery** | `classic_config` strategy for automatic peer discovery |
| **Provisioning** | **Ansible**-driven setup for users, permissions, and feature flags |
| **Security** | Pre-configured **TLS/SSL** for AMQPS (5671) and Management (15671) |
| **Storage** | Individual persistent volumes for each node to ensure data durability |
| **Observability** | Enabled Management UI metrics for historical graphs and rate statistics |

This project provides a 3-node RabbitMQ cluster running in Docker Swarm for local testing and experimentation.

## Purpose

The primary goal of this repository is to demonstrate how to deploy a fully functional RabbitMQ cluster using Docker Swarm with automated provisioning. It serves as a proof-of-concept and a reference implementation for:
- **Automatic Peer Discovery**: Using the `classic_config` strategy to form a cluster without manual intervention.
- **Automated Provisioning**: Leveraging Ansible and custom entrypoint scripts to configure users, feature flags, and settings immediately after the cluster forms.
- **Secure Communication**: Pre-configuring TLS for both AMQP (5671) and Management (15671) interfaces.
- **Deterministic Deployment**: Ensuring stable hostnames, individual persistent volumes, and fixed port mappings for each node in the cluster.

## Cluster Formation

The cluster uses the **Classic Config** peer discovery strategy. All 3 nodes are defined as seed nodes in `rabbitmq.conf`:

```ini
cluster_formation.peer_discovery_backend = classic_config
cluster_formation.classic_config.nodes.1 = rabbit@rmq-node1
cluster_formation.classic_config.nodes.2 = rabbit@rmq-node2
cluster_formation.classic_config.nodes.3 = rabbit@rmq-node3
```

When a node starts, it attempts to contact the other listed nodes. Since they all share the same Erlang cookie (provided via a Docker secret and applied in `init.sh`), they automatically form a cluster.

Each node is defined as a separate service in `rabbitmq-cluster-stack.yml` to ensure:
- **Stable Hostnames**: Using `hostname: rmq-node<n>`.
- **Individual Volumes**: Each node has its own persistent volume `rmq-node<n>-volume`.
- **Startup Order**: Nodes start concurrently and use internal wait mechanisms to ensure cluster stability before provisioning.
- **Deterministic Ports**:
    - Node 1: 5671 (AMQPS), 15671 (Management)
    - Node 2: 5672 (AMQPS), 15672 (Management)
    - Node 3: 5673 (AMQPS), 15673 (Management)

## Cluster Provisioning and Initialization

This stack includes an automated Ansible provisioning process to set up the cluster state. This process is carefully designed for cluster safety:

1. **Wait for RMQ**: Every container's `init.sh` waits until the local RabbitMQ server is ready.
2. **Node-1 Only**: Provisioning (Ansible) only executes on `rmq-node1`. This prevents "race conditions" where multiple nodes try to create the same user or enable the same feature flag simultaneously, which would cause startup failures.
3. **Wait for Cluster**: Before making changes, the Ansible script on `rmq-node1` polls `rabbitmqctl cluster_status` and waits until **all 3 nodes** are reported as "online" and clustered. This robust check ensures that node 1 doesn't attempt to apply global settings until the cluster is stable.
4. **Configuration Sync**: Once `rmq-node1` applies settings (like creating the `rmqadmin` user or enabling feature flags), RabbitMQ automatically synchronizes these changes to the other 2 nodes via its built-in schema replication.

If any node joins later or restarts, it will automatically pull the current configuration from the existing cluster members.

## Implementation Details

The solution combines several tools and techniques:
- **Docker Swarm**: Handles service orchestration, secret management, and overlay networking.
- **Ansible**: Runs inside the `rmq-node1` container to perform "at-boot" configuration. It manages users (`rmqadmin`), permissions, and feature flags.
- **Custom `init.sh`**: A wrapper around the standard RabbitMQ entrypoint that handles the shared Erlang cookie placement and triggers the provisioning process.
- **TLS/SSL**: Self-signed certificates are generated during the bootstrap phase to demonstrate secure-by-default configuration.

## Management UI Metrics

In RabbitMQ 4.x, the internal collection of metrics for the Management UI graphs is deprecated. In this stack, we have **explicitly enabled** this deprecated feature to preserve the historical graphs and rate statistics for easier development and testing.

For more details on this change and the modern recommended approach, see [README-MANAGEMENT_METRICS_DEPRECATION.md](README-MANAGEMENT_METRICS_DEPRECATION.md).

## General Requirements for RabbitMQ Clustering

Regardless of the environment (Docker, Bare Metal, VMs), a RabbitMQ cluster requires:
1. **Shared Erlang Cookie**: All nodes must have the exact same secret string in their `.erlang.cookie` file.
2. **DNS/Hostname Resolution**: Every node must be able to resolve the hostnames of all other members (e.g., `rmq-node1` must resolve to an IP reachable by `rmq-node2`).
3. **Port Connectivity**: Nodes must be able to communicate on specific ports:
    - `4369`: EPMD (Discovery)
    - `25672`: Inter-node communication
    - `5671/5672`: AMQP/AMQPS
    - `15671/15672`: Management UI

## Usage

The cluster setup is automated via a bootstrap script that handles secret generation and image building. Secrets are generated only if they are not already provided in the `./secrets` directory.

### 1. Bootstrap
Generate secrets (including the Erlang cookie) and build the custom image:

> [!NOTE]
> The `x-bootstrap.sh` script will automatically generate random secrets and self-signed certificates in the `./secrets` directory if they do not already exist. If you have your own certificates or specific passwords you wish to use, place them in the `./secrets` folder before running the bootstrap script. For more details on the naming and purpose of each secret, see the [Secret Management and Directory Structure](#secret-management-and-directory-structure) section below.

```bash
./x-bootstrap.sh
```

### 2. Deploy
Start the cluster:
```bash
./x-deploy.sh
```

### 3. Verify Cluster Status
Check the cluster status from any node (e.g., node 1):
```bash
docker exec $(docker ps -q -f name=rmq_rmq-node1) rabbitmqctl cluster_status
```
You should see all 3 nodes listed under `Running Nodes`.

### 4. Management UI
Open the Management UI for any node in your browser:
- Node 1: [https://localhost:15671](https://localhost:15671)
- Node 2: [https://localhost:15672](https://localhost:15672)
- ... and so on.

*Note: The UI uses self-signed certificates generated during bootstrap.*

### 5. Stop and Teardown
- To stop the stack (preserving volumes and secrets): `./x-halt.sh`
- To stop and **wipe all volumes**: `./x-halt.sh --volumes`
- To completely remove the stack, secrets, and image: `./x-teardown.sh`

> [!IMPORTANT]
> If you are scaling the cluster down (e.g., from 5 nodes to 3), you **must** run `./x-teardown.sh` or `./x-halt.sh --volumes` before redeploying.
> RabbitMQ stores cluster membership in persistent volumes. If you don't wipe the volumes, the remaining nodes will wait forever for the removed nodes to come back online.

## Secret Management and Directory Structure

The cluster relies on a set of secrets stored in the `./secrets` directory. These are used for inter-node authentication, user management, and TLS encryption.

### Secret Files Overview

| File Name | Purpose | Content Type |
| :--- | :--- | :--- |
| `rmq-erlang-cookie` | Shared secret for inter-node clustering. | Plaintext (32 alphanumeric chars) |
| `rmq-rmqadmin-password`| Password for the `rmqadmin` administrator user. | Plaintext (12 alphanumeric chars) |
| `ca_certificate.pem` | The Root CA used to sign the server certificates. | X.509 PEM Certificate |
| `ca_key.pem` | The private key for the Root CA (used for signing). | RSA Private Key |
| `server_certificate.pem`| The certificate used by nodes for AMQPS/Management. | X.509 PEM Certificate |
| `server_key.pem` | The private key for the server certificate. | RSA Private Key |

### Detailed Description

- **`rmq-erlang-cookie`**: This is the most critical secret for cluster formation. Every node in a RabbitMQ cluster must have the exact same cookie to communicate. The `x-bootstrap.sh` script generates a random 32-character string if this file is missing.
- **`rmq-rmqadmin-password`**: This password is used by the Ansible provisioning script to set the password for the `rmqadmin` user. It is read from this file and applied cluster-wide.
- **TLS Certificates (`ca_*.pem`, `server_*.pem`)**: This stack is pre-configured to use TLS for all external connections (Port 5671 and 15671).
    - `ca_certificate.pem` is the public certificate of your certificate authority.
    - `server_certificate.pem` and `server_key.pem` are the identity files for the RabbitMQ nodes. In this local setup, they are configured for `localhost` and `127.0.0.1`.

> [!TIP]
> While `x-bootstrap.sh` generates these files automatically for testing, in a production environment, you should replace these with certificates issued by your organization's internal CA.

## Deploying to a Production Docker Swarm

To move this from a local development environment to a multi-node physical Docker Swarm cluster, the following changes are typically required:

### 1. Networking
While this stack uses an `overlay` network, in a multi-node setup, you must ensure your firewall allows traffic between nodes on the ports mentioned above (especially 4369 and 25672).

### 2. Service Constraints
Use placement constraints in the `deploy` section of the YAML to ensure RabbitMQ nodes are distributed across different physical hosts:
```yaml
deploy:
  placement:
    constraints:
      - node.hostname == host-01
```

### 3. Persistent Storage
Local volumes (as used here) are tied to a specific physical node. In a production Swarm, you should use:
- **Cloud-native volumes**: (e.g., AWS EBS, Azure Disk) via a CSI driver.
- **Network Storage**: (e.g., NFS, Ceph) if high availability of the storage layer itself is required.
- **Node Labels**: Pin services to specific nodes using labels (`node.labels.rmq-node == 1`) so they always find their local data upon restart.

### 4. Image Registry
Instead of building locally (`rabbitmq-cluster:latest`), you should build and push the image to a private Docker registry (e.g., Docker Hub, AWS ECR) so all Swarm nodes can pull it.
