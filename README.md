# Sawabona Ada SDK

An Ada client for the [Sawabona](https://sawabona.dev) licensing platform.

It is a thin `Interfaces.C` facade over the [C SDK](https://github.com/kionowo/sawabona-sdk-c),
which binds the shared `sawabona-proof` kernel through its C ABI. Reusing the C
client keeps the proof + HTTP + cache logic single-sourced — the geometric proof
is byte-identical to every other SDK — while this package exposes Ada types
(`Unbounded_String`, vectors, exceptions).

## Install from the release archive

Each [GitHub release](https://github.com/kionowo/sawabona-sdk-ada/releases)
carries one archive per platform, `sawabona-sdk-ada-<version>-<target>.tar.gz`,
and a `SHA256SUMS` over all of them. An archive is self-contained: a GPR
project file, this package's Ada sources, **the C SDK it was checked against**
(header and static library), and the proof kernel's header with its shared and
static libraries (the
[`sawabona-proof-ffi`](https://github.com/kionowo/sawabona/releases/tag/sawabona-proof-ffi-v0.1.0)
release, as published). No separate C SDK download is needed: the Ada records
mirror the C SDK's structs field for field, so the package ships with the
version they were checked against. The Ada sources are compiled by your own
GNAT; nothing compiler-specific (`.ali`, `.o`) is shipped.

It needs GNAT and gprbuild, and three system libraries at build and run time:
libcurl, cJSON and libsodium. On Debian/Ubuntu:

```sh
sudo apt-get install gnat gprbuild libcurl4-openssl-dev libcjson-dev libsodium-dev
```

Download, check, extract:

```sh
V=0.1.0
T=x86_64-unknown-linux-gnu        # or aarch64-unknown-linux-gnu
curl -fLO https://github.com/kionowo/sawabona-sdk-ada/releases/download/v$V/sawabona-sdk-ada-$V-$T.tar.gz
curl -fLO https://github.com/kionowo/sawabona-sdk-ada/releases/download/v$V/SHA256SUMS
sha256sum -c SHA256SUMS --ignore-missing
tar -xzf sawabona-sdk-ada-$V-$T.tar.gz
SDK=$PWD/sawabona-sdk-ada-$V-$T
```

```
sawabona-sdk-ada-<version>-<target>/
  sawabona.gpr                       with "sawabona.gpr"; in your project
  src/sawabona.ads, .adb             this package
  src/sawabona_proof_ffi.ads, .adb   the raw proof entry point
  include/sawabona.h                 the C SDK's header
  include/sawabona_proof.h           the kernel's header
  lib/libsawabona.a                  the C SDK (static)
  lib/libsawabona_proof_ffi.so       the kernel, shared
  lib/libsawabona_proof_ffi.a        the kernel, static
  lib/native-static-libs.txt         system libraries the static kernel needs
  examples/                          sawabona_smoke.adb and smoke.gpr
  LICENSE  NOTICE  README.md  RELEASE-NOTES.md  BUILD-INFO
```

Build with gprbuild. In your project file:

```ada
with "sawabona.gpr";

project App is
   for Source_Dirs use ("src");
   for Object_Dir use "obj";
   for Main use ("app.adb");
end App;
```

```sh
export GPR_PROJECT_PATH=$SDK
gprbuild -p -P app.gpr
```

`sawabona.gpr` compiles the SDK's sources into `obj/` inside the extracted
directory; pass `-XSAWABONA_OBJ_DIR=<dir>` (or gprbuild's
`--relocate-build-tree`) to keep the archive's tree untouched. Its linker
options add the C SDK's library, the kernel, `-lcurl -lcjson -lsodium` to
every executable that `with`s it.

`examples/smoke.gpr` builds `examples/sawabona_smoke.adb` that way. It needs
no network and no licence: it checks the kernel's golden proof and the
signed-entitlement known answer, and constructs a client for the hosted
engine. The release workflow runs exactly this command against every archive
before publishing it.

**Shared or static kernel.** By default the kernel's shared library is linked,
with an rpath to the archive's `lib/`, so the program runs in place. A program
shipped elsewhere carries `libsawabona_proof_ffi.so` beside it, or links the
static kernel and the system libraries it needs with
`-XSAWABONA_KERNEL=static`.

**Alire.** The SDK is not in the Alire index for 0.1.0. Publishing it there
(an `alire.toml` manifest and a pull request to the community index) is a
follow-up, not part of this release. A crate would also have to provide the C
SDK's and the kernel's libraries, which this archive carries prebuilt.

## Supported platforms

| Platform | 0.1.0 |
|---|---|
| Linux x86_64, glibc (`x86_64-unknown-linux-gnu`) | release archive; built and tested on Ubuntu 24.04 (its `gnat` and `gprbuild` packages) |
| Linux arm64, glibc (`aarch64-unknown-linux-gnu`) | release archive; built and tested on Ubuntu 24.04 (its `gnat` and `gprbuild` packages) |
| macOS | no archive: the C SDK under this package has no macOS release (its test suite relies on GNU ld's `--wrap` and on LeakSanitizer, which Apple's toolchain does not provide). |
| Windows | no archive: the C SDK under this package does not build with MSVC (it uses POSIX interfaces: `unistd.h`, `pthread`, `flock`, `mkstemp`, `arpa/inet.h`). |

The kernel itself loads on glibc 2.28 and later (its release notes give the
floors); the C SDK's static library is compiled on Ubuntu 24.04 and has not
been tested against an older glibc. musl (Alpine) is not supported.

## Building from a checkout

GNAT (FSF or GNAT Pro) with `gnatmake`, a C compiler, `pkg-config`, the three
libraries above, `curl` and `sha256sum`; gprbuild for `make consumer-smoke`.
This SDK is a facade over the C SDK, and the conformance vectors and the
offline token KAT the tests read live in the engine's repository; all three
are checked out side by side, and the Makefile looks for `../sawabona-sdk-c`
and `../sawabona`:

```sh
git clone https://github.com/kionowo/sawabona.git
git clone --branch v0.1.0 https://github.com/kionowo/sawabona-sdk-c.git
git clone https://github.com/kionowo/sawabona-sdk-ada.git
cd sawabona-sdk-ada
make check    # smoke + test + the AddressSanitizer leak test + the header check
make smoke    # consumer-link smoke test only (links WITHOUT any test object)
make test     # fetch the released kernel, build the C SDK against it, then run the Ada suites (KAT/ABI, replay, transplant, revocation, server URL, transport, offline token)
make test-conformance   # the shared conformance vectors
make dist     # the release archive for this machine, under dist/
make consumer-smoke     # build examples/ against that archive with gprbuild, from a clean directory
```

`make ffi` (run by every target that builds the C SDK) runs
`scripts/fetch-ffi.sh 0.1.0`: it downloads the `sawabona-proof-ffi` archive
for this machine from the engine's release, checks that the release's
`SHA256SUMS` is the copy pinned in
`third_party/sawabona-proof-ffi-0.1.0.SHA256SUMS` and that the archive matches
it, and extracts it to `third_party/sawabona-proof-ffi/`. The C SDK is then
built against that same kernel (`FFI_FROM=local` in its Makefile).

Where the kernel comes from is `FFI_FROM`:

- `release` (default): as above. `FFI_VERSION` picks the release.
- `local`: an archive already extracted at `FFI_PREFIX`, used as it is.
- `engine`: built with cargo in the engine checkout, as before the kernel was
  released, so a Rust toolchain: `make check FFI_FROM=engine`.

With the C SDK or the engine elsewhere, pass `C_SDK_DIR=` and
`SAWABONA_FFI_DIR=` to `make`. `make dist` packs the C SDK found at
`C_SDK_DIR` and refuses one whose `VERSION` is not `C_SDK_VERSION` (0.1.0).

`make test-leak` (AddressSanitizer) runs under `setarch -R`, which turns
address randomisation off, when `setarch` works on the machine. GCC 12's
AddressSanitizer can hang forever on some kernels otherwise.

### The production package links without any test object

The production `Sawabona` package depends **only** on the C SDK
(`libsawabona`) and `libsawabona_proof_ffi` — it references **no** test-only
symbol. The ABI-drift self-check lives in a **test-only** child package,
`Sawabona.Abi_Assertions` (`test/sawabona-abi_assertions.ad{s,b}`), which is the
sole importer of the `sawabona_abi_*` probe symbols defined in
`test/abi_probe.c`. That child is compiled **only** under the test build; a real
consumer that `with`s `Sawabona` never pulls it in.

`make smoke` is the guard: it builds a minimal app that `with`s only the
production `Sawabona` package and **links against the SDK + the production C
library WITHOUT `test/abi_probe.o`**. If the production package ever re-acquires
a test-only dependency, this target fails at link time with an undefined
`sawabona_abi_*` reference. `make test` keeps the ABI-drift assertion (via
`Sawabona.Abi_Assertions.Layout_Ok`) and the construction tests green.

## Usage

```ada
with Sawabona; use Sawabona;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

declare
   C   : Client;
   Cfg : Config;
begin
   --  The hosted engine: its key is built in, nothing to pin.
   Cfg.Server_URL   := To_Unbounded_String ("https://api.sawabona.dev");
   Cfg.License_Key  := To_Unbounded_String ("saw_...");
   Cfg.Product_Slug := To_Unbounded_String ("my-product");
   Create (C, Cfg);

   declare
      V : constant Validation := Validate (C);
   begin
      if V.Valid then
         --  V.Plan, V.Source, Has_Feature (V, "advanced_export") ...
         null;
      end if;
   end;

   declare
      U : constant Usage := Track_Usage (C, "api_call");
   begin
      if Is_Offline (U) then null; end if;  --  recorded locally
   end;

   if not Check_Quota (C, "api_call") then null; end if;  --  over quota
   Close (C);
exception
   when License_Invalid => null;   --  HTTP 400/401/403/404, licence dropped
   when Sawabona_Error  => null;   --  transport/server error
end;
```

## Trust and production

`Validate` reads the licence from a **signed entitlement** the SDK verifies
(through the C SDK / libsodium) against a public key **built into your
binary** — online **and on cache load** (a forged offline cache is rejected).
That is the only check that holds on a machine whose user wants the licence to
say more than it does: they can install a CA and answer any https request, so
a key fetched at run time anchors nothing, and neither does TLS. The `token`
JWT is HS256 and can't be verified client-side. The C SDK enforces all of the
below; this package exposes it.

- **Hosted engine: nothing to pin.** For `api.sawabona.dev` the SDK trusts the
  hosted engine's key, embedded as `Sawabona.Hosted_Kid` /
  `Sawabona.Hosted_Public_Key_B64`. It is added for `Sawabona.Hosted_Host`
  only (exact, case-insensitive), and merged with any pin.
  `Trusts_Kid (C, Kid)` says which kids a client trusts.
- **Self-hosted engine: pin its key.** Get it from
  `GET https://<engine>/api/v1/catalog/public-key` →
  `{"public_key_b64": "...", "kid": "..."}` and embed `{kid → key}` as a
  build-time constant (pin the next one beside the current one before a
  rotation; never fetch it at run time):

  ```ada
  Cfg.Server_URL := To_Unbounded_String ("https://licence.example.com");
  Cfg.Trusted_Kids.Append ("ed25519-catalog-1");
  Cfg.Trusted_Pubkeys.Append (Pubkey_B64);
  Create (C, Cfg);
  ```
- **Strict by default, everywhere.** A bad signature, an unknown `kid`, an
  expired entitlement, a device mismatch — **or an answer with no signed
  entitlement at all** — raises `License_Invalid`, and an unsigned cache entry
  is never served. A client with no trust anchor (not the hosted engine,
  nothing pinned) makes `Create` raise `Sawabona_Error`, with a message that
  says how to fix it.
- **Development opt-ins, refused in production.**
  `Cfg.Allow_Unsigned_Fallback := True` (or `Cfg.Require_Signed :=
  Unsigned_Allowed`) accepts an online answer with no signed entitlement and a
  client with no anchor; `Cfg.Allow_Insecure_Offline_Cache := True` serves an
  unsigned cache entry; `Cfg.Allow_Insecure_Http := True` accepts `http://` to
  a loopback address. `Create` refuses each of them when the deployment is
  production.
- **One variable.** Production means `SAWABONA_ENVIRONMENT`, trimmed and
  case-insensitive, is `production`, `prod` or `staging` (empty counts as
  unset). Nothing else is read for this: `ENVIRONMENT` and `NODE_ENV` mean
  nothing to this SDK.

`Sawabona.Verify_Entitlement (Envelope_JSON, Kids, Pubkeys_B64, Now_Unix)` verifies an
envelope standalone.

## Verifying an offline token (no network)

A machine with no network gets its licence as a file: the offline token the
engine issues to `POST /api/v1/licenses/{id}/offline-token` (the vendor's
operator) or `POST /api/v1/licenses/self/offline-token` (the holder, where
the plan allows). `Sawabona.Verify_Offline_Token` reads it with nothing but
the bytes, the pinned keys and the clock. It needs no `Client` and opens no
connection; it runs the C SDK's `sawabona_verify_offline_token`.

```ada
--  Pinned in the build: the vendor's registered key, or the engine's
--  catalogue key (`GET /api/v1/catalog/public-key`). Pin the next one beside
--  the current one before a rotation.
Kids.Append ("ed25519-catalog-1");
Keys.Append (Pubkey_B64);
begin
   declare
      L : constant Sawabona.Offline_Licence :=
        Sawabona.Verify_Offline_Token (Bytes, Kids, Keys, "my-product", Now_Unix);
   begin
      Put_Line (To_String (L.Plan_Slug) & " until" & L.Expires_At'Image);
   end;
exception
   when E : Sawabona.Offline_Token_Refused =>
      if Sawabona.Refusal_Code (Exception_Message (E)) = Sawabona.Offline_Token_Expired then
         null;  --  ask for a new file
      end if;
end;
```

The keys are passed in code. Never read them from a file or the environment
the holder controls, and never fetch them: a key the program obtains at run
time is no anchor on a machine its holder owns. A pinned key that is not 32
bytes of base64 raises `Sawabona_Error`, before the token is read.

The checks run in this order, and the first failure raises
`Offline_Token_Refused`. Its message is the code, `": "`, then the sentence;
`Refusal_Code` returns the code. Each code is stable, never reworded, and is
also a `Sawabona.Offline_Token_*` constant:

| Check | `reason` when it fails |
|---|---|
| At most 64 KiB, JSON in UTF-8, no key written twice, no lone surrogate escape, the four envelope fields with their types, canonical base64, a 64-byte signature | `offline_token_unreadable` |
| `kid` is a pinned key | `offline_token_unknown_key` |
| The signature verifies over the decoded payload | `offline_token_signature_invalid` |
| `schema_version` 1 in the envelope and the payload, `token_type` `offline_license_token_v1` | `offline_token_unsupported` |
| No key written twice and no lone surrogate escape in the payload, every payload field present with its type, metadata an object of strings, quantity and max_activations whole numbers of at least 1, `issued_at` and `expires_at` as `YYYY-MM-DDTHH:MM:SSZ` | `offline_token_unreadable` |
| `product_slug` is the product passed | `offline_token_wrong_product` |
| `now` is not more than 300 s before `issued_at` | `offline_token_not_yet_valid` |
| `now` is before `expires_at` | `offline_token_expired` |

On success, `Offline_Licence` carries `Kid`, `License_Id`,
`License_Key_Hash`, `Tenant_Id`, `Product_Slug`, `Plan_Slug`, `Tier`,
`Issued_At` and `Expires_At` (unix seconds), `Scope`: when `Has_Scope` is
False the licence covers the whole product, otherwise the vector names what of
it the licence covers, in the vendor's words; `Metadata`: the vendor's own
string entries, empty when there are none; and `Quantity`: how many of the
product the licence counts (seats, machines), at least 1, valid when
`Has_Quantity` is True; and `Max_Activations`: how many machines the licence
may run on, the engine's "Max activations", at least 1, valid when
`Has_Max_Activations` is True (False when the token states no ceiling, as
tokens issued before the field do). This facade skips any key of the C
library's licence object it does not know, whatever its type, and ships with
the C SDK it was built for.

The machine's clock is the only one an air-gapped site has, so a holder who
sets it back extends the token. The token itself is bound to no machine: a
product that honours `Max_Activations` keeps its own count.

Every SDK checks itself against the same Known-Answer Test,
`sawabona/docs/security/offline_token_kat.json`, which the engine re-signs.
`make test-offline` runs it from the `sawabona` checkout beside this one.

## Behaviour

Identical to the other SDKs — see the [C SDK README](https://github.com/kionowo/sawabona-sdk-c#readme)
for the validate / entitlement-verify / track_usage / check_quota / cache
semantics. `400/401/403/404`
surface as `License_Invalid`, whose message is the engine's stable refusal code
(for example `license_expired`), `": "`, then the sentence;
`Refusal_Code (Exception_Message (E))` returns the code. When the refusal did
not arrive in the engine's error envelope the message is the sentence alone and
`Refusal_Code` returns `""`. Other failures surface as `Sawabona_Error`; the
offline-usage path returns a `Usage` for which `Is_Offline` is `True`.

A refusal drops the licence at once: `Has_Feature` is `False`, then the cached
token and usage spool are deleted, and this client reads no cache until an
online validation succeeds. If a file could not be deleted,
`Cache_Cleanup_Error (C)` says which and why; the exception raised is still the
refusal.

`Invalidate_Cache (C)` drops the licence the same way. It raises
`Sawabona_Error` when a file stayed on disk; the licence is dropped either way.

## Related SDKs

Nine languages share the same kernel and surface; the list is in the engine's
[SDK index](https://docs.sawabona.dev/SDKS/). The Python, Rust and TypeScript
SDKs are on PyPI, crates.io and npm. The C, C++ and Ada SDKs are release
archives on GitHub: this one and the [C++ SDK](https://github.com/kionowo/sawabona-sdk-cpp)
wrap the [C SDK](https://github.com/kionowo/sawabona-sdk-c), and their
archives carry it.

## License

Apache-2.0.
