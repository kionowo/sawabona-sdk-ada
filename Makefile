# Sawabona Ada SDK — build + test.
#
# A thin Interfaces.C facade over the C SDK (sibling repo sawabona-sdk-c), which
# binds the shared proof kernel through libsawabona_proof_ffi. Reusing the C
# client keeps the proof + HTTP + cache logic single-sourced.

C_SDK_DIR        ?= ../sawabona-sdk-c
SAWABONA_FFI_DIR ?= ../sawabona
# The engine's own target directory: its dependencies are already compiled
# there, and /tmp is often a small tmpfs that a Rust build fills.
FFI_TARGET       ?= $(abspath $(SAWABONA_FFI_DIR))/target
FFI_LIBDIR       ?= $(FFI_TARGET)/release

GNATMAKE   ?= gnatmake
CC         ?= cc
BUILD      := build
PKG_CFLAGS := $(shell pkg-config --cflags libcurl libcjson libsodium)
PKG_LIBS   := $(shell pkg-config --libs libcurl libcjson libsodium)

# The C header this SDK ships is the C SDK's, copied at build time and never
# edited here. A maintained copy went stale: it lacked the trusted keys,
# require_signed, the insecure-cache flag, the tier and the refusal fields,
# while the structs it described kept changing in the library it links.
HEADER := include/sawabona.h

# GCC 12's ASan can spin forever under this kernel's high mmap ASLR entropy, so ASan binaries run with ASLR off where setarch allows it.
ASAN_RUN := $(shell setarch $$(uname -m) -R true >/dev/null 2>&1 && echo "setarch $$(uname -m) -R")

.PHONY: c-sdk header check-header test test-offline test-replay test-transplant test-url test-transport test-leak test-revocation smoke check clean

# Build the C SDK (which builds the kernel C ABI too).
c-sdk:
	$(MAKE) -C $(C_SDK_DIR) ffi
	$(MAKE) -C $(C_SDK_DIR)

$(BUILD):
	mkdir -p $(BUILD)

# One source: the C SDK's header. The copy is what ships in include/.
header:
	mkdir -p include
	cp $(C_SDK_DIR)/include/sawabona.h $(HEADER)

# The shipped header must be the C SDK's byte for byte. `make test` runs this
# last, after the ABI probe was compiled against the shipped copy.
check-header:
	cmp $(HEADER) $(C_SDK_DIR)/include/sawabona.h

# Test build: the ABI-drift assertion (Sawabona.Abi_Assertions, a TEST-ONLY
# child) needs the probe symbols, so this build — and ONLY this build — links
# test/abi_probe.o. The production Sawabona package references no such symbol.
#
# The ABI probe compiles against the SHIPPED header in include/ — the file a
# consumer gets — so the layout the Ada mirror is checked against is that one.
test: c-sdk header test-replay test-transplant test-revocation test-url test-transport test-offline | $(BUILD)
	$(CC) -c test/abi_probe.c -Iinclude -o $(BUILD)/abi_probe.o
	$(GNATMAKE) test/test_kat.adb -Isrc -Itest -D $(BUILD) -o $(BUILD)/test_kat \
	    -largs $(BUILD)/abi_probe.o $(C_SDK_DIR)/build/libsawabona.a \
	    -L$(FFI_LIBDIR) -lsawabona_proof_ffi $(PKG_LIBS) \
	    -Wl,-rpath,$(FFI_LIBDIR)
	$(BUILD)/test_kat
	$(MAKE) check-header

# concurrent_replay through the Ada Track_Usage. The offline usage buffer lives
# in the C SDK this package delegates to; the scenario and its checks are the C
# suite's interleave_mock.c, so the C, C++ and Ada suites run the same one.
test-replay: c-sdk | $(BUILD)
	$(CC) -std=c11 -c $(C_SDK_DIR)/test/interleave_mock.c -I$(C_SDK_DIR)/include $(PKG_CFLAGS) \
	    -o $(BUILD)/interleave_mock.o
	$(GNATMAKE) test/test_replay.adb -Isrc -D $(BUILD) -o $(BUILD)/test_replay \
	    -largs $(BUILD)/interleave_mock.o $(C_SDK_DIR)/build/libsawabona.a \
	    -L$(FFI_LIBDIR) -lsawabona_proof_ffi $(PKG_LIBS) \
	    -Wl,-rpath,$(FFI_LIBDIR)
	$(BUILD)/test_replay

