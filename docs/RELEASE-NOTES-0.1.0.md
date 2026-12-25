# sawabona-sdk-ada 0.1.0

First public release of the Sawabona Ada SDK, as archives attached to this
GitHub release. It is not in the Alire index.

## Archives

| Target | Archive |
|---|---|
| Linux x86_64 (glibc) | `sawabona-sdk-ada-0.1.0-x86_64-unknown-linux-gnu.tar.gz` |
| Linux arm64 (glibc) | `sawabona-sdk-ada-0.1.0-aarch64-unknown-linux-gnu.tar.gz` |

`SHA256SUMS` lists the SHA-256 of each archive: `sha256sum -c SHA256SUMS --ignore-missing`.

Each archive is self-contained and has one top-level directory,
`sawabona-sdk-ada-0.1.0-<target>/`:

| Path | Content |
|---|---|
| `sawabona.gpr` | the GPR project a consumer `with`s; gprbuild compiles `src/` and links the libraries below |
| `src/` | this package's Ada sources: `sawabona.ads/.adb`, `sawabona_proof_ffi.ads/.adb` |
| `include/sawabona.h` | the C SDK's header |
| `include/sawabona_proof.h` | the proof kernel's header, byte for byte the one in the kernel release |
| `lib/libsawabona.a` | the C SDK 0.1.0, static library |
| `lib/libsawabona_proof_ffi.so`, `lib/libsawabona_proof_ffi.a` | the proof kernel, shared and static, as released |
| `lib/native-static-libs.txt` | the system libraries the static kernel needs |
| `examples/` | `sawabona_smoke.adb` and `smoke.gpr` |
| `LICENSE`, `NOTICE` | Apache-2.0; the NOTICE carries the C SDK's and ends with the kernel's |
| `README.md`, `RELEASE-NOTES.md`, `BUILD-INFO` | this SDK's README, these notes, the commits built |

The Ada sources are shipped, not compiled units: an `.ali` file is tied to one
GNAT version. The C SDK is bundled rather than required as a second download:
the Ada records mirror its structs field for field, checked against C SDK
0.1.0 (tag `v0.1.0` of kionowo/sawabona-sdk-c).

`sawabona.gpr` takes two scenario variables: `SAWABONA_KERNEL` (`shared`, the
default, with an rpath to the archive's `lib/`; or `static`) and
`SAWABONA_OBJ_DIR` (where the SDK's own objects go, default `obj/` in the
archive's directory).

Runtime and build dependencies taken from the system: libcurl, cJSON,
libsodium; GNAT and gprbuild to build.

## Proof kernel

The archives carry `sawabona-proof-ffi` 0.1.0, downloaded from the release
[`sawabona-proof-ffi-v0.1.0`](https://github.com/kionowo/sawabona/releases/tag/sawabona-proof-ffi-v0.1.0)
of kionowo/sawabona and checked against the `SHA256SUMS` pinned in this
repository (`third_party/sawabona-proof-ffi-0.1.0.SHA256SUMS`). Kernel ABI
generation 2, proof protocol version 1.

## Platforms

- Linux x86_64 and arm64, glibc: built and tested on Ubuntu 24.04 with its
  `gnat` and `gprbuild` packages. The kernel loads on glibc 2.28 and later; the
  C SDK's static library has not been tested against a glibc older than
  Ubuntu 24.04's.
- macOS and Windows: no archive in 0.1.0, because the C SDK under this package
  has none (macOS: its test suite needs GNU ld's `--wrap` and LeakSanitizer;
  Windows: it does not build with MSVC, using POSIX interfaces).

## Not in this release

Alire: no crate is published. Adding one (an `alire.toml` manifest and a pull
request to the community index) is a follow-up.

## Building from a checkout

`make` now fetches the released kernel by default (`scripts/fetch-ffi.sh`,
into `third_party/sawabona-proof-ffi/`) and builds the sibling C SDK against
it; `FFI_FROM=engine` keeps the cargo build from an engine checkout, and
`FFI_FROM=local` takes an archive already extracted at `FFI_PREFIX`. New
targets: `make ffi`, `make dist` (the release archive) and
`make consumer-smoke`.

## How it was built and checked

Built by `.github/workflows/release.yml` from the tag `v0.1.0`, with
kionowo/sawabona-sdk-c checked out at `v0.1.0`, on GitHub's `ubuntu-24.04` and
`ubuntu-24.04-arm` runners. On each target, before packing: `make check`
(consumer-link smoke, the test suites, the AddressSanitizer leak test, the
header check) and `make test-conformance`, with the conformance vectors and
the offline token KAT read from kionowo/sawabona at
`sawabona-proof-ffi-v0.1.0`. After packing, on a fresh runner of each target,
the archive is extracted in an empty, read-only directory and
`examples/smoke.gpr` is built with gprbuild and run twice (shared and static
kernel), checking the kernel's golden GPV proof
`433b67c2c12e1d10ec6851de975731af7b5dd74e525c2428257b0a9ef9ddad9e` and the
signed-entitlement known answer.
