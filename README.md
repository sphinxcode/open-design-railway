# open-design-railway

Railway deploy config for [nexu-io/open-design](https://github.com/nexu-io/open-design).

**Builds from source**, not from `ghcr.io/nexu-io/od:latest` -- that package returns 403
(private) even though the repo is public. The Dockerfile `git clone`s upstream `main` at
build time and runs their own multi-stage build, on Railway's builder (not the dev VPS
this was authored on -- that box can't run Docker at all, see commit history / chat
context if you have it).

Adds the Claude Code CLI on top, installed as root before the image drops to the
non-root `open-design` user -- the daemon `spawn()`s this CLI as a local child process
to actually run design skills (there's no remote/network execution bridge upstream as
of this writing, per their `docs/agent-adapters.md`).

## Deploy on Railway

1. New Service -> Deploy from GitHub Repo -> `sphinxcode/open-design-railway`.
2. Set env vars (see `.env.example`): `OD_API_TOKEN` at minimum.
3. Add a volume mounted at `/app/.od` (daemon's persistent data dir -- skills, plugins,
   sqlite db, imported-project references via `metadata.baseDir`).
4. Generate a domain targeting port `7456` (Settings -> Networking).
5. Once deployed, open the Railway web terminal for this service and run `claude login`
   to authenticate the Claude Code CLI baked into the image (a separate login from any
   other Claude Code session -- same account, different device).

## Notes

- Idle footprint is tiny per upstream (~20-30MB observed) -- this does not need a big
  Railway plan.
- `OD_BIND_HOST=0.0.0.0` and `OD_PORT=7456` are already set as defaults in the image.
- To pin a specific upstream version instead of `main`, edit the `git clone` line to
  add `--branch <tag>`.
- To add another coding agent CLI (Codex, Cursor Agent, etc.), extend the Dockerfile's
  `npm install -g` line the same way.
