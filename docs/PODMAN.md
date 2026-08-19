# Running under Podman

If `docker` on your machine is podman's CLI shim, `docker compose --build`
fails with **`Error: unknown flag: --build`**. Podman does not implement
compose natively — `podman compose` only delegates to an external provider
(`docker-compose` or `podman-compose`), and if none is installed you get that
error.

Three ways forward, easiest first.

## Option 1 — the podman script (no extra installs)

```bash
bash scripts/run-podman.sh
```

Builds the image and starts all three containers **in a single pod**. Then:

```bash
bash scripts/run-podman.sh logs     # follow exporter logs
bash scripts/run-podman.sh stop     # tear down
```

Override the demo settings the same way:

```bash
DEMO_START_HOURS=26 DEMO_SPEED=60 bash scripts/run-podman.sh
```

## Option 2 — install podman-compose

```bash
pip3 install podman-compose
podman-compose up --build
```

Note it is `podman-compose` (hyphen), not `podman compose`. It reads the same
`docker-compose.yml`. Coverage of the compose spec is good but not complete;
this file is simple enough that it works.

## Option 3 — install the real Docker Compose v2 plugin

```bash
mkdir -p ~/.docker/cli-plugins
curl -SL https://github.com/docker/compose/releases/latest/download/docker-compose-linux-x86_64 \
  -o ~/.docker/cli-plugins/docker-compose
chmod +x ~/.docker/cli-plugins/docker-compose

systemctl --user enable --now podman.socket    # rootless
# or, running as root:  systemctl enable --now podman.socket

export DOCKER_HOST=unix:///run/user/$(id -u)/podman/podman.sock
docker compose up --build
```

Compose v2 speaks the Docker API, and podman's socket serves it. Works, but
it is the most moving parts of the three.

## Why a pod instead of a network

Podman 3.x writes CNI config files with `"cniVersion": "1.0.0"`, but the
`firewall` plugin shipped in older `containernetworking-plugins` packages only
understands up to `0.4.0`. The result is that `podman network create` appears to
succeed, then every `podman run` against it fails:

```
WARN Error validating CNI config file /etc/cni/net.d/nextfill.conflist:
     [plugin firewall does not support config version "1.0.0"]
ERRO CNI network "nextfill" not found
Error: error configuring network namespace for container ...
```

A **pod** sidesteps this. Containers in a pod share one network namespace, so
they reach each other on `localhost` with no custom network and no DNS plugin.
The script generates `prometheus.yml` and the Grafana datasource pointing at
`localhost` instead of container names, into `.local-run/` (gitignored). The
committed configs, which use container names, are left untouched for Docker
and Kubernetes.

**If you would rather fix CNI properly**, either patch the version by hand:

```bash
sed -i 's/"cniVersion": *"1.0.0"/"cniVersion": "0.4.0"/' \
  /etc/cni/net.d/nextfill.conflist
```

or upgrade to podman 4+, which replaced CNI with netavark and does not have this
problem. Then `MODE=network bash scripts/run-podman.sh` uses container-name DNS
like Docker does. The script also attempts the version patch automatically in
network mode.

## Podman-specific gotchas

**Container DNS (network mode only).** Containers resolve each other by name
only on a *user-defined* network. On the default podman network there is no DNS
and Prometheus cannot reach `nextfill:8080`. Check that `aardvark-dns`
(podman 4+) or `podman-plugins` (podman 3) is installed:

```bash
podman network inspect nextfill | grep -i dns
```

Pod mode does not need any of this.

**Healthcheck warnings during build.** `Healthcheck is not supported for OCI
image format and will be ignored` is harmless — podman defaults to the OCI
image format, which has no HEALTHCHECK field. Kubernetes uses the probes in
`deployment.yaml` anyway. Silence it with `podman build --format docker` if it
bothers you.

**SELinux.** On Fedora/RHEL, bind mounts need a `:z` or `:Z` suffix or the
container gets permission denied on the config files. The script already adds
`:z`. On Debian/Ubuntu it is ignored harmlessly.

**Rootless port binding.** Ports 3000, 8080, and 9090 are all above 1024, so
rootless podman binds them fine. No `sudo` needed.

**Image names.** Podman does not assume Docker Hub. The script uses fully
qualified `docker.io/prom/prometheus:v2.53.0` rather than `prom/prometheus`,
which otherwise triggers an interactive registry prompt or an error depending
on your `unqualified-search-registries` setting.

**`podman ps` shows Exited.** Get the reason:

```bash
podman logs nextfill
podman inspect nextfill --format '{{.State.ExitCode}} {{.State.Error}}'
```

## When a container fails to start

The script prints podman's actual stderr. Common causes:

| podman says | Cause | Fix |
|---|---|---|
| `no such image` / pull errors | Registry unreachable or image not cached | `podman pull docker.io/prom/prometheus:v2.53.0` by hand |
| `statfs ...: no such file or directory` | A bind-mount source path doesn't exist | Run the script from the repo root; check `.local-run/` was generated |
| `incorrect volume format, should be [host-dir:]ctr-dir[:option]` | Mount options chained with colons (`:ro:z`) | Options go in ONE field, comma-separated: `:ro,z` |
| `permission denied` reading config | SELinux relabel needed | Add `,z` to the mount options (the script does this automatically when SELinux is enforcing) |
| `port is already allocated` | Something else on 3000/8080/9090 | `ss -lntp \| grep -E '3000\|8080\|9090'` and stop it, or change the pod's `-p` flags |
| `pod already exists` | Previous run not cleaned | `bash scripts/run-podman.sh stop` |

To reproduce a failure by hand with full output, drop the `-d`:

```bash
podman run --rm --pod nextfill-pod \
  -v "$PWD/.local-run/prometheus.yml:/etc/prometheus/prometheus.yml:ro" \
  -v "$PWD/prometheus/rules.yml:/etc/prometheus/rules.yml:ro" \
  docker.io/prom/prometheus:v2.53.0
```

Running in the foreground shows startup errors that `-d` hides — a malformed
rules file, for example, makes Prometheus exit immediately with the parse error
on stderr.

## Verifying it worked

```bash
bash scripts/run-podman.sh status
```

Or by hand:

```bash
podman ps                                   # three containers Up
curl -s localhost:8080/readyz               # {"ready":true,...}
curl -s localhost:9090/api/v1/targets | grep -o '"health":"[a-z]*"'   # "up"
```

If the Prometheus target is **down** while `localhost:8080` works from your
shell, it is a networking problem, not an app problem: in pod mode check that
all three containers really are in the pod (`podman pod ps`); in network mode
see the DNS note above.
