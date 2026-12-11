# Patches

None. Upstream libsodium 1.0.22 cross-compiles for QNX 8.0
(`x86_64-pc-nto-qnx8.0.0`) with the SDP 8.0 `qcc` toolchain without
any source modification, and its full test suite passes in a QNX 8.0
QEMU guest (101/101).

The only platform adaptation is configure-time feature detection,
which upstream already handles:

- `arc4random` / `getrandom` / `getentropy`: not detected on QNX 8.0,
  so `randombytes` uses the `/dev/urandom` backend.
- `mlock`, `mprotect`, `posix_memalign`, `clock_gettime`, `memset_s`,
  pthreads and `_Thread_local` TLS: detected and used.
- `--disable-ssp` is passed because the QNX gcc driver does not
  provide the stack-protector runtime libsodium probes for.