# The shared conformance vectors, through the Ada facade. The mock engine is the
# C suite's conformance_mock.c; it seals the key-binding case's cache entry with
# transplant_mock.c, so both are linked and the three suites run one scenario.
test-conformance: c-sdk | $(BUILD)
	$(CC) -std=c11 -c $(C_SDK_DIR)/test/conformance_mock.c -I$(C_SDK_DIR)/include \
	    -I$(C_SDK_DIR)/test $(PKG_CFLAGS) -o $(BUILD)/conformance_mock.o
	$(CC) -std=c11 -c $(C_SDK_DIR)/test/transplant_mock.c -I$(C_SDK_DIR)/include \
	    -I$(C_SDK_DIR)/test $(PKG_CFLAGS) -o $(BUILD)/transplant_mock.o
	$(GNATMAKE) test/test_conformance.adb -Isrc -D $(BUILD) -o $(BUILD)/test_conformance \
	    -largs $(BUILD)/conformance_mock.o $(BUILD)/transplant_mock.o $(C_SDK_DIR)/build/libsawabona.a \
	    -L$(FFI_LIBDIR) -lsawabona_proof_ffi $(PKG_LIBS) \
	    -Wl,-rpath,$(FFI_LIBDIR)
	$(BUILD)/test_conformance

# The cross-licence transplant, through the Ada facade. The seeding is the C
# suite's transplant_mock.c, so the C, C++ and Ada suites run the same scenario.
test-transplant: c-sdk | $(BUILD)
	$(CC) -std=c11 -c $(C_SDK_DIR)/test/transplant_mock.c -I$(C_SDK_DIR)/include \
	    -I$(C_SDK_DIR)/test $(PKG_CFLAGS) -o $(BUILD)/transplant_mock.o
	$(GNATMAKE) test/test_transplant.adb -Isrc -D $(BUILD) -o $(BUILD)/test_transplant \
	    -largs $(BUILD)/transplant_mock.o $(C_SDK_DIR)/build/libsawabona.a \
	    -L$(FFI_LIBDIR) -lsawabona_proof_ffi $(PKG_LIBS) \
	    -Wl,-rpath,$(FFI_LIBDIR)
	$(BUILD)/test_transplant

# A refusal drops the licence and its cleanup failure is reported beside it,
# through the Ada facade. Seeded with the C suite's transplant_mock.c.
test-revocation: c-sdk | $(BUILD)
	$(CC) -std=c11 -c $(C_SDK_DIR)/test/transplant_mock.c -I$(C_SDK_DIR)/include \
	    -I$(C_SDK_DIR)/test $(PKG_CFLAGS) -o $(BUILD)/transplant_mock.o
	$(GNATMAKE) test/test_revocation.adb -Isrc -D $(BUILD) -o $(BUILD)/test_revocation \
	    -largs $(BUILD)/transplant_mock.o $(C_SDK_DIR)/build/libsawabona.a \
	    -L$(FFI_LIBDIR) -lsawabona_proof_ffi $(PKG_LIBS) \
	    -Wl,-rpath,$(FFI_LIBDIR)
	$(BUILD)/test_revocation

# The server-URL policy, through the Ada facade. The table of cases is the C
# suite's, so the C, C++ and Ada suites run exactly the same ones.
test-url: c-sdk | $(BUILD)
	$(CC) -std=c11 -c $(C_SDK_DIR)/test/server_url_cases.c -I$(C_SDK_DIR)/include \
	    -I$(C_SDK_DIR)/test $(PKG_CFLAGS) -o $(BUILD)/server_url_cases.o
	$(GNATMAKE) test/test_server_url.adb -Isrc -D $(BUILD) -o $(BUILD)/test_server_url \
	    -largs $(BUILD)/server_url_cases.o $(C_SDK_DIR)/build/libsawabona.a \
	    -L$(FFI_LIBDIR) -lsawabona_proof_ffi $(PKG_LIBS) \
	    -Wl,-rpath,$(FFI_LIBDIR)
	$(BUILD)/test_server_url

