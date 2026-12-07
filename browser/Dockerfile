# Browser sandbox: a toolbox image (Debian bookworm) with Playwright (Node and Python
# bindings), Chromium with its system libraries, Noto fonts (CJK and emoji),
# the basics (git, curl, jq, Python with uv), and the `browse` CLI that an
# agent uses to read web pages the way a person would.
#
#   ./build.sh browser
#
# Keeps the toolbox contract in README.md. Out of scope on purpose:
# stealth plugins, fingerprint spoofing and CAPTCHA solving.
# Toolbox base: what the stock harness image used to provide (docs: README.md).
# The harness itself is not here; it is injected at launch.
# The digest pins the multi-arch index of debian:bookworm-slim
# as of 2026-12-07 (the stock harness is node:22.23.4-bookworm-slim, on Debian
# bookworm). Bump it deliberately.
FROM debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e

USER root
RUN groupadd --gid 10001 harness \
 && useradd --uid 10001 --gid 10001 --no-create-home --shell /usr/sbin/nologin harness \
 && mkdir -p /sessions/home /workspace \
 && chown -R 10001:10001 /sessions /workspace
ENV HOME=/sessions/home

# Node 22 (with npm and corepack) from the official image, the same one the
# stock harness ran on; the tools below need it.
# Only node, npm and corepack: copying all of /usr/local would also bring the
# yarn/yarnpkg symlinks (targets in /opt/yarn-*, not copied), which dangle and
# make `corepack enable` fail. The bin links are recreated as the node image has them.
COPY --from=node:22.23.4-bookworm-slim@sha256:5ec23b7c622b00547753bc6ffd78085dd868a68aeb41c8e0a1418f033e13d96d /usr/local/bin/node /usr/local/bin/node
COPY --from=node:22.23.4-bookworm-slim@sha256:5ec23b7c622b00547753bc6ffd78085dd868a68aeb41c8e0a1418f033e13d96d /usr/local/lib/node_modules /usr/local/lib/node_modules
COPY --from=node:22.23.4-bookworm-slim@sha256:5ec23b7c622b00547753bc6ffd78085dd868a68aeb41c8e0a1418f033e13d96d /usr/local/include/node /usr/local/include/node
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
 && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
 && ln -s ../lib/node_modules/corepack/dist/corepack.js /usr/local/bin/corepack \
 && ln -s node /usr/local/bin/nodejs
ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl wget git jq ripgrep tree file less procps unzip xz-utils \
      python3 python3-venv \
      fonts-noto-core fonts-noto-cjk fonts-noto-color-emoji \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /tmp/dl

ARG UV_VERSION=0.13.9
RUN curl -fsSLO "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-x86_64-unknown-linux-gnu.tar.gz" \
 && curl -fsSLO "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-x86_64-unknown-linux-gnu.tar.gz.sha256" \
 && sha256sum -c uv-x86_64-unknown-linux-gnu.tar.gz.sha256 \
 && tar -xzf uv-*.tar.gz && install -m 0755 uv-x86_64-unknown-linux-gnu/uv uv-x86_64-unknown-linux-gnu/uvx /usr/local/bin/ \
 && rm -rf /tmp/dl/*

# The Chromium revision is fixed by the Playwright version: 1.65.1 downloads
# the one it was tested with. Bump both bindings together. Browsers live in
# /opt/ms-playwright, world-readable, so uid 10001 can run them under a
# read-only root.
ARG PLAYWRIGHT_VERSION=1.65.1
ENV PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright

# The browse CLI (Node, playwright-core over CDP) with its pinned dependency.
COPY huddle-browser/ /opt/huddle-browser/
RUN cd /opt/huddle-browser \
 && npm install --no-fund --no-audit --omit=dev "playwright@${PLAYWRIGHT_VERSION}" \
 && npx playwright install-deps chromium \
 && npx playwright install --no-shell chromium \
 && npm cache clean --force \
 && ln -s /opt/huddle-browser/browse /usr/local/bin/browse \
 && rm -rf /var/lib/apt/lists/* /root/.cache /tmp/*

# Python bindings for scripts that want them; same version, same browsers.
RUN uv venv /opt/browser-venv \
 && VIRTUAL_ENV=/opt/browser-venv uv pip install --no-cache "playwright==${PLAYWRIGHT_VERSION}" \
 && chmod -R a+rX /opt/browser-venv /opt/ms-playwright /opt/huddle-browser

COPY smoke/ /opt/huddle-browser/smoke/
# /opt/huddle-browser/browse is the one path the prompt-free permission rules
# match (a PATH lookup could be shadowed by a planted browse in the writable
# /sessions/home/.local/bin). Root-owned, not writable by uid 10001.
RUN chown -R root:root /opt/huddle-browser \
 && chmod -R go-w /opt/huddle-browser \
 && chmod 0755 /opt/huddle-browser /opt/huddle-browser/browse /opt/huddle-browser/smoke/smoke.sh

ENV PATH=/opt/browser-venv/bin:/sessions/home/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# Smoke check at build time: tools run, then the browse CLI against a local
# fixture (no network, no model). Run it again in the built image as uid 10001
# with a read-only root (see docs in smoke.sh).
RUN git --version && python3 --version && uv --version && node --version && npm --version && corepack --version \
 && python3 -c 'import playwright' \
 && fc-list | grep -qi 'noto sans cjk' && fc-list | grep -qi 'noto color emoji' \
 && HOME=/tmp/smoke-home /opt/huddle-browser/smoke/smoke.sh \
 && rm -rf /tmp/smoke-home /tmp/*

WORKDIR /workspace
USER 10001:10001
