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

## Cluster Restart after Halting

> [!WARNING]
> **Known Limitation (at least inside a single node Docker Swarm**: If you stop the cluster using `./x-halt.sh` (without `--volumes`), the cluster **will not
restart properly** on the next deployment. RabbitMQ stores cluster membership information in persistent volumes. When
> you restart, each node will attempt to rejoin using stale cluster state, which can lead to nodes that refuse to start.
> There might be a way to properly handle this, but it's not currently implemented as we've not found the correct
> procedure and configuration. This might not be a limitation at all in production environments with multiple hosts!
>
> **Solution**: Before redeploying a halted cluster, you must wipe the volumes using `./x-halt.sh --volumes` or
`./x-teardown.sh`. This ensures a clean cluster formation on the next startup.

## Implementation Details

The solution combines several tools and techniques:
- **Docker Swarm**: Handles service orchestration, secret management, and overlay networking.
- **Ansible**: Runs inside the `rmq-node1` container to perform "at-boot" configuration. It manages users (`rmqadmin`), permissions, and feature flags.
- **Custom `init.sh`**: A wrapper around the standard RabbitMQ entrypoint that handles the shared Erlang cookie placement and triggers the provisioning process.
- **TLS/SSL**: Self-signed certificates are generated during the bootstrap phase to demonstrate secure-by-default configuration.

## Networking & Troubleshooting Nuances

Deploying RabbitMQ 4.x on Erlang 27+ within Docker Swarm introduces several networking challenges that this repository addresses:

### 1. Erlang Distribution & Overlay IP Binding
By default, Erlang often tries to resolve its own hostname to `127.0.0.1` (due to standard `/etc/hosts` entries in containers). In a cluster, this prevents other nodes from reaching it.
- **Solution**: The `init.sh` script dynamically generates an `erl_inetrc` file. This configuration forces Erlang to bypass the standard OS resolver and maps the container's short hostname (e.g., `rmq-node1`) directly to its **actual overlay network IP**.
- **Impact**: This ensures that when RabbitMQ starts, the Erlang distribution protocol binds to a network interface that is reachable by other nodes in the Swarm overlay.

### 2. Docker Swarm `dnsrr` (DNS Round Robin)
We use `endpoint_mode: dnsrr` for all RabbitMQ services.
- **Why**: The default Swarm `vip` (Virtual IP) mode uses an internal load balancer that can interfere with Erlang's direct node-to-node communication. `dnsrr` ensures that when a node looks up another node's hostname, it gets the **actual IP** of the container.
- **Side Effect**: Because `dnsrr` bypasses the Swarm Routing Mesh, ports cannot be published using the default `ingress` mode. This is why all ports in `rabbitmq-cluster-stack.yml` use `mode: host`.

### 3. Healthcheck & Cluster Formation
RabbitMQ 4.x's startup is resource-intensive, especially during the peer discovery and clustering phase.
- **Optimization**: We use `rabbitmq-diagnostics -q ping` as a lightweight healthcheck.
- **Start Period**: A `start_period: 120s` is configured to give nodes ample time to form the cluster before Docker begins monitoring their health. This prevents "restart loops" where a node is killed by the healthcheck while it is still busy initializing its database or joining the cluster.

### 4. Permissions for Generated Configs
Since `init.sh` runs as root but RabbitMQ runs as the `rabbitmq` user, we carefully manage permissions for dynamically generated files like `erl_inetrc` and `.erlang.cookie`. These are stored in `/var/lib/rabbitmq` to ensure they are accessible throughout the container's lifecycle.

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
- To stop the stack (preserving volumes and secrets): `./x-halt.sh` (See [Cluster Restart after Halting](#cluster-restart-after-halting) for more details.)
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

To move this from a local development environment to a multi-node physical Docker Swarm cluster, you need to prepare your infrastructure and then initialize the Swarm. Below are two common scenarios:

### Option A: Cloud Instances (AWS EC2)

To set up a 3-node cluster on AWS, follow these steps:

1. **Launch 3 EC2 Instances**: Use a standard Linux AMI (e.g., Ubuntu 22.04 or Amazon Linux 2023) of at least `t3.medium` size (RabbitMQ 4.x benefits from more than 1 vCPU).
2. **Assign Private Hostnames**: Configure each instance with a unique, persistent private hostname (e.g., `rmq-node1`, `rmq-node2`, `rmq-node3`). In AWS, this is typically done via the "Hostname" setting in the EC2 console or by editing `/etc/hostname` and `/etc/hosts`.
    - **Crucial**: Each node must be able to resolve the others by these hostnames (e.g., `ping rmq-node2` from `rmq-node1` should work). Using a Route 53 Private Hosted Zone is the most robust way to manage this in a VPC.
3. **Security Group Configuration**: Create a Security Group and assign it to all three instances. It must allow:
    - **SSH (22)**: From your IP. (Or whatever other access method meets your security needs.)
    - **Docker Swarm (2377/TCP, 7946/TCP+UDP, 4789/UDP)**: For swarm management and overlay networking.
    - **RabbitMQ Inter-node (4369, 25672)**: From the same Security Group (ingress).
    - **RabbitMQ Client (5671, 15671)**: From your application layer or your IP for the UI.

### Option B: Physical Servers (Bare Metal)

For 3 physical servers on a local network, follow these steps:

1. **Operating System**: Install a stable Linux distribution (e.g., Debian 12, Ubuntu 22.04 LTS, or RHEL 9). Ensure all servers are on the same local subnet.
2. **Static IPs and Hostnames**:
    - Assign static IP addresses to each server (e.g., `192.168.1.10`, `192.168.1.11`, `192.168.1.12`).
    - Set the hostname on each server using `hostnamectl set-hostname rmq-node<n>`.
    - **Crucial**: Edit `/etc/hosts` on **all three** servers so they can resolve each other:
      ```text
      192.168.1.10 rmq-node1
      192.168.1.11 rmq-node2
      192.168.1.12 rmq-node3
      ```
3. **Firewall Configuration**: If using `ufw` (Ubuntu/Debian) or `firewalld` (RHEL/CentOS), you must open the required ports:
   - **Docker Swarm**: `2377/tcp`, `7946/tcp`, `7946/udp`, `4789/udp`.
   - **RabbitMQ**: `4369/tcp` (EPMD), `25672/tcp` (Inter-node), `5671/tcp` (AMQPS), `15671/tcp` (Management).
   - *Example (UFW):* `ufw allow 2377/tcp && ufw allow 7946/tcp && ufw allow 7946/udp && ufw allow 4789/udp`

### Common Setup Steps (AWS or Physical)

Once your infrastructure (Cloud or Physical) is prepared:

#### 1. Initializing the Swarm

Once the instances are running and can ping each other by hostname:

1. **Install Docker**: Install Docker on all 3 nodes.
2. **Initialize Swarm (Node 1)**:
   ```bash
   # On rmq-node1
   docker swarm init --advertise-addr <PRIVATE_IP_OF_NODE1>
   ```
3. **Join Swarm (Nodes 2 & 3)**:
   Copy the `join` command provided by node 1 and run it on nodes 2 and 3.
   ```bash
   # On rmq-node2 and rmq-node3
   docker swarm join --token <SWARM_TOKEN> <PRIVATE_IP_OF_NODE1>:2377
   ```
4. **Label Nodes**: Label each node so the stack knows where to place each specific service:
   ```bash
   # On rmq-node1
   docker node update --label-add rmq-node=1 rmq-node1
   docker node update --label-add rmq-node=2 rmq-node2
   docker node update --label-add rmq-node=3 rmq-node3
   ```

### 2. Deploying the Stack

1. **Transfer Files**: Copy the project files (including your generated `secrets/`) to `rmq-node1`.
2. **Build and Push Image**: Build the image on node 1 and push it to a private registry (like Docker Hub or AWS ECR) so all nodes can pull it. Update the image name in `rabbitmq-cluster-stack.yml`.
3. **Configure Storage**: Ensure the volume definitions in `rabbitmq-cluster-stack.yml` are compatible with your production storage strategy (e.g., using EBS volumes or persistent local paths).
4. **Deploy**:
   ```bash
   docker stack deploy -c rabbitmq-cluster-stack.yml rmq
   ```

### 3. Networking and Connectivity

#### Hostnames and Overlay Networking
RabbitMQ uses the node's hostname for its data directory (`/var/lib/rabbitmq/mnesia/rabbit@<hostname>`). In Swarm, the `hostname: rmq-node<n>` setting in the YAML ensures that the *container* uses a stable name, regardless of which host it lands on. However, the hosts themselves must also be able to communicate using those same names via the overlay network.

#### Load Balancing
To distribute traffic to ports 5671 (AMQPS) and 15671 (Management UI), use a load balancer:
- **AWS**: Use a Network Load Balancer (NLB).
- **Physical**: Use `haproxy`, `nginx`, or a hardware load balancer.
- **Tip**: For the Management UI (15671), enable **sticky sessions** if possible, as the web interface is stateful and uses cookies for session management.
