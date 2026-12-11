#!/bin/sh
# Cross-build libsodium 1.0.22 for QNX 8.0 x86_64 with the SDP toolchain.
# Usage: QNX_SDP=/path/to/qnx800 ./build.sh
set -eu

VERSION=1.0.22
SHA256=adbdd8f16149e81ac6078a03aca6fc03b592b89ef7b5ed83841c086191be3349
TARBALL="libsodium-${VERSION}.tar.gz"
URL="https://download.libsodium.org/libsodium/releases/${TARBALL}"
: "${QNX_SDP:?set QNX_SDP to your SDP 8.0 directory (contains qnxsdp-env.sh)}"
JOBS="${JOBS:-2}"

cd "$(dirname "$0")"
mkdir -p build stage

if [ ! -f "build/${TARBALL}" ]; then
    curl -fL -o "build/${TARBALL}" "$URL"
fi
echo "${SHA256}  build/${TARBALL}" | sha256sum -c -

if [ ! -d "build/libsodium-${VERSION}" ]; then
    tar -xzf "build/${TARBALL}" -C build
fi

# SDP environment. If your license lives outside $HOME/.qnx, export
# QNX_CONFIGURATION / QNX_CONFIGURATION_EXCLUSIVE before running this.
. "${QNX_SDP}/qnxsdp-env.sh"

cd "build/libsodium-${VERSION}"
CC="qcc -Vgcc_ntox86_64" AR=ntox86_64-ar RANLIB=ntox86_64-ranlib \
STRIP=ntox86_64-strip NM=ntox86_64-nm \
./configure --host=x86_64-pc-nto-qnx8.0.0 --prefix=/usr/local --disable-ssp
make -j"${JOBS}"

# Build all upstream test programs (names derived from *.exp files).
TESTS=$(cd test/default && ls *.exp | sed 's/\.exp$//')
make -C test/default -j"${JOBS}" ${TESTS}

# Stage library + tests + expected outputs for the QEMU data partition.
cd ../..
cp "build/libsodium-${VERSION}/src/libsodium/.libs/libsodium.so.26.4.0" \
   stage/libsodium.so.26
: > stage/tests.list
for t in ${TESTS}; do
    cp "build/libsodium-${VERSION}/test/default/.libs/${t}" "stage/${t}"
    cp "build/libsodium-${VERSION}/test/default/${t}.exp" "stage/${t}.exp"
    echo "${t}" >> stage/tests.list
done
cp qemu/run-tests.sh stage/run-tests.sh

echo "Done. Library: build/libsodium-${VERSION}/src/libsodium/.libs/"
echo "Staged test payload in stage/ ($(wc -l < stage/tests.list) tests)."
