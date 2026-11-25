FROM node:22-bookworm-slim

ENV LANG=C.UTF-8 \
    PLAYWRIGHT_BROWSERS_PATH=/ms-playwright \
    NODE_PATH=/usr/local/lib/node_modules \
    DISABLE_AUTOUPDATER=1

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl git openssh-client jq tmux ripgrep less nano procps \
      ffmpeg python3 python3-pip python3-venv \
 && npm install -g @anthropic-ai/claude-code playwright \
 && npx playwright install --with-deps chromium \
 && chmod -R a+rX /ms-playwright \
 && rm -rf /var/lib/apt/lists/*

# docker CLI only; it talks to the restricted socket-proxy via DOCKER_HOST
COPY --from=docker:cli /usr/local/bin/docker /usr/local/bin/docker

USER node
WORKDIR /home/haziq/repo
