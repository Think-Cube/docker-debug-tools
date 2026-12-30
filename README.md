# docker-debug-tools

A small image for troubleshooting inside Kubernetes clusters: network, DNS, TLS, process and database-connection tools in one non-root container that you attach to a misbehaving pod with `kubectl debug`, or run next to it.

It is built to be pulled quickly on any node during an incident, at about 210 MB, and to work under restrictive pod security settings.

Images are built for `linux/amd64` and `linux/arm64`, run as a non-root user and ship with an SBOM, build provenance and a keyless signature.

## Images

Images are published to GitHub Container Registry as `ghcr.io/think-cube/debug-tools`.

| Tag | Meaning | Changes? |
|---|---|---|
| `1.0.0` | Exact release | Never |
| `1.0`, `1`, `latest` | Newest matching release | With each release |
| `edge` | Newest build of `main` | With each merge and weekly rebuild |
| `edge-YYYYMMDD` | Weekly rebuild of `main` with current OS patches | Never |
| `sha-<commit>` | Build of one `main` commit | Never |

For production clusters, pin by digest: `ghcr.io/think-cube/debug-tools:1.0.0@sha256:...`.

## What is in the image

| Area | Tools |
|---|---|
| HTTP and TLS | `curl`, `openssl`, `grpcurl` |
| DNS | `dig`, `nslookup`, `host` |
| Network | `ping`, `traceroute`, `mtr`, `tcpdump`, `nc`, `socat`, `iperf3`, `ip`, `ss` |
| Processes | `ps`, `htop`, `lsof`, `strace` |
| Databases | `psql`, `mysql`/`mariadb`, `redis-cli` (Valkey, compatible with Redis) |
| Everyday | `bash`, `jq`, `vim`, `less` |

Packages come from Alpine Linux, in the version on the `FROM` line of the `Dockerfile`. `grpcurl` is built from its release source with the current Go.

## Usage

### Debug a running pod

Attach an ephemeral container that shares the pod's network, and the target container's processes with `--target`:

```bash
kubectl debug -it pod/web-7d9c8 --image=ghcr.io/think-cube/debug-tools:1 --target=web
```

Inside it, the pod's own view of the network is yours:

```bash
curl -v http://localhost:8080/healthz
dig +search payments
nc -zv postgres 5432
openssl s_client -connect api.example.com:443 -servername api.example.com
ps aux
```

### Capture traffic

Packet capture and `mtr` need the `NET_RAW` and `NET_ADMIN` capabilities, which the `netadmin` profile grants. They work as the image's non-root user:

```bash
kubectl debug -it pod/web-7d9c8 --image=ghcr.io/think-cube/debug-tools:1 --target=web --profile=netadmin -- \
  tcpdump -i any -n port 8080
```

Without those capabilities, `tcpdump` and `mtr` stop with `Operation not permitted`. `ping` works either way.

To keep a capture, write it to a file and copy it out while the container still runs:

```bash
tcpdump -i any -w /tmp/web.pcap port 8080
kubectl cp -c <debug container> web-7d9c8:/tmp/web.pcap ./web.pcap
```

### Pod security

| Namespace policy | What works |
|---|---|
| `restricted` (`kubectl debug --profile=restricted`) | everything except `tcpdump` and `mtr` |
| `baseline` with `--profile=netadmin` | everything, including capture |
| Tracing the target's processes | `strace -p` and reading `/proc/<pid>` of a process with another user need root; see below |

When a task needs root, such as tracing a process or reading root-owned files, override the image's user with a custom profile:

```bash
echo '{"securityContext": {"runAsUser": 0, "runAsNonRoot": false}}' > root.json
kubectl debug -it pod/web-7d9c8 --image=ghcr.io/think-cube/debug-tools:1 --target=web --profile=sysadmin --custom=root.json
```

### Debug a node

```bash
kubectl debug node/aks-nodepool1-12345678-vmss000000 -it --image=ghcr.io/think-cube/debug-tools:1 --profile=sysadmin --custom=root.json
```

The node's file system is mounted at `/host`, and `root.json` from above lets you read all of it.

### As a standalone pod

To test from a fresh pod, for example to compare with an application pod or to check a network policy:

```bash
kubectl run debug --rm -it --restart=Never --image=ghcr.io/think-cube/debug-tools:1
```

### With Docker

```bash
docker run --rm -it --network container:<container> ghcr.io/think-cube/debug-tools:1
docker run --rm -it --network host --cap-add NET_RAW --cap-add NET_ADMIN ghcr.io/think-cube/debug-tools:1 tcpdump -i any
```

## Verify an image

Check the signature:

```bash
cosign verify ghcr.io/think-cube/debug-tools:1.0.0 \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/Think-Cube/workflows/\.github/workflows/container-image\.yml@refs/tags/v.+$'
```

Read the SBOM and provenance:

```bash
docker buildx imagetools inspect ghcr.io/think-cube/debug-tools:1.0.0 --format '{{ json .SBOM }}'
docker buildx imagetools inspect ghcr.io/think-cube/debug-tools:1.0.0 --format '{{ json .Provenance }}'
```

## Build and test locally

```bash
docker build -t debug-tools:local .
bash tests/smoke.sh debug-tools:local
```

The smoke test runs every tool as the non-root user, captures loopback traffic with only `NET_RAW` and `NET_ADMIN`, checks that capture is refused without them and that `ping` works without any capabilities, and runs an `iperf3` test.

## Support

Only the newest release receives fixes. `main` is rebuilt every week, and images with fixable critical vulnerabilities are not published. Report security issues through [GitHub private vulnerability reporting](https://github.com/Think-Cube/docker-debug-tools/security/advisories/new).

## License

This project is licensed under the [MIT License](LICENSE). Each tool in the image keeps its own license.

## Contribution

Feel free to contribute by opening issues or pull requests. Your feedback and improvements are highly appreciated!
