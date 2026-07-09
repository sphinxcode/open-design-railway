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

RUN apk add --no-cache tini su-exec poppler-utils bash git && \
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

# Baked in while still root -- OD's daemon spawns this CLI as a local child
# process to actually run design skills (see upstream docs/agent-adapters.md).
RUN npm install -g @anthropic-ai/claude-code

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENV NODE_ENV=production
ENV NODE_OPTIONS=--max-old-space-size=192
ENV OD_BIND_HOST=0.0.0.0
ENV OD_PORT=7456

EXPOSE 7456

# Stays root at container start so entrypoint.sh can fix volume ownership,
# then drops to the non-root open-design user via su-exec before exec'ing CMD.
ENTRYPOINT ["/sbin/tini", "--", "/entrypoint.sh"]
CMD ["node", "apps/daemon/dist/cli.js", "--no-open"]
