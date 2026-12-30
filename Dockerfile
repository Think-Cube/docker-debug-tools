FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine3.24@sha256:73ccbb50bd7aee45389a12248d61e76f144a841429551fd6208201b535b09868 AS grpcurl

ARG TARGETOS
ARG TARGETARCH
ARG GRPCURL_VERSION=1.9.4

# grpcurl is not packaged for Alpine, and its release binaries are built with an older Go whose
# standard library has fixed vulnerabilities, so the same release is built here with the current Go.
# The Go checksum database verifies the source.
ENV CGO_ENABLED=0
# go install puts a cross-compiled binary in a per-platform subdirectory, so it is looked up by name.
RUN GOOS=$TARGETOS GOARCH=$TARGETARCH \
    go install -trimpath -ldflags="-s -w -X main.version=v${GRPCURL_VERSION}" \
        "github.com/fullstorydev/grpcurl/cmd/grpcurl@v${GRPCURL_VERSION}" && \
    mkdir /out && \
    find "$(go env GOPATH)/bin" -type f -name grpcurl -exec cp {} /out/ \;

FROM alpine:3.25.1@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e

LABEL org.opencontainers.image.title="debug-tools" \
      org.opencontainers.image.description="Network, process and service troubleshooting tools for Kubernetes debug containers, in a non-root image" \
      org.opencontainers.image.vendor="Think-Cube" \
      org.opencontainers.image.authors="contact@thinkcube.dev" \
      org.opencontainers.image.licenses="MIT"

ENV LANG=C.UTF-8

# The upgrade is what lets the weekly rebuild pick up security patches
# while the base image stays pinned by digest.
# File capabilities let the non-root user capture packets and send raw probes in containers
# granted NET_RAW and NET_ADMIN, such as kubectl debug --profile=netadmin. tcpdump and mtr-packet
# refuse to start without them; ping only uses NET_RAW when it is there, so it works everywhere.
RUN apk upgrade --no-cache && \
    apk add --no-cache \
        bash \
        bind-tools \
        ca-certificates \
        curl \
        htop \
        iperf3 \
        iproute2 \
        iputils \
        jq \
        less \
        lsof \
        mariadb-client \
        mtr \
        netcat-openbsd \
        openssl \
        postgresql18-client \
        procps-ng \
        socat \
        strace \
        tcpdump \
        traceroute \
        valkey-cli \
        vim && \
    apk add --no-cache --virtual .setcap libcap-utils && \
    setcap cap_net_raw,cap_net_admin+ep /usr/bin/tcpdump && \
    setcap cap_net_raw+ep /usr/sbin/mtr-packet && \
    setcap cap_net_raw+p /bin/ping && \
    apk del .setcap && \
    ln -s valkey-cli /usr/bin/redis-cli

COPY --from=grpcurl /out/grpcurl /usr/local/bin/grpcurl

RUN addgroup -S -g 10001 app && \
    adduser -S -D -u 10001 -G app -h /home/app -s /bin/bash app && \
    install -d -o app -g app /work

WORKDIR /work

USER 10001:10001

CMD ["bash"]
