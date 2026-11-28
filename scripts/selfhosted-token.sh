#!/usr/bin/env bash
# Signs in to a self-hosted Multica server without email and prints the session
# token. With no email provider configured, the backend logs the one-time code.
#
# Usage: scripts/selfhosted-token.sh <api-url> <email> <backend-container>
set -euo pipefail
api=$1
email=$2
container=$3

for _ in $(seq 1 30); do
  if curl -fsS -X POST -H 'Content-Type: application/json' -d "{\"email\":\"$email\"}" "$api/auth/send-code" >/dev/null; then
    break
  fi
  sleep 5
done
sleep 1
code=$(docker logs --since 5m "$container" 2>&1 | grep -oE "Verification code for [^:]+: ?[0-9]{6}" | tail -1 | grep -oE '[0-9]{6}$')
curl -fsS -X POST -H 'Content-Type: application/json' -d "{\"email\":\"$email\",\"code\":\"$code\"}" "$api/auth/verify-code" | jq -r .token
