#!/bin/bash
# Usage: ./test-failover.sh <ALB-DNS-NAME> [rounds]
# Every 10 s sends 10 requests and prints the HTTP status counts with a timestamp.
# Run it while stopping nginx on one backend (sudo systemctl stop nginx) to watch
# 502 responses appear and then stop once the target is marked unhealthy.
ALB="${1:?Usage: $0 <ALB-DNS-NAME> [rounds]}"
ROUNDS="${2:-12}"
for n in $(seq 1 "$ROUNDS"); do
  echo "--- $(date +%T)"
  for i in $(seq 1 10); do
    curl -s -o /dev/null -w "%{http_code}\n" "http://$ALB/whoami"
  done | sort | uniq -c
  sleep 10
done
