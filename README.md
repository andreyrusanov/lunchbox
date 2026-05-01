# lunchbox

A persistent Ubuntu container preloaded with **Claude Code** and **OpenAI
Codex**, plus dedicated **Postgres** and **Redis** services on a private
network. Built per-host so the container's `developer` user matches your
host UID/GID — bind-mounted files have correct ownership in both directions.

Designed to be cloned, tweaked, and used as a reproducible workstation
environment. Everything per-user lives under `config/` and is git-ignored.

## What's inside

- **Lunchbox** (Ubuntu 24.04): Claude Code (`claude`), OpenAI Codex
  (`codex`), Node 20, Go 1.26, Python 3, zsh, git/git-lfs, build tools,
  common CLI utilities (`vim`, `tmux`, `jq`, `ripgrep`, `fd`, `fzf`, …),
  `psql`, `redis-cli`, sudo NOPASSWD.
- **Postgres 17** and **Redis 7** containers on a private bridge network,
  reachable as `postgres:5432` / `redis:6379` from inside the lunchbox and
  bound to `127.0.0.1` on the host for debug.
- `~/.claude/` and `~/.gitconfig` bind-mounted from `config/` on the host
  so you can edit them with your normal editor.

## Setup

Clone wherever you like — the snippet below uses a `LUNCHBOX_DIR` shell
var so the path is set in one place. Substitute your real clone path in
the export.

```bash
git clone <this-repo>
cd <clone-dir>

# Add to ~/.zshrc (or your preferred rc file). Two things to set:
#   LUNCHBOX_DIR     - absolute path to where you cloned this repo
#   LUNCHBOX_PROJECT - the host tree to mount at /workspace
export LUNCHBOX_DIR="/absolute/path/to/your/clone"
export LUNCHBOX_PROJECT="$HOME/Projects"

alias lb='"$LUNCHBOX_DIR"/lunchbox start'
alias lbsh='"$LUNCHBOX_DIR"/lunchbox shell'
alias lbstop='"$LUNCHBOX_DIR"/lunchbox stop'
alias lbstatus='"$LUNCHBOX_DIR"/lunchbox status'

# First run: builds the image, pulls postgres/redis, starts the stack,
# drops into zsh. Creates an empty config/.gitconfig on the way.
lb

# Edit your git identity on the host (the file lives at config/.gitconfig)
# and authenticate the AI CLIs inside the container — credentials persist
# in config/.claude/ via the bind mount, and codex stores its own state
# under $HOME (the lunchbox-home volume).
claude login
codex login
```

After the first build, `lb` is near-instant.

## What's NOT included

The repo ships only the build and management tooling. The entire `config/`
folder is git-ignored — anything per-user is yours to provide:

- **Git identity** — `config/.gitconfig` is created empty on first `lb`.
  Fill in `[user] name`/`email` yourself, or write the file before the first
  run and the script will leave it alone.
- **Claude / Codex credentials** — `config/.claude/` starts empty. Run
  `claude login` and `codex login` inside the container once; settings,
  plugins, and credentials persist (Claude under `config/.claude/` via the
  bind mount, Codex under `$HOME` on the `lunchbox-home` volume).
- **SSH keys** — not mounted by default. Run with `LUNCHBOX_SHARE_SSH=1 lb`
  to mount host `~/.ssh` into the container read-only.
- **Project files** — point `LUNCHBOX_PROJECT` at whichever host directory
  you want available at `/workspace`. Defaults to `$HOME/Projects`.
- **`LICENSE`** — none. Add one (MIT / Apache-2.0) before publishing a fork.

## Commands

