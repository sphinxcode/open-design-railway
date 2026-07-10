ARG NODE_IMAGE=docker.io/library/node:24-alpine
ARG RUNTIME_IMAGE=docker.io/library/node:24-alpine

FROM ${NODE_IMAGE} AS build

ENV CI=true
RUN apk add --no-cache python3 make g++ git

WORKDIR /src
# ghcr.io/nexu-io/od:latest is not publicly pullable (403, private package) even
# though the repo is public -- build from source instead. This runs on Railway's
# builder, not the constrained dev VPS this config was authored on.
RUN git clone --depth 1 https://github.com/nexu-io/open-design.git .

RUN corepack enable && \
    corepack prepare pnpm@10.33.2 --activate && \
    pnpm install --frozen-lockfile

RUN pnpm --filter @open-design/daemon build && \
    pnpm --filter @open-design/web build && \
    pnpm --filter @open-design/daemon deploy --legacy --prod /app/deploy/daemon && \
    pnpm store prune

FROM ${RUNTIME_IMAGE}

# su-exec drops root -> open-design after start.sh fixes volume ownership.
RUN apk add --no-cache tini bash su-exec poppler-utils git && \
    addgroup -S -g 1001 open-design && \
    adduser -S -D -H -u 1001 -G open-design open-design

WORKDIR /app
COPY --from=build --chown=open-design:open-design /app/deploy/daemon ./apps/daemon
COPY --from=build --chown=open-design:open-design /src/apps/web/out ./apps/web/out
COPY --from=build --chown=open-design:open-design /src/skills ./skills
COPY --from=build --chown=open-design:open-design /src/design-systems ./design-systems
COPY --from=build --chown=open-design:open-design /src/craft ./craft
COPY --from=build --chown=open-design:open-design /src/prompt-templates ./prompt-templates
COPY --from=build --chown=open-design:open-design /src/assets/frames ./assets/frames
COPY --from=build --chown=open-design:open-design /src/assets/community-pets ./assets/community-pets
COPY --from=build --chown=open-design:open-design /src/plugins/_official ./plugins/_official

RUN mkdir -p /app/.od && chown -R open-design:open-design /app

# Installed as root (build time) -- OD's daemon spawns this CLI as a local
# child process, as the non-root open-design user, to actually run design
# skills (see upstream docs/agent-adapters.md).
RUN npm install -g @anthropic-ai/claude-code

COPY proxy.js /app/proxy.js
COPY start.sh /app/start.sh
RUN chmod +x /app/start.sh

ENV NODE_ENV=production
ENV NODE_OPTIONS=--max-old-space-size=192
# Loopback-only -- the Basic-Auth proxy (proxy.js) is the only thing Railway's
# public domain points at, so the daemon itself no longer needs OD_API_TOKEN's
# bearer gate (that guard only activates for non-loopback binds).
ENV OD_BIND_HOST=127.0.0.1
ENV OD_PORT=7457
ENV OD_INTERNAL_PORT=7457
# Pinned inside the mounted volume (/app/.od) so it persists across
# restarts/redeploys. No longer holds login credentials (auth is via
# CLAUDE_CODE_OAUTH_TOKEN env var, not a file-based login) but still used
# for the various tool-search directories (~/.local/bin etc.).
ENV HOME=/app/.od/home

EXPOSE 7456

# Stays root at container start so start.sh can fix volume ownership, then
# drops both processes to the non-root open-design user via su-exec.
ENTRYPOINT ["/sbin/tini", "--"]
CMD ["/app/start.sh"]
