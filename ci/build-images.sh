#!/bin/sh
# Builds every <type>/Dockerfile on the shared buildkitd (IMM-3090). POSIX sh:
# the moby/buildkit step image has no bash.
#
#   MODE=push   REGISTRY=<host:port> ci/build-images.sh   (push to main)
#   MODE=check                       ci/build-images.sh   (unused by CI now; PR builds run on GitHub Actions)
#
# push: pushes huddle-go-harness-<type>:<commit sha> and :main in one build
# (one digest), prints "pushed <image>@<digest>" from buildkit's metadata
# and writes digests.txt as type=digest lines. check: builds with push=false.
# One failing type does not stop the others; the exit status is 1 if any
# failed. BUILDCTL, BUILDKIT_HOST and CI_COMMIT_SHA come from the step.
set -eu
cd "$(dirname "$0")/.."
MODE=${MODE:?set MODE to push or check}
BUILDCTL=${BUILDCTL:-buildctl}
BUILDKIT_HOST=${BUILDKIT_HOST:-tcp://buildkitd.buildkit.svc.cluster.local:1234}
META=$(mktemp)
if [ "$MODE" = push ]; then
  case "${REGISTRY:-}" in
    ""|unset) echo "build-images: REGISTRY is empty or the placeholder unset: set repo secret huddle_go_registry, push events only" >&2; exit 1 ;;
  esac
  : "${CI_COMMIT_SHA:?}"
fi
: > digests.txt

# build_one <type>: returns 1 on any failure. `if !` switches set -e off in
# the function, so every command checks itself.
build_one() {
  if [ "$MODE" = push ]; then
    REPO="${REGISTRY}/huddle-go-harness-$1"
    OUT="type=image,\"name=${REPO}:${CI_COMMIT_SHA},${REPO}:main\",push=true,registry.insecure=true"
  else
    OUT="type=image,name=huddle-go-harness-$1:check,push=false"
  fi
  : > "$META"
  "$BUILDCTL" --addr "$BUILDKIT_HOST" build \
    --frontend dockerfile.v0 \
    --local context="$1" \
    --local dockerfile="$1" \
    --output "$OUT" \
    --metadata-file "$META" || return 1
  DIGEST=$(sed -n 's/.*"containerimage.digest": *"\(sha256:[0-9a-f]*\)".*/\1/p' "$META")
  printf '%s' "$DIGEST" | grep -Eq '^sha256:[0-9a-f]{64}$' || { echo "build-images: $1: no valid digest ($DIGEST)" >&2; return 1; }
  if [ "$MODE" = push ]; then
    echo "pushed ${REPO}@${DIGEST}"
    echo "$1=${DIGEST}" >> digests.txt
  else
    echo "built huddle-go-harness-$1 (not pushed) ${DIGEST}"
  fi
}

FAILED=""
for DF in */Dockerfile; do
  [ -f "$DF" ] || continue
  TYPE=${DF%/Dockerfile}
  if ! printf '%s' "$TYPE" | grep -Eq '^[a-z0-9]+(-[a-z0-9]+)*$'; then
    echo "build-images: $TYPE is not a lowercase type name, skipped" >&2
    continue
  fi
  if ! build_one "$TYPE"; then
    echo "build-images: $TYPE: build failed" >&2
    FAILED="${FAILED:+$FAILED }$TYPE"
  fi
done
if [ -n "$FAILED" ]; then
  echo "build-images: failed types: $FAILED" >&2
  exit 1
fi
