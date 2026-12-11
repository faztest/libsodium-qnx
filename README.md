# libsodium for QNX 8.0

A port of [libsodium](https://doc.libsodium.org/) 1.0.22 to **QNX 8.0**
(x86_64), built with the QNX SDP 8.0 toolchain (`qcc`, gcc 12.2.0) and
verified by running libsodium's full upstream test suite inside a QNX
8.0 guest under QEMU: **101/101 tests pass**.

Upstream: https://github.com/jedisct1/libsodium ·
Release tarball: https://download.libsodium.org/libsodium/releases/libsodium-1.0.22.tar.gz
(SHA-256 `adbdd8f16149e81ac6078a03aca6fc03b592b89ef7b5ed83841c086191be3349`,
minisign signature verified against the upstream release key.)

## Why

libsodium is not shipped in QNX SDP 8.0 and was not listed in the
[qnx-ports](https://github.com/qnx-ports) port status when checked on
2026-12-11. Embedded and automotive QNX systems that need modern,
misuse-resistant cryptography (authenticated encryption, signatures,
password hashing, key exchange) currently have to vendor it themselves.
This repository documents a clean, reproducible cross-build and the
evidence that the result actually runs on QNX.

## Result

- **No source patches were required.** Upstream libsodium 1.0.22
  cross-compiles for `x86_64-pc-nto-qnx8.0.0` as-is; see
  `patches/README.md`.
- Artifacts: `libsodium.so.26.4.0` (668 KB) and `libsodium.a` (946 KB),
  ELF x86-64 for QNX. The upstream test executables link against the
  shared library (NEEDED: `libsodium.so.26`, `libc.so.6`,
  `libgcc_s.so.1`) with ELF interpreter `/usr/lib/ldqnx-64.so.2`.
- Feature detection on QNX 8.0: `mlock`, `mprotect`, `posix_memalign`,
  `clock_gettime`, `memset_s`, pthreads (`-pthread`) and
  `_Thread_local` TLS are available. `arc4random`, `getrandom` and
  `getentropy` are not detected, so libsodium's `randombytes`
  implementation falls back to reading `/dev/urandom`, which QNX
  provides. x86_64 assembly paths (SSE2–AVX512F, AES-NI, RDRAND) are
  enabled by configure's compile-time probes and selected at runtime
  via CPUID as usual.
- Test evidence: `test-results/qemu-test-log.txt` — full serial-console
  log of the QEMU run (boot, `uname -a`, all 101 tests).

## Building

Prerequisites: QNX SDP 8.0 installed and licensed, `mkqnximage`,
QEMU (`qemu-system-x86_64`) for the test step.

```sh
export QNX_SDP=/path/to/qnx800
./build.sh
```

`build.sh` downloads the upstream tarball, verifies its SHA-256,
cross-compiles the library and all 101 test programs, and stages them
for the QEMU image. The exact configure invocation is:

```sh
. "$QNX_SDP/qnxsdp-env.sh"
CC="qcc -Vgcc_ntox86_64" AR=ntox86_64-ar RANLIB=ntox86_64-ranlib \
STRIP=ntox86_64-strip NM=ntox86_64-nm \
./configure --host=x86_64-pc-nto-qnx8.0.0 --prefix=/usr/local --disable-ssp
make -j2
make -C test/default -j2 <test names from *.exp>
```

Notes:

- `--disable-ssp`: the QNX gcc driver does not provide the
  stack-protector runtime libsodium probes for; disabling keeps the
  build identical to other minimal embedded targets.
- If your SDP license file lives somewhere other than
  `$HOME/.qnx`, export `QNX_CONFIGURATION` (and
  `QNX_CONFIGURATION_EXCLUSIVE`) pointing at the directory that
  contains `license/licenses` before invoking `qcc`/`mkqnximage`,
  otherwise every tool fails with "license check failed".

## Running the tests on QNX (QEMU)

1. Create a QEMU image and add the staged files to the data partition
   via `local/snippets/data_files.custom` (one
   `[uid=0 gid=0 perms=755] sodium-test/<file>=<host path>` line per
   file), then rebuild with `mkqnximage --noprompt --build`.
2. Boot headless with the IFS as kernel and the disk attached:

   ```sh
   qemu-system-x86_64 -smp 2 --cpu max -m 768 \
     -drive file=output/disk-qemu,format=raw,if=ide,id=drv0 \
     -netdev user,id=net0 -device virtio-net-pci,netdev=net0 \
     -object rng-random,filename=/dev/urandom,id=rng0 \
     -device virtio-rng-pci,rng=rng0 \
     -kernel output/ifs.bin -nographic -serial mon:stdio
   ```

3. In the guest shell: `sh /data/sodium-test/run-tests.sh`
   (see `qemu/run-tests.sh`). Upstream's own criterion
   (`test/default/run.sh`) is exit code 0. Most tests also write
   `<test>.res` and self-compare against the upstream `<test>.exp`;
   the runner diffs that output as a second check (99 tests).
   `sodium_utils2/3` end via `_exit(0)` in their segfault handler, so
   their buffered output never reaches `.res` on any platform; they
   are judged by exit code only, exactly as upstream does. Expected
   final line: `RESULT pass=101 fail=0 total=101`.

`qemu/qemu_sodium_drive.py` automates the boot/run/shutdown cycle over
the serial console and captures the log.

## Repository layout

- `build.sh` — reproducible download + verify + cross-build + staging
- `patches/` — empty by design; see `patches/README.md`
- `qemu/` — guest test runner and host-side QEMU driver
- `test-results/` — captured QEMU serial log of the passing run

## License

The build scripts and documentation in this repository are MIT
licensed (see `LICENSE`). libsodium itself is ISC licensed by its
upstream authors; this repository does not vendor its source.
