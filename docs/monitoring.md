# Metrics and logs

Trako has metrics for Prometheus and writes its logs to the output of the container. Grafana reads neither of them
itself: it asks Prometheus for the metrics and Loki for the logs.

```
Metrics:  Trako, port 8081   <-- Prometheus <-- Grafana
Logs:     container output   --> Alloy --> Loki <-- Grafana
```

## Ports

| Port | What | Open to the internet |
|---|---|---|
| 80, 443 | The app and the API | Yes |
| 8081 | The metrics, at `/actuator/prometheus` | **No**, they need no login |

Do not add 8081 to `ports:` in `docker-compose.yml`, and do not pass it to `docker run` with `-p`. Containers in the same
Docker network reach it without that.

## Metrics

Add Trako to `prometheus.yml`. `tracko_app` is the name of the container:

```yaml
scrape_configs:
  - job_name: trako
    metrics_path: /actuator/prometheus
    static_configs:
      - targets: ["tracko_app:8081"]
```

Prometheus has to be in the same Docker network as Trako. Docker Compose names that network after the folder, for example
`trako_default`; `docker network ls` shows the name. In the Compose file of Prometheus:

```yaml
services:
  prometheus:
    networks: [default, trako]

networks:
  trako:
    external: true
    name: trako_default
```

If Prometheus runs on another computer, publish the port only on the private address of the server, for example
`"192.168.0.10:8081:8081"`.

In Prometheus, `up{job="trako"}` is 1 when it works. It is 0 when the backend is down, also when the container still runs.

### Queries for Grafana

| What | Query |
|---|---|
| Requests per second | `sum(rate(http_server_requests_seconds_count[5m]))` |
| Most used operations in a day | `topk(10, sum by (method, uri) (increase(http_server_requests_seconds_count[1d])))` |
| Least used operations in a day | `bottomk(10, sum by (method, uri) (increase(http_server_requests_seconds_count[1d])))` |
| Average response time per operation | `sum by (method, uri) (rate(http_server_requests_seconds_sum[5m])) / sum by (method, uri) (rate(http_server_requests_seconds_count[5m]))` |
| Server errors per second | `sum(rate(http_server_requests_seconds_count{status=~"5.."}[5m]))` |
| Memory used by the backend | `sum by (area) (jvm_memory_used_bytes)` |
| CPU used by the backend, from 0 to 1 | `process_cpu_usage` |
| Bytes sent per second | `sum(rate(tomcat_global_sent_bytes_total[5m]))` |
| Bytes received per second | `sum(rate(tomcat_global_received_bytes_total[5m]))` |
| Database connections in use | `hikaricp_connections_active` |

- An operation that nobody used since the last start is not in the metrics at all, so it is not in the least used ones either.
- The bytes are those of the API's requests and responses, without their headers. The files of the web app come from nginx
  and are not counted.
- A request that is refused before it reaches an operation can have the `uri` `UNKNOWN`.

## Logs

[Grafana Alloy](https://grafana.com/docs/alloy/latest/) reads the output of the container from Docker and sends it to Loki.
It needs access to `/var/run/docker.sock`, and no port of Trako:

```
discovery.docker "trako" {
  host = "unix:///var/run/docker.sock"

  filter {
    name   = "name"
    values = ["tracko_app"]
  }
}

loki.source.docker "trako" {
  host       = "unix:///var/run/docker.sock"
  targets    = discovery.docker.trako.targets
  labels     = {"app" = "trako"}
  forward_to = [loki.write.default.receiver]
}

loki.write "default" {
  endpoint {
    url = "http://loki:3100/loki/api/v1/push"
  }
}
```

In Grafana, `{app="trako"}` then shows the logs, and `{app="trako"} |= " ERROR "` only the errors.

The logs name users, accounts and transactions by their id. They leave out phone numbers, email addresses, amounts, names
and search texts. An error message of the database can still contain such a value.

The access log of nginx is not in the output. It stays in the container, in `/var/log/nginx/`.
