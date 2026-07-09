#!/bin/sh
set -e
# Railway mounts the volume root-owned at container start, overriding the
# image's build-time chown -- fix ownership before dropping to the non-root
# open-design user the daemon actually runs as.
mkdir -p /app/.od
chown -R open-design:open-design /app/.od
exec su-exec open-design "$@"
