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

RUN apk add --no-cache tini poppler-utils bash git

WORKDIR /app
COPY --from=build /app/deploy/daemon ./apps/daemon
COPY --from=build /src/apps/web/out ./apps/web/out
COPY --from=build /src/skills ./skills
COPY --from=build /src/design-systems ./design-systems
COPY --from=build /src/craft ./craft
COPY --from=build /src/prompt-templates ./prompt-templates
COPY --from=build /src/assets/frames ./assets/frames
COPY --from=build /src/assets/community-pets ./assets/community-pets
COPY --from=build /src/plugins/_official ./plugins/_official

RUN mkdir -p /app/.od

# Installed as root -- OD's daemon spawns this CLI as a local child process to
# actually run design skills (see upstream docs/agent-adapters.md).
RUN npm install -g @anthropic-ai/claude-code

ENV NODE_ENV=production
ENV NODE_OPTIONS=--max-old-space-size=192
# :: (dual-stack) not 0.0.0.0 -- Railway's healthcheck prober connects over
# IPv6 and can't reach an IPv4-only bind.
ENV OD_BIND_HOST=::
ENV OD_PORT=7456
# Pinned inside the mounted volume (/app/.od) so `claude login` persists across
# restarts/redeploys, and so it's the SAME home whether you log in via the
# Railway web terminal or from the daemon's own spawned process -- this
# service runs single-user (no non-root privilege drop; it's a single-tenant
# box already gated behind OD_API_TOKEN, so that split just caused a
# home-directory mismatch between login and detection for no real benefit).
ENV HOME=/app/.od/home

EXPOSE 7456

ENTRYPOINT ["/sbin/tini", "--"]
CMD ["node", "apps/daemon/dist/cli.js", "--no-open"]
