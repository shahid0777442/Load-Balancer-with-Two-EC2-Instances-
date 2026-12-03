#!/bin/bash
# Usage: ./test-distribution.sh <ALB-DNS-NAME> [requests]
# Sends N requests to the ALB and counts which backend answered.
ALB="${1:?Usage: $0 <ALB-DNS-NAME> [requests]}"
N="${2:-20}"
for i in $(seq 1 "$N"); do curl -s "http://$ALB/whoami"; done | sort | uniq -c
