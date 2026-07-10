# open-design-railway

Railway deploy config for [nexu-io/open-design](https://github.com/nexu-io/open-design).

**Builds from source**, not from `ghcr.io/nexu-io/od:latest` -- that package returns 403
(private) even though the repo is public. The Dockerfile `git clone`s upstream `main` at
build time and runs their own multi-stage build, on Railway's builder.

Adds the Claude Code CLI on top -- the daemon `spawn()`s this CLI as a local child process
to actually run design skills (there's no remote/network execution bridge upstream as of
this writing, per their `docs/agent-adapters.md`).

Runs as root, single-user. Upstream's image drops to a non-root `open-design` user, but
that's a multi-tenant-hardening default that doesn't apply to a single-tenant service --
and it caused two real bugs here: the freshly mounted Railway volume comes back
root-owned (EACCES for the non-root user), and `claude login` run via Railway's web
terminal (root) landed in a different `$HOME` than the daemon's non-root spawned process
could see, so agent detection silently found nothing. Running single-user as root removes
both failure modes.

## Basic-Auth proxy (`proxy.js` / `start.sh`)

Upstream's own deploy docs say: "the web UI does not put that secret
[`Authorization: Bearer <OD_API_TOKEN>`] in browser requests" -- meaning you cannot open
the OD web UI directly over a public domain once `OD_API_TOKEN` is required, and their
recommended fix is a trusted reverse proxy in front that injects the header server-side.

`start.sh` runs two processes: the OD daemon (loopback-only, `127.0.0.1:7457`, no token
needed since loopback bypasses that guard entirely) and `proxy.js`, a small dependency-free
Node proxy that's the only thing actually bound to the public port (`::`, dual-stack --
Railway's healthcheck prober connects over IPv6). `proxy.js` gates every request with plain
HTTP Basic Auth (`OD_PROXY_USER` / `OD_PROXY_PASS`) except the open health/version probes,
so a browser gets a normal login prompt instead of ever needing the daemon's token.

## Deploy on Railway

1. New Service -> Deploy from GitHub Repo -> `sphinxcode/open-design-railway`.
2. Set env vars (see `.env.example`): `OD_API_TOKEN`, `OD_PROXY_USER`, `OD_PROXY_PASS`.
3. Add a volume mounted at `/app/.od` (daemon's persistent data dir -- skills, plugins,
   sqlite db, `HOME` for the baked-in CLI's auth, imported-project references via
   `metadata.baseDir`).
4. Generate a domain targeting port `7456` (Settings -> Networking) -- that's the proxy,
   not the daemon.
5. Claude Code auth: browser OAuth (`claude login`) cannot complete on a remote box (the
   callback always redirects to the browser's own `localhost`, never the container). Run
   `claude setup-token` on a machine with a real local browser instead, then set the
   result as `CLAUDE_CODE_OAUTH_TOKEN` here and restart.
6. In the Open Design web UI (behind the Basic Auth prompt now), click Rescan under
   Local coding agent -- `claude` should show detected and authenticated.

## Notes

- Idle footprint is tiny per upstream (~20-30MB observed) -- this does not need a big
  Railway plan.
- To pin a specific upstream version instead of `main`, edit the `git clone` line to
  add `--branch <tag>`.
- To add another coding agent CLI (Codex, Cursor Agent, etc.), extend the Dockerfile's
  `npm install -g` line the same way.
