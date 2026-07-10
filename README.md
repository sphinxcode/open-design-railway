# open-design-railway

Railway deploy config for [nexu-io/open-design](https://github.com/nexu-io/open-design).

**Builds from source**, not from `ghcr.io/nexu-io/od:latest` -- that package returns 403
(private) even though the repo is public. The Dockerfile `git clone`s upstream `main` at
build time and runs their own multi-stage build, on Railway's builder.

Adds the Claude Code CLI on top -- the daemon `spawn()`s this CLI as a local child process
to actually run design skills (there's no remote/network execution bridge upstream as of
this writing, per their `docs/agent-adapters.md`).

Runs the daemon as non-root (`open-design`, via `su-exec` after `start.sh` fixes the
freshly-mounted Railway volume's ownership). This is load-bearing, not just hardening:
OD always spawns `claude` with `--permission-mode bypassPermissions`, and Claude Code
hard-refuses that combination when its own process is root.

## Basic-Auth proxy (`proxy.js` / `start.sh`)

Upstream's own deploy docs say: "the web UI does not put that secret
[`Authorization: Bearer <OD_API_TOKEN>`] in browser requests" -- meaning you cannot open
the OD web UI directly over a public domain once `OD_API_TOKEN` is required, and their
recommended fix is a trusted reverse proxy in front that injects the header server-side.

`start.sh` runs three processes: the OD daemon (loopback-only, `127.0.0.1:7457`, no token
needed since loopback bypasses that guard entirely), `proxy.js` (the only thing bound to
the public port, dual-stack `::` for Railway's IPv6 healthcheck prober), and `ttyd` (see
below). `proxy.js` gates every request with plain HTTP Basic Auth (`OD_PROXY_USER` /
`OD_PROXY_PASS`) except the open health/version probes.

## Terminal (`/terminal`)

A real interactive shell, backed by `ttyd` (loopback-only, `127.0.0.1:7682`), routed
through the same proxy at `/terminal`. Runs as **root** deliberately (unlike the daemon --
nothing here passes `--permission-mode bypassPermissions`, so Claude Code's root guard
never fires on a plain interactive `claude` run), so you can freely `npm install -g` or
`apk add` more coding-agent CLIs without rebuilding the image. Has its own Basic Auth
challenge (`ttyd -c`) as defense-in-depth on top of the proxy's, using the same
credentials.

**Why this exists:** some CLI OAuth flows (e.g. `claude setup-token`) print a code that
must be pasted back into the *same still-running terminal* to complete a token exchange --
that can't be done via a one-shot `railway run`/exec, only a real persistent PTY session.
Use `/terminal` for that instead of generating a token elsewhere and copying it in as an
env var (the exchange has to happen where the flow is running).

## Deploy on Railway

1. New Service -> Deploy from GitHub Repo -> `sphinxcode/open-design-railway`.
2. Set env vars (see `.env.example`): `OD_API_TOKEN`, `OD_PROXY_USER`, `OD_PROXY_PASS`.
3. Add a volume mounted at `/app/.od` (daemon's persistent data dir -- skills, plugins,
   sqlite db, `HOME` for the daemon process, imported-project references via
   `metadata.baseDir`).
4. Generate a domain targeting port `7456` (Settings -> Networking) -- that's the proxy,
   not the daemon.
5. Open `https://<your-domain>/terminal`, log in (Basic Auth prompts twice: proxy, then
   ttyd), and run `claude setup-token` (or `claude login`) there directly -- paste the
   OAuth code back into that same terminal when prompted, not anywhere else.
6. In the Open Design web UI, click Rescan under Local coding agent -- `claude` should
   show detected and authenticated.

## Notes

- Idle footprint is tiny per upstream (~20-30MB observed) -- this does not need a big
  Railway plan.
- To pin a specific upstream version instead of `main`, edit the `git clone` line to
  add `--branch <tag>`.
- To add another coding agent CLI (Codex, Cursor Agent, Gemini CLI, etc.), either extend
  the Dockerfile's `npm install -g` line, or just install it from `/terminal` directly.
