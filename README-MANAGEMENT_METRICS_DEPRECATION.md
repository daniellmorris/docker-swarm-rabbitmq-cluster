# RabbitMQ 4.x Change: Management UI Metrics Collection

Beginning with RabbitMQ **4.x**, the internal feature responsible for collecting statistics used by the Management UI — **`management_metrics_collection`** — has been **deprecated**.

This change affects the **graphs and rate statistics displayed in the Management UI**, but **does not remove the UI itself**.

### What Changed

Historically, the `rabbitmq_management` plugin internally collected runtime statistics such as:

* message publish and delivery rates
* queue throughput graphs
* connection and channel activity rates
* node and queue message statistics

This collector periodically sampled broker state and stored the metrics in memory so the UI could render charts.

In RabbitMQ 4.x this mechanism is being phased out.

---

### Why It Was Deprecated

The internal collector had several drawbacks in larger environments:

* **High CPU overhead** in clusters with many queues or connections
* **Large in-memory data structures** storing statistics
* **Performance degradation** in large deployments
* Duplicate functionality compared with modern observability stacks

Because of these limitations, RabbitMQ is standardizing on **external metrics collection** instead.

---

### New Recommended Approach

RabbitMQ now expects metrics to be collected using the **Prometheus plugin**:

```
rabbitmq_prometheus
```

This exposes metrics at:

```
http://<node>:15692/metrics
```

These metrics are intended to be scraped by a monitoring system such as:

```
Prometheus → Grafana
```

This architecture scales much better than the legacy in-memory collector.

---

### What You Will Notice

If `management_metrics_collection` is disabled, the Management UI will still function but **rate and graph statistics disappear**.

Typical message in the UI:

```
Stats in management UI are disabled on this node
```

The UI still shows operational information such as:

* nodes
* queues
* connections
* channels
* exchanges
* cluster topology
* policies

However, **throughput graphs and rate statistics are no longer displayed**.

---

### Temporary Compatibility Option

For development or small environments, the legacy behavior can still be enabled.

In this stack, we have enabled it by adding to `rabbitmq.conf`:

```ini
deprecated_features.permit.management_metrics_collection = true
```

This restores the historical statistics collection used by the Management UI.

Note that this compatibility setting will eventually be removed in a future major release.

---

### Practical Impact

For most teams:

* The **Management UI remains a control and debugging interface**
* **Operational metrics should be collected externally**
* Monitoring dashboards should migrate to **Prometheus/Grafana**

For small clusters or development environments, temporarily enabling the deprecated collector can make the UI easier to use.
