# Porting libsodium to QNX 8.0: Cross-Compile and Run the Full Test Suite in QEMU

**What you will build:** a working port of [libsodium](https://doc.libsodium.org/)
1.0.22 — the modern, misuse-resistant cryptography library — for QNX 8.0
(x86_64), cross-compiled with the QNX Software Development Platform (SDP)
8.0 toolchain, and verified by running libsodium's complete upstream test
suite inside a QNX 8.0 guest under QEMU.

**The result up front:** upstream libsodium 1.0.22 cross-compiles for QNX
8.0 **with no source patches at all**, and its test suite passes
**101/101** in the QNX guest. This codelab walks through every step so you
can reproduce that result, and explains the three places where QNX
behaves differently from a typical Linux target: the SDP license lookup,
the stack-protector probe, and the randomness backend.

libsodium is not shipped in QNX SDP 8.0 and was not listed in the
[qnx-ports](https://github.com/qnx-ports) port status when checked on
2026-12-11, so QNX systems that need authenticated encryption, signatures,
password hashing, or key exchange currently have to vendor it themselves.
After this codelab, you will not have to guess whether that works.

## Prerequisites

- A Linux x86_64 host (this codelab was developed on Ubuntu).
- A free [myQNX account](https://www.qnx.com/account/) and the free
  **QNX SDP 8.0 non-commercial developer license**, claimed at
  [qnx.com/getqnx](https://www.qnx.com/getqnx). Note the license terms:
  it covers non-commercial development.
- QNX Software Center installed on the host (the getqnx flow provides the
  installer).
- QEMU for the test step: `qemu-system-x86_64`
  (on Ubuntu: `apt-get install -y --no-install-recommends qemu-system-x86`).
- Basic autotools familiarity (`./configure`, `make`) and about 4 GB of
  free disk for the SDP.

## Step 1: Install and license the SDP

1. Claim the SDP 8.0 license at qnx.com/getqnx with your myQNX account,
   then accept and deploy it in the myQNX License Manager.
2. Install QNX Software Center, sign in with your myQNX account, and
   activate the license. If you prefer the command line, the Software
   Center ships a headless client, `qnxsoftwarecenter_clt`:

   ```sh
   qnxsoftwarecenter_clt -myqnx.user <your-myqnx-user> \
       -myqnx.password <your-myqnx-password> \
       -addLicenseKey <license-key>
   ```

   Two details that cost us time, so you do not have to spend it:
   the **license key is not the serial number** — it is shown in the
   License Manager detail view for your deployed license; and syncing
   licenses alone does not activate anything, you must add the key.
3. Install the SDP 8.0 baseline. With the command-line client, mirror
   the package metadata first, then install the baseline:

   ```sh
   qnxsoftwarecenter_clt -myqnx.user <your-myqnx-user> \
       -myqnx.password <your-myqnx-password> -mirror
   qnxsoftwarecenter_clt -myqnx.user <your-myqnx-user> \
       -myqnx.password <your-myqnx-password> \
       -installBaseline com.qnx.qnx800 -destination ~/qnx800
   ```

   The full mirror matters: mirroring only the baseline metadata left
   out target packages in our install. The SDP itself is about 3.6 GB.
   (The Software Center GUI can do the same install; the commands above
   are simply what we used and verified.)

## Step 2: Set up the toolchain environment — and dodge the license trap

Every shell that uses the SDP needs its environment script:

```sh
. ~/qnx800/qnxsdp-env.sh
qcc -V
```

You should see the available compiler targets, including
`12.2.0,gcc_ntox86_64` (gcc 12.2.0 for QNX x86_64) and
`12.2.0,gcc_ntoaarch64le`.

> **Troubleshooting preview — "license check failed".**
> If every SDP tool fails with *"You don't have a valid license for this
> product"*, your license file is probably not where the environment
> script expects it. `qnxsdp-env.sh` sets `QNX_CONFIGURATION=$HOME/.qnx`,
> but the Software Center may have written the activated license under a
> different home directory (in our case `/root/.qnx/license/licenses`,
> because the Software Center's JVM resolved its home from the password
> database while our shell used a different `$HOME`). Point the tools at
> the directory that actually contains `license/licenses`, in every new
> shell, right after sourcing the environment script:
>
> ```sh
> . ~/qnx800/qnxsdp-env.sh
> export QNX_CONFIGURATION=/root/.qnx QNX_CONFIGURATION_EXCLUSIVE=/root/.qnx
> ```
>
> Adjust the path to wherever your `license/licenses` file lives. Once
> `qcc -V` prints the target list, you are past this trap.

## Step 3: Download and verify libsodium

Download the official release tarball and verify it two ways — the
upstream minisign signature and the SHA-256 hash:

```sh
curl -fLO https://download.libsodium.org/libsodium/releases/libsodium-1.0.22.tar.gz
curl -fLO https://download.libsodium.org/libsodium/releases/libsodium-1.0.22.tar.gz.minisig
minisign -Vm libsodium-1.0.22.tar.gz \
    -P RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3
echo "adbdd8f16149e81ac6078a03aca6fc03b592b89ef7b5ed83841c086191be3349  libsodium-1.0.22.tar.gz" | sha256sum -c -
tar -xzf libsodium-1.0.22.tar.gz
```

The minisign public key above is the upstream libsodium release key from
the project documentation; a good verification prints
"Signature and comment signature verified". Never skip this step for a
cryptography library — the whole point is trusting the bytes you build.

## Step 4: Cross-compile for QNX 8.0

libsodium uses autotools, and its `config.sub` already accepts the QNX
triplet `x86_64-pc-nto-qnx8.0.0`. Configure with the SDP compiler driver
`qcc` pinned to the x86_64 target, plus the matching binutils:

```sh
. ~/qnx800/qnxsdp-env.sh
export QNX_CONFIGURATION=/root/.qnx QNX_CONFIGURATION_EXCLUSIVE=/root/.qnx
cd libsodium-1.0.22
CC="qcc -Vgcc_ntox86_64" AR=ntox86_64-ar RANLIB=ntox86_64-ranlib \
STRIP=ntox86_64-strip NM=ntox86_64-nm \
./configure --host=x86_64-pc-nto-qnx8.0.0 --prefix=/usr/local --disable-ssp
make -j2
```

That is the entire port. No patches, no source edits. The build produces
`src/libsodium/.libs/libsodium.so.26.4.0` (about 668 KB) and
`libsodium.a` (about 946 KB), both ELF x86-64 for QNX.

### Why `--disable-ssp`?

libsodium's configure probes for a stack-protector runtime
(`-fstack-protector`-style support). The QNX gcc driver does not provide
the runtime that probe expects, so the probe fails and configure aborts
the build. `--disable-ssp` turns that probe off — the same choice made
for other minimal embedded targets. It changes nothing about the
cryptography; it only stops configure from demanding a runtime QNX does
not ship in this form.

### What configure finds on QNX 8.0

Reading the configure output is the fastest way to understand how well
libsodium fits QNX. In our build, feature detection reported:

**Available:** `mlock`, `mprotect`, `posix_memalign`, `clock_gettime`,
`memset_s`, `mmap`, `raise`, `sysconf`, `nanosleep`, pthreads via
`-pthread` (no separate `-lpthread` needed), `_Thread_local` TLS, and the
x86_64 assembly paths (SSE2 through AVX512F, AES-NI, RDRAND) enabled by
compile-time probes and selected at runtime via CPUID, as usual.

**Not detected:** `arc4random`/`arc4random_buf`, `getrandom`,
`getentropy`, `madvise`, `getauxval`, `elf_aux_info`,
`explicit_bzero`/`memset_explicit`.

The one that matters is randomness. With no `arc4random`, `getrandom`,
or `getentropy`, libsodium's `randombytes` implementation falls back to
reading **`/dev/urandom`** — which QNX provides. This is upstream's own
designed fallback path, not a workaround we invented: key generation,
nonces, and salts all draw from the QNX kernel's entropy device. If you
see the urandom backend selected in your configure output, that is the
expected, correct result on QNX 8.0, not a misconfiguration.

## Step 5: Build the upstream test programs

A library that compiles is not a library that works. libsodium ships 101
test programs under `test/default/`; build them all (their names come
from the `*.exp` expected-output files):

```sh
cd test/default
make -j2 $(ls *.exp | sed 's/\.exp$//')
```

The real test executables land in `test/default/.libs/` (the files
directly in `test/default/` are libtool wrapper scripts). Each test
executable links against `libsodium.so.26`, `libc.so.6`, and
`libgcc_s.so.1`, with ELF interpreter `/usr/lib/ldqnx-64.so.2` — the QNX
dynamic loader, confirming these are genuine QNX binaries.

## Step 6: Stage the tests into a QEMU image

`mkqnximage` builds a bootable QNX disk image for QEMU. Create one, then
add the library, the 101 test executables, and their `.exp` files to the
image's data partition (which appears as `/data` in the guest) through
the official snippet mechanism, `local/snippets/data_files.custom`:

```sh
mkdir -p ~/qnx-image && cd ~/qnx-image
. ~/qnx800/qnxsdp-env.sh
export QNX_CONFIGURATION=/root/.qnx QNX_CONFIGURATION_EXCLUSIVE=/root/.qnx
mkqnximage --noprompt --type=qemu --arch=x86_64 --ram=1G --cpu=2 --ssh-ident=none
```

Then append one line per staged file to
`local/snippets/data_files.custom`, in this format:

```
[uid=0 gid=0 perms=755] sodium-test/libsodium.so.26=/path/to/libsodium.so.26.4.0
[uid=0 gid=0 perms=755] sodium-test/<test>=/path/to/test/default/.libs/<test>
[uid=0 gid=0 perms=644] sodium-test/<test>.exp=/path/to/test/default/<test>.exp
```

(Our repository's `build.sh` stages exactly this payload — library,
tests, `.exp` files, a test list, and the guest runner script — so you
can generate the snippet lines from its `stage/` directory instead of
typing 203 paths by hand.) Rebuild the image with the payload included:

```sh
mkqnximage --noprompt --build
```

This produces `output/ifs.bin` (the boot image file system) and the QEMU
disk under `output/`.

## Step 7: Boot QNX in QEMU and run the suite

Boot the guest headless, with the IFS passed directly as the kernel —
this is the invocation QNX's own `runimage` script uses, and it is the
detail that matters: booting from the disk's MBR alone produced no
serial output at all in our environment.

```sh
qemu-system-x86_64 -smp 2 --cpu max -m 768 \
  -drive file=output/disk-qemu,format=raw,if=ide,id=drv0 \
  -netdev user,id=net0 -device virtio-net-pci,netdev=net0 \
  -object rng-random,filename=/dev/urandom,id=rng0 \
  -device virtio-rng-pci,rng=rng0 \
  -kernel output/ifs.bin -nographic -serial mon:stdio
```

Within a few seconds the serial console shows the QNX startup sequence
ending in "Startup complete" and a root shell. Confirm you are really on
QNX, then run the tests:

```sh
uname -a
# QNX localhost 8.0.0 ... x86pc x86_64
sh /data/sodium-test/run-tests.sh
```

The runner executes each test with
`LD_LIBRARY_PATH=/data/sodium-test` so the executables find
`libsodium.so.26`. Under QEMU's TCG emulation (no KVM) the full suite
took about four minutes in our environment — the Argon2/scrypt password
hashing tests are the slow ones. With KVM available it will be faster;
either way, let it finish.

## Step 8: Reading the results

The final line is the verdict:

```
RESULT pass=101 fail=0 total=101
```

How that number is earned, so you can trust it:

- Upstream's own pass criterion (`test/default/run.sh`) is exit code 0.
  All 101 tests exited 0 in the QNX guest.
- As a second, stricter check, 99 of the tests also write a `<test>.res`
  output file that the test harness compares against the upstream
  `<test>.exp` expected output. Our runner re-verified that comparison
  with `diff` outside the harness: 99/99 outputs match byte for byte.
- The remaining two, `sodium_utils2` and `sodium_utils3`, are judged by
  exit code only — exactly as upstream judges them. They exercise the
  segfault handler and end via `_exit(0)`, so their buffered output never
  reaches the `.res` file on any platform. This is upstream design, not
  a QNX quirk: QNX also lacks the catchable-SEGV probe
  (`HAVE_CATCHABLE_SEGV` is not defined), so these tests invoke the
  handler path directly, as upstream intends for such platforms.

In other words: the cryptography, the memory protections (`mlock`,
guard pages via `mprotect`), the randomness backend, and the assembly
paths all behave on QNX 8.0 exactly as upstream expects.

## Troubleshooting

**Every SDP tool says "license check failed".**
Your activated license is not under `$HOME/.qnx`. Find `license/licenses`
and export `QNX_CONFIGURATION` (and `QNX_CONFIGURATION_EXCLUSIVE`)
pointing at its parent `.qnx` directory after sourcing
`qnxsdp-env.sh`, in every shell. See Step 2.

**Configure aborts on the stack-protector probe.**
Add `--disable-ssp` to the configure line. The QNX gcc driver does not
provide the stack-protector runtime libsodium probes for. See Step 4.

**Configure selects the `/dev/urandom` randomness backend.**
Expected on QNX 8.0: `arc4random`, `getrandom`, and `getentropy` are not
detected, and `/dev/urandom` is upstream's designed fallback, which QNX
provides. No action needed.

**QEMU boots to a blank serial console.**
You are probably booting from the disk image alone. Pass the IFS
directly with `-kernel output/ifs.bin` and attach the disk as a drive,
as in Step 7.

**`mkqnximage --build` fails mentioning a missing host file.**
With a complete SDP install this does not happen. In our environment the
instrumented kernel file (`procnto-smp-instr`) had been lost from the
local SDP install, so the IFS rebuild step failed while the system and
data partitions still generated; we assembled the disk from those
partitions with the SDP's `diskimage` tool and booted an earlier
`ifs.bin`. That was a workaround for our damaged local install, not a
step you should need — with an intact SDP, the normal `mkqnximage` flow
in Step 6 produces the IFS and disk together. If you do hit a missing
host file, reinstalling the affected SDP package through Software Center
is the clean fix.

**A test binary will not start in the guest.**
Check that `libsodium.so.26` is staged next to the tests and that
`LD_LIBRARY_PATH` includes that directory; the executables need
`libsodium.so.26`, `libc.so.6`, and `libgcc_s.so.1`, with interpreter
`/usr/lib/ldqnx-64.so.2`.

## What is next

- **aarch64le:** the SDP compiler also targets `gcc_ntoaarch64le`, and
  the same configure line with the aarch64 triplet is the obvious next
  step — but we have not tested it yet, so treat it as future work, not
  a claim.
- **Installing into a target sysroot** and linking a sample application
  beyond the test suite.
- **Upstreaming:** since no patches were needed, the most useful
  contribution back is documentation — letting the qnx-ports project and
  libsodium's platform list know QNX 8.0 works, with this test evidence
  attached.

## References

- libsodium upstream: https://github.com/jedisct1/libsodium ·
  documentation: https://doc.libsodium.org/ ·
  release tarball: https://download.libsodium.org/libsodium/releases/libsodium-1.0.22.tar.gz
- QNX SDP 8.0 (free non-commercial license): https://www.qnx.com/getqnx
- qnx-ports (official QNX open-source ports): https://github.com/qnx-ports
- Companion repository for this codelab: reproducible `build.sh`
  (download, SHA-256 verification, cross-build, test staging), the guest
  test runner and QEMU driver, and the captured serial-console log of
  the 101/101 run.
