#!/usr/bin/env bash
# Builds one toolbox image type from <type>/Dockerfile and pushes it to the
# local registry, then prints the digest-pinned reference to put in the image
# catalog (IMM-2481).
#
#   HUDDLE_REGISTRY=<host:port> ./build.sh <type>
#
# Needs docker with buildx. Builds run in a dedicated buildx builder
# (huddle-agent-images, created on first use from buildkitd.toml with
# ${HUDDLE_REGISTRY} filled in) with its own DNS and the plain-http registry,
# independent of docker's daemon.json. The harness is not part of the image.
set -euo pipefail
cd "$(dirname "$0")"
TYPE=${1:?usage: ./build.sh <type>}
[ -f "$TYPE/Dockerfile" ] || { echo "no $TYPE/Dockerfile"; exit 2; }
REG=${HUDDLE_REGISTRY:?set HUDDLE_REGISTRY to the registry host:port}
REPO=$REG/huddle-go-harness-$TYPE
TAG=$(date -u +%Y%m%d-%H%M%S)
BUILDER=huddle-agent-images
META=$(mktemp); CONF=$(mktemp); trap 'rm -f "$META" "$CONF"' EXIT
docker buildx inspect "$BUILDER" >/dev/null 2>&1 \
  || { sed "s|\${HUDDLE_REGISTRY}|$REG|g" buildkitd.toml > "$CONF" \
       && docker buildx create --name "$BUILDER" --driver docker-container --buildkitd-config "$CONF" >/dev/null; }
docker buildx build --builder "$BUILDER" --pull --push --provenance=false \
  -t "$REPO:$TAG" --metadata-file "$META" "$TYPE"
DIGEST=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["containerimage.digest"])' "$META")
REF=$REPO@$DIGEST
echo
echo "pushed $REPO:$TAG"
echo "catalog reference: $REF"
