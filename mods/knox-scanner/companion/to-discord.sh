#!/usr/bin/env bash
# Run with bash to-discord.sh and paste the webhook at the hidden prompt.
set -euo pipefail
umask 077
webhook=${1:-}
if [[ -z $webhook ]]; then
  read -rsp 'Discord webhook URL: ' webhook
  printf '\n' >&2
fi
# curl reads the private URL on stdin. Restrict it to one literal config value.
if [[ -z $webhook || $webhook == *[[:space:]]* || $webhook == *'"'* || $webhook == *'\'* ]]; then
  echo 'Invalid webhook URL.' >&2
  exit 1
fi
feed="$HOME/Zomboid/Lua/KnoxScanner.txt"
touch "$feed"
scratch=$(mktemp -d)
# Read the follower PID first so stopping the relay also closes tail on macOS bash.
exec 3< <(sh -c 'echo "$$"; exec tail -n 0 -F "$1"' sh "$feed")
read -r follower <&3
trap 'kill "$follower" 2>/dev/null || :; rm -rf "$scratch"' EXIT
while IFS= read -r line; do
  printf '%s' "$line" > "$scratch/post"
  while :; do
    if ! status=$(printf 'url = "%s"\n' "$webhook" | curl -q -s --config - \
        --data-binary "@$scratch/post" -H 'Content-Type: application/json; charset=utf-8' \
        -D "$scratch/headers" -o "$scratch/reply" -w '%{http_code}'); then
      echo 'Connection failed. Delivery is unknown. Relay stopped.' >&2
      exit 1
    fi
    case $status in
      2??) break ;;
      429)
        delay=$(awk 'tolower($1) == "retry-after:" {gsub(/\r/, "", $2); print $2}' "$scratch/headers")
        if ! [[ $delay =~ ^[0-9]+([.][0-9]+)?$ ]]; then
          delay=$(sed -nE 's/.*"retry_after"[[:space:]]*:[[:space:]]*([0-9]+([.][0-9]+)?)[[:space:]]*[,}].*/\1/p' "$scratch/reply")
        fi
        if ! [[ $delay =~ ^[0-9]+([.][0-9]+)?$ ]]; then
          echo 'Discord rate-limited the relay without a retry interval. Relay stopped.' >&2
          exit 1
        fi
        sleep "$delay"
        ;;
      *) echo "Discord returned HTTP $status. Relay stopped." >&2; exit 1 ;;
    esac
  done
done <&3
