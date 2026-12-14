#!/usr/bin/env bash
# Build CoMon for Windows (x86_64-pc-windows-gnu) inside Docker.
#
# Runs on the Linux build server from the repository root (e.g. ~/comon):
#   bash docker/build-windows.sh
#
# Everything the build needs (Rust, mingw-w64, rust-std) lives inside the
# container image; the host only needs Docker. All build state (cargo
# registry, downloads, intermediates) stays inside the container and is
# discarded when it exits; only the final executable is copied back into the
# repository.
#
# Environment overrides:
#   RUST_IMAGE   base image for the toolchain (default: rust:1.88-bookworm)
#   IMAGE_TAG    tag for the cross-toolchain image (default: comon-win-cross:1.88)
#   TARGET       rust target triple (default: x86_64-pc-windows-gnu)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

RUST_IMAGE="${RUST_IMAGE:-rust:1.88-bookworm}"
IMAGE_TAG="${IMAGE_TAG:-comon-win-cross:1.88}"
TARGET="${TARGET:-x86_64-pc-windows-gnu}"

BIN_REL="target/$TARGET/release/comon.exe"
CONTAINER_BIN="/tmp/cargo-target/$TARGET/release/comon.exe"

echo "==> repo:      $REPO_DIR"
echo "==> rust base: $RUST_IMAGE"
echo "==> image tag: $IMAGE_TAG"
echo "==> target:    $TARGET"

echo "==> building cross-toolchain image"
docker build \
    --build-arg "RUST_IMAGE=$RUST_IMAGE" \
    -t "$IMAGE_TAG" \
    -f "$SCRIPT_DIR/Dockerfile.windows" \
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