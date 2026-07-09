# open-design-railway

Railway deploy config for [nexu-io/open-design](https://github.com/nexu-io/open-design) — extends the
official `ghcr.io/nexu-io/od:latest` image with the Claude Code CLI installed, so the daemon can spawn
it as a coding agent (per `docs/agent-adapters.md` upstream: the daemon `spawn()`s the agent CLI as a
local child process — there is no remote/network bridge as of this writing).

## Deploy on Railway

1. New Service -> Deploy from GitHub Repo -> `sphinxcode/open-design-railway`.
2. Set env vars (see `.env.example`): `OD_API_TOKEN` at minimum.
3. Add a volume mounted at `/app/.od` (daemon's persistent data dir — skills, plugins, sqlite db,
   imported-project references via `metadata.baseDir`).
4. Generate a domain targeting port `7456` (Settings -> Networking).
5. Once deployed, open the Railway web terminal for this service and run `claude login` to
   authenticate the Claude Code CLI baked into the image (this is a separate login from any other
   Claude Code session — same account, different device).

## Notes

- Idle footprint is tiny (~20-30MB observed upstream) — this does not need a big Railway plan.
- `OD_BIND_HOST=0.0.0.0` and `OD_PORT=7456` are already set as defaults in the upstream image.
- To add another coding agent CLI (Codex, Cursor Agent, etc.), extend the `Dockerfile` the same way.
