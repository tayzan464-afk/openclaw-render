# OpenClaw Gateway on Render.
#
# Uses the official pre-built image (GHCR primary, Docker Hub mirror) and adds
# a bootstrap wrapper that:
#   1. Derives the listener port from Render's injected $PORT.
#   2. Runs non-interactive onboarding once, if no config exists yet.
#   3. execs the image's own entrypoint so all upstream logic still applies.
#
# Pin the tag for reproducible deploys. Bump to upgrade.

ARG OPENCLAW_IMAGE=openclaw/openclaw:latest
FROM ${OPENCLAW_IMAGE}

USER root

COPY --chown=root:root scripts/bootstrap.sh /opt/render-tools/bootstrap.sh
RUN chmod 0755 /opt/render-tools/bootstrap.sh

ENV OPENCLAW_GATEWAY_HOST=0.0.0.0

ENTRYPOINT ["/usr/bin/tini", "-g", "--", "/opt/render-tools/bootstrap.sh"]
CMD ["gateway", "run"]
