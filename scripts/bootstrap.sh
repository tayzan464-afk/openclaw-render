#!/bin/sh
# Entrypoint wrapper for OpenClaw on Render.
#
# Runs as root (PID-1 child of tini). On every boot it:
#   1. Derives the Gateway listener port from Render's injected $PORT.
#      Render routes traffic only to $PORT, so a fixed port never goes live.
#   2. Runs non-interactive onboarding exactly once, when no config exists
#      yet, so a fresh disk comes up without a human at a TTY.
#   3. execs the upstream entrypoint with the original args.
#
# The upstream entrypoint still performs its own user drop and startup.

set -eu

STATE_DIR="${OPENCLAW_STATE_DIR:-/app/.openclaw}"
export OPENCLAW_STATE_DIR="${STATE_DIR}"

# --- 1. Port ---------------------------------------------------------------
# Render injects PORT. Honor an explicit OPENCLAW_GATEWAY_PORT if one was set.
if [ -z "${OPENCLAW_GATEWAY_PORT:-}" ] && [ -n "${PORT:-}" ]; then
  export OPENCLAW_GATEWAY_PORT="${PORT}"
  echo "[render-tools] OPENCLAW_GATEWAY_PORT=${OPENCLAW_GATEWAY_PORT} (from PORT)"
fi
export OPENCLAW_GATEWAY_HOST="${OPENCLAW_GATEWAY_HOST:-0.0.0.0}"

mkdir -p "${STATE_DIR}"
chown -R node:node "${STATE_DIR}" 2>/dev/null || echo "[render-tools] warning: chown ${STATE_DIR} failed" >&2

# --- 2. First-boot onboarding ---------------------------------------------
CONFIG="${STATE_DIR}/openclaw.json"
if [ ! -f "${CONFIG}" ]; then
  if [ "${OPENCLAW_SKIP_ONBOARD:-0}" = "1" ]; then
    echo "[render-tools] no config and OPENCLAW_SKIP_ONBOARD=1; starting unconfigured" >&2
  else
    echo "[render-tools] first boot: running non-interactive onboarding"
    # Never fail the boot on onboarding: the Gateway still starts and the
    # operator can finish setup from the Control UI.
    if ! gosu node node /app/openclaw.mjs onboard \
        --non-interactive --accept-risk --skip-health \
        --mode local \
        --auth-choice "${OPENCLAW_AUTH_CHOICE:-skip}" \
        --gateway-auth token \
        --gateway-token-ref-env OPENCLAW_GATEWAY_TOKEN \
        --skip-channels \
        --no-install-daemon; then
      echo "[render-tools] warning: onboarding failed; starting with defaults" >&2
    fi
  fi
else
  echo "[render-tools] config present at ${CONFIG}; skipping onboarding"
fi

# Bind LAN so the platform load balancer can reach the listener.
if [ -f "${CONFIG}" ]; then
  if ! gosu node node /app/openclaw.mjs config set --batch-json \
    '[{"path":"gateway.mode","value":"local"},{"path":"gateway.bind","value":"lan"}]' >/dev/null 2>&1; then
    echo "[render-tools] warning: could not apply gateway bind=lan" >&2
  fi
fi

# --- 3. Hand off ----------------------------------------------------------
exec tini -s -- node /app/docker-entrypoint.mjs "$@"
