#!/bin/bash
set -e

# Railway mounts the volume root-owned at container start, overriding the
# image's build-time chown -- fix it before dropping to the non-root user.
# This is load-bearing, not cosmetic: OD always spawns `claude` with
# `--permission-mode bypassPermissions`, and Claude Code hard-refuses that
# flag when its own process is root/sudo ("cannot be used with root/sudo
# privileges for security reasons"). So the daemon -- which spawns `claude`
# -- MUST run non-root, or every design-skill run fails immediately.
mkdir -p /app/.od
chown -R open-design:open-design /app/.od

su-exec open-design node apps/daemon/dist/cli.js --no-open &
DAEMON_PID=$!

su-exec open-design node proxy.js &
PROXY_PID=$!

trap 'kill -TERM $DAEMON_PID $PROXY_PID 2>/dev/null' TERM INT

# Fail-fast: if either process dies, tear down the other and exit so Railway
# restarts the whole thing rather than limping along with only one half up.
wait -n "$DAEMON_PID" "$PROXY_PID"
kill -TERM $DAEMON_PID $PROXY_PID 2>/dev/null
wait
