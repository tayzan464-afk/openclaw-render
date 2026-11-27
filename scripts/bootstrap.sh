#!/bin/sh
# Entrypoint wrapper for OpenClaw on Render.
#
# Runs as the image's default user (node) as the first process under tini.
# On every boot it:
#   1. Derives the Gateway listener port from Render's injected $PORT.
#      Render routes traffic only to $PORT, so a fixed port never goes live.
#   2. Runs non-interactive onboarding once, when no config exists yet.
#   3. Handles `gateway run` itself; any other command is passed straight
#      through to the upstream entrypoint unchanged.
#
# This image ships no `gosu`; it already runs as `node`, so no user drop is
# needed here and none is attempted.

set -eu

STATE_DIR="${OPENCLAW_STATE_DIR:-/app/.openclaw}"
export OPENCLAW_STATE_DIR="${STATE_DIR}"

# --- 1. Port ---------------------------------------------------------------
if [ -z "${OPENCLAW_GATEWAY_PORT:-}" ] && [ -n "${PORT:-}" ]; then
  export OPENCLAW_GATEWAY_PORT="${PORT}"
  echo "[render-tools] OPENCLAW_GATEWAY_PORT=${OPENCLAW_GATEWAY_PORT} (from PORT)"
fi
export OPENCLAW_GATEWAY_HOST="${OPENCLAW_GATEWAY_HOST:-0.0.0.0}"

# The external HTTPS origin the Control UI is served from. Required for the
# WebSocket origin check; bare origin, no path or trailing slash.
export OPENCLAW_PUBLIC_ORIGIN="${OPENCLAW_PUBLIC_ORIGIN:-https://openclaw-mw2a.onrender.com}"

mkdir -p "${STATE_DIR}" 2>/dev/null || true

# OpenClaw refuses a group/world-writable temp root, but Render mounts disks
# 0777. Tighten the state dir before the Gateway inspects it.
chmod 0700 "${STATE_DIR}" 2>/dev/null || echo "[render-tools] warning: could not chmod ${STATE_DIR}" >&2

# --- 2. First-boot onboarding ---------------------------------------------
CONFIG="${STATE_DIR}/openclaw.json"
if [ ! -f "${CONFIG}" ] && [ "${OPENCLAW_SKIP_ONBOARD:-0}" != "1" ]; then
  echo "[render-tools] first boot: running non-interactive onboarding"
  if ! node /app/openclaw.mjs onboard \
      --non-interactive --accept-risk --skip-health \
      --mode local \
      --auth-choice "${OPENCLAW_AUTH_CHOICE:-skip}" \
      --gateway-auth token \
      --gateway-token-ref-env OPENCLAW_GATEWAY_TOKEN \
      --skip-channels \
      --no-install-daemon; then
    echo "[render-tools] warning: onboarding failed; continuing with defaults" >&2
  fi
elif [ -f "${CONFIG}" ]; then
  echo "[render-tools] config present; skipping onboarding"
fi

# Bind LAN so the platform load balancer can reach the listener, and trust the
# load balancer's private source range so it can supply X-Forwarded-For.
#
# Render's edge proxies reach the instance from 10.0.0.0/8 addresses (observed
# 10.194.x, 10.195.x, 10.197.x, 10.199.x). Without this entry OpenClaw treats
# the forwarded headers as unattributable and rejects Gateway-authenticated
# routes with proxy_attribution_required.
#
# Auth stays "token" and no identity header is trusted, so this range can
# forward a client address; it cannot impersonate a user. Narrow this entry if
# your deployment's proxy range differs.
if [ -f "${CONFIG}" ]; then
  node /app/openclaw.mjs config set --batch-json \
    "[{\"path\":\"gateway.mode\",\"value\":\"local\"},{\"path\":\"gateway.bind\",\"value\":\"lan\"},{\"path\":\"gateway.trustedProxies\",\"value\":[\"10.0.0.0/8\"]},{\"path\":\"gateway.publicOrigin\",\"value\":\"${OPENCLAW_PUBLIC_ORIGIN}\"}]" \
    >/dev/null 2>&1 || echo "[render-tools] warning: could not apply gateway bind/proxy/origin settings" >&2
  # An explicit allowedOrigins list REPLACES the public-origin default. When the
  # Control UI is served from publicOrigin, the list must stay unset or the
  # WebSocket handshake fails with failureCause=origin-mismatch.
  node /app/openclaw.mjs config unset gateway.controlUi.allowedOrigins >/dev/null 2>&1 || true
fi

# --- 3. Run ---------------------------------------------------------------
# `gateway run` is the Render command. Run it directly rather than through the
# activation shim, which expects a different argument shape.
case "${1:-}" in
  gateway)
    shift
    if [ "${1:-}" = "run" ]; then
      shift
      echo "[render-tools] starting gateway run on ${OPENCLAW_GATEWAY_HOST}:${OPENCLAW_GATEWAY_PORT:-default}"
      exec node /app/openclaw.mjs gateway run "$@"
    fi
    ;;
esac

echo "[render-tools] delegating to upstream entrypoint: $*"
exec node /app/docker-entrypoint.mjs "$@"
