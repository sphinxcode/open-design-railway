# open-design-railway

Railway deploy config for [nexu-io/open-design](https://github.com/nexu-io/open-design).

**Builds from source**, not from `ghcr.io/nexu-io/od:latest` -- that package returns 403
(private) even though the repo is public. The Dockerfile `git clone`s upstream `main` at
build time and runs their own multi-stage build, on Railway's builder.

Adds the Claude Code CLI on top -- the daemon `spawn()`s this CLI as a local child process
to actually run design skills (there's no remote/network execution bridge upstream as of
this writing, per their `docs/agent-adapters.md`).

Runs as root, single-user. Upstream's image drops to a non-root `open-design` user, but
that's a multi-tenant-hardening default that doesn't apply to a single-tenant service
already gated behind `OD_API_TOKEN` -- and it caused two real bugs here: the freshly
mounted Railway volume comes back root-owned (EACCES for the non-root user), and
`claude login` run via Railway's web terminal (root) landed in a different `$HOME` than
the daemon's non-root spawned process could see, so agent detection silently found
nothing. Running single-user as root removes both failure modes.

## Deploy on Railway

1. New Service -> Deploy from GitHub Repo -> `sphinxcode/open-design-railway`.
2. Set env vars (see `.env.example`): `OD_API_TOKEN` at minimum.
3. Add a volume mounted at `/app/.od` (daemon's persistent data dir -- skills, plugins,
   sqlite db, `HOME` for the baked-in CLI's auth, imported-project references via
   `metadata.baseDir`).
4. Generate a domain targeting port `7456` (Settings -> Networking).
5. Once deployed, open the Railway web terminal for this service and run `claude login`
   to authenticate the Claude Code CLI (a separate login from any other Claude Code
   session -- same account, different device). It persists across restarts since `$HOME`
   lives on the mounted volume.
6. In the Open Design web UI, click Rescan under Local coding agent -- `claude` should
   now be detected and authenticated.

## Notes

- Idle footprint is tiny per upstream (~20-30MB observed) -- this does not need a big
  Railway plan.
- To pin a specific upstream version instead of `main`, edit the `git clone` line to
  add `--branch <tag>`.
- To add another coding agent CLI (Codex, Cursor Agent, etc.), extend the Dockerfile's
  `npm install -g` line the same way.
