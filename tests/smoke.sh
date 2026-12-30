#!/usr/bin/env bash
set -euo pipefail

image=${1:?usage: smoke.sh <image>}

run() {
  docker run --rm -i "$@"
}

# Capture output first, so grep -q never cuts a docker run short.
expect() {
  local pattern=$1 out
  shift
  out=$(run --network none "$image" "$@" 2>&1)
  printf '%s: %s\n' "$1" "${out%%$'\n'*}"
  grep -qE "$pattern" <<< "$out"
}

test "$(run "$image" id -u < /dev/null)" != "0"

# Every tool starts as the non-root user.
expect '^curl 8\.' curl --version
expect '^DiG 9\.' dig -v
expect 'iputils' ping -V
expect '^mtr 0\.' mtr --version
expect 'traceroute' traceroute --version
expect 'OpenBSD netcat|usage' nc -h
expect '^socat version' socat -V
expect '^iperf 3\.' iperf3 --version
expect '^OpenSSL 3\.' openssl version
expect '^ip utility' ip -V
expect '^ss utility' ss -V
expect '^strace -- version' strace -V
expect 'revision' lsof -v
expect '^htop 3\.' htop --version
expect 'procps' ps --version
expect '^jq-1\.' jq --version
expect '^psql \(PostgreSQL\)' psql --version
expect 'mariadb|MariaDB' mysql --version
expect '^valkey-cli' redis-cli --version
expect '^grpcurl v1\.' grpcurl -version
expect 'VIM' vim --version

# With NET_RAW and NET_ADMIN, as kubectl debug --profile=netadmin grants, the non-root user
# can capture packets and run mtr through the file capabilities.
caps=(--network bridge --cap-drop ALL --cap-add NET_RAW --cap-add NET_ADMIN)
out=$(run "${caps[@]}" "$image" tcpdump --version < /dev/null 2>&1)
grep -q '^tcpdump version' <<< "$out"
out=$(run "${caps[@]}" "$image" sh -c \
  'tcpdump -i lo -n -c 2 icmp > /tmp/capture 2>&1 & sleep 2; ping -c 2 -W 1 127.0.0.1 > /dev/null; wait; cat /tmp/capture' < /dev/null)
printf 'tcpdump capture: %s\n' "$(grep 'captured' <<< "$out")"
grep -q '2 packets captured' <<< "$out"
out=$(run "${caps[@]}" "$image" mtr --report --report-cycles 1 --no-dns 127.0.0.1 < /dev/null)
grep -q '127.0.0.1' <<< "$out"

# Without any capabilities, as in a pod with the restricted Pod Security Standard,
# ping still works through unprivileged ICMP sockets.
out=$(run --network bridge --cap-drop ALL "$image" ping -c 1 -W 2 127.0.0.1 < /dev/null)
grep -q '1 received' <<< "$out"

# Without NET_RAW and NET_ADMIN, capture is refused instead of silently capturing nothing.
if run --network bridge --cap-drop ALL "$image" tcpdump -i lo -c 1 < /dev/null > /dev/null 2>&1; then
  echo "tcpdump captured without NET_RAW"
  exit 1
fi

# Throughput test against itself.
out=$(run --network bridge "$image" sh -c 'iperf3 -s -D -1 && sleep 1 && iperf3 -c 127.0.0.1 -t 1' < /dev/null)
grep -q 'receiver' <<< "$out"
