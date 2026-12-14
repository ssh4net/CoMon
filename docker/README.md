# Docker cross-builds for CoMon

Scripts to build CoMon's release binaries for **Windows**, **Linux** and
**macOS** from a Linux build host without installing any build dependencies
on the host - everything lives inside Docker images.

Build scenario: the repository is cloned on the build server (for example
in `~/comon`), then one of the build scripts is run from the repository
root there.

## Artifacts

| Build script (run on the build server) | Dockerfile | Target triple(s) | Output |
|---|---|---|---|
| `build-windows.sh` | `Dockerfile.windows` | `x86_64-pc-windows-gnu` | `target/x86_64-pc-windows-gnu/release/comon.exe` |
| `build-linux.sh` | `Dockerfile.linux` | `x86_64-unknown-linux-musl` | `target/x86_64-unknown-linux-musl/release/comon` (static) |
| `build-macos.sh` | `Dockerfile.macos` | `x86_64-apple-darwin`, `aarch64-apple-darwin` | `target/<triple>/release/comon` (unsigned Mach-O) |

## How it works

```
Build server (repository cloned, e.g. ~/comon)
-----------------------------------------------
cd <repo>
docker/build-{windows,linux,macos}.sh
  |-- docker build (Dockerfile.*)   # toolchain image, cached
  |-- docker run --rm               # repo bind-mounted at /src
  |     -> cargo [zig]build --release --target <triple>
  |     -> install final executable into /src/target/<triple>/release/
  `-- target/<triple>/release/comon[...]   # the only file left in the repo
```

Only Docker is required on the build server. Each script builds its
toolchain image on first use (cached afterwards) and compiles inside a
throwaway container: the cargo registry, downloads and all intermediates
live under /tmp inside the container and are discarded when it exits. The
only thing written back into the repository is the final executable in
`target/<triple>/release/`.

- **Windows** (`Dockerfile.windows`): `rust:1.88-bookworm` + MinGW-w64
  cross toolchain - needed for the bundled SQLite (`rusqlite`) and as the
  final linker.
- **Linux** (`Dockerfile.linux`): `rust:1.88-bookworm` + `musl-tools`. The
  musl target yields a fully static binary (the repo's portable-release
  convention, cf. `scripts/package-prebuilt.sh --musl`); it runs directly on
  any x86_64 Linux, including the WSL2 build host.
- **macOS** (`Dockerfile.macos`): `rust:1.88-bookworm` + zig 0.15.1 +
  `cargo-zigbuild` + the MacOSX 11.3 SDK (`SDKROOT`). `zig cc`
  cross-compiles the bundled SQLite and links the darwin binaries;
  `MACOSX_DEPLOYMENT_TARGET=11.0` keeps them broadly compatible. Both Apple
  architectures are built by default.

## Usage

On the build server, from the repository root:

```bash
# Windows:
bash docker/build-windows.sh

# Linux (static musl):
bash docker/build-linux.sh

# macOS (Intel + Apple Silicon):
bash docker/build-macos.sh
```

Binaries land in `target/<triple>/release/` inside the checkout.

## Verification

- **Windows**: `file` must report `PE32+ executable (console) x86-64 ...
  for MS Windows`.
- **Linux**: `file` must report `ELF 64-bit ... statically linked`; launch
  smoke test on the build host:
  `./target/x86_64-unknown-linux-musl/release/comon --help`.
- **macOS**: static check only (no emulator): `file` must report
  `Mach-O 64-bit executable x86_64` / `Mach-O 64-bit executable arm64`.
  The binaries are **unsigned**: on a Mac, clear the quarantine attribute
  if downloaded via a browser (`xattr -d com.apple.quarantine comon`) or
  re-sign ad-hoc (`codesign --sign - comon`).

## Notes

- Rust is pinned to the minimum declared in `Cargo.toml`
  (`rust-version = "1.88"`); override with `RUST_IMAGE=...` if a dependency
  ever needs a newer toolchain.
- Builds are fully self-cleaning: no cargo cache, object files or other
  state are left on the host (containers run with `--rm`), so every build
  downloads dependencies and compiles from scratch inside the container.
  Only the toolchain images themselves persist (Docker-managed).
- A single universal macOS binary instead of two per-arch ones:
  `TARGETS=universal2-apple-darwin bash docker/build-macos.sh` (zigbuild
  merges both architectures; output lands in
  `target/universal2-apple-darwin/release/comon`).
