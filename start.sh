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

# Real interactive shell at /terminal (via the proxy) -- for CLI logins that
# need a paste-back-into-the-same-session step (e.g. `claude setup-token`,
# which cannot complete via a one-shot exec from a different process) and for
# installing additional coding-agent CLIs ad hoc. Loopback-only; ttyd is not
# reachable except through the Basic-Auth proxy. Runs as root deliberately --
# unlike the daemon, nothing here passes --permission-mode bypassPermissions,
# so Claude Code's root guard never triggers on a plain interactive `claude`
# run; running as root here just means npm -g / apk installs work without
# friction. ttyd's own -c is a second Basic Auth layer (defense-in-depth --
# this is root shell access) using the same credentials as the outer proxy.
ttyd -p "${OD_TERMINAL_PORT:-7682}" -i 127.0.0.1 -W -b /terminal -c "${OD_PROXY_USER}:${OD_PROXY_PASS}" bash &
TTYD_PID=$!

trap 'kill -TERM $DAEMON_PID $PROXY_PID $TTYD_PID 2>/dev/null' TERM INT

# Fail-fast on the core pair only -- if ttyd dies it's just unavailable until
# the next restart, no need to take down the whole design app over it.
wait -n "$DAEMON_PID" "$PROXY_PID"
kill -TERM $DAEMON_PID $PROXY_PID $TTYD_PID 2>/dev/null
wait
