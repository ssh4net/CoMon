#!/usr/bin/env bash
# Build CoMon for Linux (x86_64-unknown-linux-musl, fully static) inside
# Docker.
#
# Runs on the Linux build server from the repository root (e.g. ~/comon):
#   bash docker/build-linux.sh
#
# Everything the build needs (Rust, musl-tools, rust-std) lives inside the
# container image; the host only needs Docker. The resulting binary runs
# directly on the host (static musl, no loader/libc version concerns). All
# build state (cargo registry, downloads, intermediates) stays inside the
# container and is discarded when it exits; only the final executable is
# copied back into the repository.
#
# Environment overrides:
#   RUST_IMAGE   base image for the toolchain (default: rust:1.88-bookworm)
#   IMAGE_TAG    tag for the toolchain image (default: comon-linux-cross:1.88)
#   TARGET       rust target triple (default: x86_64-unknown-linux-musl)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

RUST_IMAGE="${RUST_IMAGE:-rust:1.88-bookworm}"
IMAGE_TAG="${IMAGE_TAG:-comon-linux-cross:1.88}"
TARGET="${TARGET:-x86_64-unknown-linux-musl}"

BIN_REL="target/$TARGET/release/comon"
CONTAINER_BIN="/tmp/cargo-target/$TARGET/release/comon"

echo "==> repo:      $REPO_DIR"
echo "==> rust base: $RUST_IMAGE"
echo "==> image tag: $IMAGE_TAG"
echo "==> target:    $TARGET"

echo "==> building toolchain image"
docker build \
    --build-arg "RUST_IMAGE=$RUST_IMAGE" \
    -t "$IMAGE_TAG" \
    -f "$SCRIPT_DIR/Dockerfile.linux" \
    "$SCRIPT_DIR"

echo "==> building $TARGET inside container"
# Run as the invoking user so the copied-out executable is owned by the host
# user. The repo is mounted read-write at /src; cargo builds into the
# container-local CARGO_TARGET_DIR (/tmp/cargo-target, set in the Dockerfile)
# and the final executable is installed into the repo afterwards. Registry,
# downloads and all intermediates stay inside the container and are discarded
# with --rm.
docker run --rm \
    --user "$(id -u):$(id -g)" \
    -e CARGO_NET_RETRY=5 \
    -v "$REPO_DIR:/src" \
    -w /src \
    "$IMAGE_TAG" \
    bash -c "set -euo pipefail
cargo build --release --target '$TARGET'
install -Dm755 '$CONTAINER_BIN' '/src/$BIN_REL'"

if [[ ! -f "$REPO_DIR/$BIN_REL" ]]; then
    echo "ERROR: expected build output not found: $REPO_DIR/$BIN_REL" >&2
    exit 1
fi

echo "==> build finished"
ls -lh "$REPO_DIR/$BIN_REL"
if command -v file >/dev/null 2>&1; then
    file "$REPO_DIR/$BIN_REL"
fi