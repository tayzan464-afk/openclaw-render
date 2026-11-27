# OpenClaw Gateway on Render

Deploys the official OpenClaw Gateway image (`openclaw/openclaw`) as a single
Render Docker web service.

## How it works

`scripts/bootstrap.sh` wraps the upstream entrypoint and:

1. **Derives the listener port from Render's `$PORT`.** Render routes traffic
   only to that port. A hardcoded `OPENCLAW_GATEWAY_PORT` overrides this and
   the deploy fails with `No open ports detected`.
2. **Runs non-interactive onboarding once**, when no config exists on the disk.
3. **Execs the image's own entrypoint**, so upstream user-drop and startup
   logic still applies.

## State

Configuration, sessions, and logs live on the persistent disk mounted at
`/app/.openclaw` (`OPENCLAW_STATE_DIR`), so they survive redeploys.

## Port

Never set `OPENCLAW_GATEWAY_PORT` as a literal env var. Leave it unset and let
the bootstrap follow `$PORT`.

## Health

`/healthz` is the liveness endpoint and is used as the Render health check.

## Upgrading

Bump `OPENCLAW_IMAGE` in the `Dockerfile` to a pinned release tag and redeploy.
