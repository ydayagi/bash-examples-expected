#!/bin/bash
# Kept bash from monitoring/service-watchdog.sh: the restart/sleep/count loop
# with its alert call is a timed retry procedure.
set -euo pipefail

service="$1"
max="$2"
interval="$3"
webhook="$4"

restarts=0
until systemctl is-active --quiet "$service"; do
    restarts=$((restarts + 1))
    if [ "$restarts" -gt "$max" ]; then
        curl -fsS -X POST "$webhook" \
            -H "Content-Type: application/json" \
            -d "{\"service\": \"$service\", \"status\": \"down\"}" > /dev/null
        echo "Service $service is down after $max restarts" >&2
        exit 1
    fi
    systemctl restart "$service"
    sleep "$interval"
done
