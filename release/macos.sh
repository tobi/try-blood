#!/usr/bin/env bash
# Blood 0.0.23 (304e45c1), LLVM + LLD 23.1.7. Darwin runtime uses macOS 15's os_sync API.
set -euo pipefail
export BLOOD_CPU=generic LC_ALL=C
cd "$(dirname "$0")/.."
root=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/src" "$work/out"
cp ./*.blood "$work/src/"
cd "$work"
curl -fsSL https://raw.githubusercontent.com/ziglang/zig/0.14.1/lib/libc/darwin/libSystem.tbd -o libSystem.tbd
echo 'cdb2217019505764ef1c0ede11f4702e5cbc8900aae7759bd08aed08ba5e6b33  libSystem.tbd' | sha256sum -c -
for arch in arm64 x86_64; do
    target=${arch/arm64/aarch64}-apple-darwin
    (cd "$work/src" && "${BLOOD:-blood}" build --release --target "$target" --emit ir -o "../$arch")
    (
        cd "$work/$arch"
        cc=$(sed -n 's/^cc-path: //p' MANIFEST.txt)
        sed -i 's/^attributes #0 = { /&minsize optsize /' ./*.ll
        llvm-link ./*.ll -o linked.bc
        "$cc" -target "$arch-apple-macosx15.0" -Oz -ffp-contract=off -Wno-override-module -c linked.bc -o linked.o
        bin=../out/try-macos-$arch
        ld64.lld -Z -syslibroot "$work" -arch "$arch" -platform_version macos 15.0 15.0 -dead_strip -adhoc_codesign -S -x linked.o "$work/libSystem.tbd" -o "$bin"
        chmod 755 "$bin"
        file "$bin"
        llvm-objdump --macho --dylibs-used "$bin"
        uv run --no-project "$root/release/verify_macho.py" "$bin" "$arch"
    )
done
mkdir -p "$root/dist"
mv "$work/out/"* "$root/dist/"
