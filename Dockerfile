# OpenClaw Gateway on Render.
#
# Uses the official pre-built image and adds a bootstrap wrapper that derives
# the listener port from Render's injected $PORT, runs non-interactive
# onboarding on first boot, and runs the gateway command directly.
#
# Pin the tag for reproducible deploys. Bump to upgrade.

ARG OPENCLAW_IMAGE=openclaw/openclaw:latest
FROM ${OPENCLAW_IMAGE}

# Stay as the image's own user; it already runs as `node` and ships no gosu.
COPY --chown=node:node scripts/bootstrap.sh /app/render-bootstrap.sh
RUN chmod 0755 /app/render-bootstrap.sh

ENV OPENCLAW_GATEWAY_HOST=0.0.0.0

ENTRYPOINT ["tini", "-s", "--", "/app/render-bootstrap.sh"]
CMD ["gateway", "run"]