| Command | What it does |
|---|---|
| `lunchbox start` (`lb`) | Bring stack up + open a shell. Idempotent. |
| `lunchbox shell` (`lbsh`) | Same as `start`. Handy for a second tab. |
| `lunchbox stop` (`lbstop`) | Stop everything. Containers/volumes preserved. |
| `lunchbox status` (`lbstatus`) | `compose ps` + port summary. |
| `lunchbox run <cmd>` | Run an arbitrary command inside the lunchbox. |
| `lunchbox psql [args]` | psql against the lunchbox postgres. |
| `lunchbox redis-cli [args]` | redis-cli against the lunchbox redis. |
| `lunchbox rebuild` | Rebuild image, recreate **only** the lunchbox container. Postgres/Redis untouched. Volumes preserved. |
| `lunchbox destroy` | Remove all containers. Volumes preserved. |
| `lunchbox nuke` | Remove containers AND every volume. Destructive — asks first. |
| `lunchbox logs [svc]` | Tail logs for the stack or one service. |

`lunchbox help` for the full list.

## Connecting to services

**Inside the lunchbox** — pre-wired via env vars:

```bash
psql                       # PGHOST/PGUSER/PGPASSWORD/PGDATABASE preset
redis-cli -h redis         # or use the alias `rcli`
echo "$DATABASE_URL"       # postgres://developer:developer@postgres:5432/developer
echo "$REDIS_URL"          # redis://redis:6379
```

**From the host** (debug, GUI clients) — bound to `127.0.0.1` only:

```bash
psql -h localhost -p 55432 -U developer developer       # password: developer
redis-cli -p 56379
```

Override host ports with `POSTGRES_HOST_PORT` / `REDIS_HOST_PORT` if you
have collisions.

## Persistence

| What | Where | Survives `nuke` |
|---|---|:-:|
| Lunchbox `$HOME` (history, npm/go/pip globals, `codex` state) | volume `lunchbox-home` | no |
| `~/.claude/` and `~/.gitconfig` | bind mount → `config/` on host | yes |
| Postgres data | volume `${LUNCHBOX_NAME}-postgres-data` | no |
| Redis AOF | volume `${LUNCHBOX_NAME}-redis-data` | no |
| `/workspace` files | bind mount → `$LUNCHBOX_PROJECT` on host | yes |

To persist across rebuilds, install into `$HOME` (`pipx`, `~/.local/bin`,
`go install`, the per-user npm prefix) or bake it into the `Dockerfile`.

## Configuration

Set these env vars before invoking `lunchbox` (or the alias):

| Var | Default | Purpose |
|---|---|---|
| `LUNCHBOX_PROJECT` | `$HOME/Projects` | Host dir bind-mounted at `/workspace`. |
| `LUNCHBOX_NAME` | `lunchbox` | Compose project + container name. |
| `LUNCHBOX_TZ` | `Europe/Kyiv` | IANA timezone. |
| `LUNCHBOX_SHARE_SSH` | `0` | `1` mounts host `~/.ssh` read-only. |
| `POSTGRES_USER` / `POSTGRES_PASSWORD` / `POSTGRES_DB` | `developer` | DB credentials (baked into the volume on first init). |
| `POSTGRES_HOST_PORT` | `55432` | Host port → `postgres:5432`. |
| `REDIS_HOST_PORT` | `56379` | Host port → `redis:6379`. |

Postgres credentials are baked on **first** `lb` — changing
`POSTGRES_PASSWORD` later won't update an existing database. Reset with
`lunchbox nuke` or `docker volume rm <name>-postgres-data`.

## Troubleshooting

- **Port already in use** — set `POSTGRES_HOST_PORT` / `REDIS_HOST_PORT`
  to free ports, then `lunchbox restart`.
- **Go version not yet released** — bump `ARG GO_VERSION=` in `Dockerfile`,
  then `lunchbox rebuild`.
- **Postgres password change ignored** — wipe with
  `docker volume rm <name>-postgres-data` (or `lunchbox nuke`), then `lb`.
- **`config/.gitconfig` shows up as a directory in the container** — Docker
  created it because the file didn't exist when compose started. The
  `lunchbox` script ensures the file exists first; if you bypassed it,
  `rm -rf config/.gitconfig && lb` to recover.
- **Wipe everything** — `lunchbox nuke` (asks first).
