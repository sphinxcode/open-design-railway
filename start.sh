#!/bin/bash
set -e

node apps/daemon/dist/cli.js --no-open &
DAEMON_PID=$!

node proxy.js &
PROXY_PID=$!

trap 'kill -TERM $DAEMON_PID $PROXY_PID 2>/dev/null' TERM INT

# Fail-fast: if either process dies, tear down the other and exit so Railway
# restarts the whole thing rather than limping along with only one half up.
wait -n "$DAEMON_PID" "$PROXY_PID"
kill -TERM $DAEMON_PID $PROXY_PID 2>/dev/null
wait
