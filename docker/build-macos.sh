#!/usr/bin/env bash
# Build CoMon for macOS inside Docker (Linux host, zig cross-toolchain).
#
# Runs on the Linux build server from the repository root (e.g. ~/comon):
#   bash docker/build-macos.sh
#
# Builds both Intel and Apple Silicon macOS binaries by default:
#   target/x86_64-apple-darwin/release/comon
#   target/aarch64-apple-darwin/release/comon
#
# The binaries are unsigned Mach-O executables; verify them on the build
# host with `file` (no emulator required). See docker/README.md for how to
# run them on a Mac. All build state (cargo registry, downloads,
# intermediates) stays inside the container and is discarded when it exits;
# only the final executables are copied back into the repository.
#
# Environment overrides:
#   RUST_IMAGE   base image for the toolchain (default: rust:1.88-bookworm)
#   IMAGE_TAG    tag for the toolchain image (default: comon-macos-cross:1.88)
#   TARGETS      space-separated rust target triples
#                (default: "x86_64-apple-darwin aarch64-apple-darwin";
#                 "universal2-apple-darwin" also works for a fat binary)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

RUST_IMAGE="${RUST_IMAGE:-rust:1.88-bookworm}"
IMAGE_TAG="${IMAGE_TAG:-comon-macos-cross:1.88}"
TARGETS="${TARGETS:-x86_64-apple-darwin aarch64-apple-darwin}"

echo "==> repo:      $REPO_DIR"
echo "==> rust base: $RUST_IMAGE"
echo "==> image tag: $IMAGE_TAG"
echo "==> targets:   $TARGETS"

echo "==> building toolchain image (zig + cargo-zigbuild + macOS SDK)"
docker build \
    --build-arg "RUST_IMAGE=$RUST_IMAGE" \
    -t "$IMAGE_TAG" \
    -f "$SCRIPT_DIR/Dockerfile.macos" \
    "$SCRIPT_DIR"

for target in $TARGETS; do
    echo "==> building $target inside container"
    # Run as the invoking user so the copied-out executable is owned by the
    # host user. cargo/zigbuild build into the container-local
    # CARGO_TARGET_DIR (/tmp/cargo-target, set in Dockerfile.macos) and the
    # zigbuild wrapper cache stays under /tmp; the final executable is
    # installed into the repo afterwards. Everything else is discarded with
    # --rm.
    docker run --rm \
        --user "$(id -u):$(id -g)" \
        -e CARGO_NET_RETRY=5 \
        -v "$REPO_DIR:/src" \
        -w /src \
        "$IMAGE_TAG" \
        bash -c "set -euo pipefail
cargo zigbuild --release --target '$target'
install -Dm755 '/tmp/cargo-target/$target/release/comon' '/src/target/$target/release/comon'"

    bin="$REPO_DIR/target/$target/release/comon"
    if [[ ! -f "$bin" ]]; then
        echo "ERROR: expected build output not found: $bin" >&2
        exit 1
    fi
    ls -lh "$bin"
    if command -v file >/dev/null 2>&1; then
        file "$bin"
    fi
done

echo "==> all macOS builds finished"