# The transport guarantee, through the Ada facade. The socket plumbing is the C
# suite's transport_probe.c, so the C, C++ and Ada suites watch the same thing.
test-transport: c-sdk | $(BUILD)
	$(CC) -std=c11 -c $(C_SDK_DIR)/test/transport_probe.c -I$(C_SDK_DIR)/include \
	    -I$(C_SDK_DIR)/test $(PKG_CFLAGS) -o $(BUILD)/transport_probe.o
	$(GNATMAKE) test/test_transport.adb -Isrc -D $(BUILD) -o $(BUILD)/test_transport \
	    -largs $(BUILD)/transport_probe.o $(C_SDK_DIR)/build/libsawabona.a \
	    -L$(FFI_LIBDIR) -lsawabona_proof_ffi $(PKG_LIBS) \
	    -Wl,-rpath,$(FFI_LIBDIR)
	$(BUILD)/test_transport

# The offline licence token through the Ada facade, against the engine's
# Known-Answer Test read from the sawabona checkout (never transcribed; a
# missing file fails), plus the README's list of codes. offline_kat_cases.c
# loads the file with cJSON, which Ada's standard library has no match for.
OFFLINE_KAT := $(SAWABONA_FFI_DIR)/docs/security/offline_token_kat.json
test-offline: c-sdk | $(BUILD)
	$(CC) -std=c11 -c test/offline_kat_cases.c $(PKG_CFLAGS) -o $(BUILD)/offline_kat_cases.o
	$(GNATMAKE) test/test_offline_token.adb -Isrc -D $(BUILD) -o $(BUILD)/test_offline_token \
	    -largs $(BUILD)/offline_kat_cases.o $(C_SDK_DIR)/build/libsawabona.a \
	    -L$(FFI_LIBDIR) -lsawabona_proof_ffi $(PKG_LIBS) \
	    -Wl,-rpath,$(FFI_LIBDIR)
	$(BUILD)/test_offline_token $(OFFLINE_KAT) README.md

# Consumer-link smoke test: a minimal app that `with`s ONLY the production
# Sawabona package and links against the SDK + the production C library WITHOUT
# test/abi_probe.o. It fails at link time (undefined sawabona_abi_* reference) if
# the production package ever re-acquires a test-only dependency. No -Itest here,
# so the test-only child is never pulled in.
smoke: c-sdk | $(BUILD)
	$(GNATMAKE) test/consumer_smoke.adb -Isrc -D $(BUILD) -o $(BUILD)/consumer_smoke \
	    -largs $(C_SDK_DIR)/build/libsawabona.a \
	    -L$(FFI_LIBDIR) -lsawabona_proof_ffi $(PKG_LIBS) \
	    -Wl,-rpath,$(FFI_LIBDIR)
	$(BUILD)/consumer_smoke

# Every failing validation releases what it took. The scenarios and
# the mock engine are the C suite's, so C, C++ and Ada run the same ones.
# Everything is built under AddressSanitizer — including the C client, from
# source rather than from the archive — so LeakSanitizer names the function that
# lost an allocation rather than reporting an anonymous block.
test-leak: c-sdk | $(BUILD)
	$(CC) -std=c11 -g -O1 -fsanitize=address -fno-omit-frame-pointer \
	    -c $(C_SDK_DIR)/test/validate_leak_mock.c -I$(C_SDK_DIR)/include $(PKG_CFLAGS) \
	    -o $(BUILD)/validate_leak_mock_asan.o
	$(CC) -std=c11 -g -O1 -fsanitize=address -fno-omit-frame-pointer \
	    -c $(C_SDK_DIR)/src/sawabona.c -I$(C_SDK_DIR)/include $(PKG_CFLAGS) \
	    -o $(BUILD)/sawabona_asan.o
	$(GNATMAKE) test/test_validate_leak.adb -Isrc -D $(BUILD) -o $(BUILD)/test_validate_leak \
	    -cargs -fsanitize=address \
	    -largs -fsanitize=address $(BUILD)/validate_leak_mock_asan.o $(BUILD)/sawabona_asan.o \
	    -L$(FFI_LIBDIR) -lsawabona_proof_ffi $(PKG_LIBS) \
	    -Wl,-rpath,$(FFI_LIBDIR)
	ASAN_OPTIONS=detect_leaks=1 $(ASAN_RUN) $(BUILD)/test_validate_leak

# Full gate: the SDK links clean for a real consumer AND the drift tests pass.
check: smoke test test-leak check-header

clean:
	rm -rf $(BUILD)
