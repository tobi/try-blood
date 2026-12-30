#!/usr/bin/env bash
# Blood 0.0.23 + cosmocc 5.1.0. Build both instruction sets from typed Blood
# IR and link them with the matching Cosmopolitan runtime into a single APE.
set -euo pipefail
cd "$(dirname "$0")/.."
cosmo=$(command -v "${COSMOCC:-cosmocc}") || { echo 'set COSMOCC to bin/cosmocc' >&2; exit 1; }
bin=$(dirname "$(realpath "$cosmo")")
export PATH="$bin:$PATH" BLOOD_CPU=generic
blood=$(realpath "$(command -v "${BLOOD:-blood}")")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/src" "$work/.aarch64"
for src in *.blood; do
    case $src in native.blood|*_tests.blood|*_verification.blood) continue ;; esac
    cp "$src" "$work/src/"
done
cp ape/portable.blood.in "$work/src/portable.blood"
sed -i 's/"fcntl"/"fcntl", "try_*"/' "$work/src/package.blood"
cp ape/*.{c,map} "$work/"
cd "$work"
arches=(x86_64 aarch64)
case ${1:-} in
    --linux) arches=(x86_64) ;;
    --linux-arm64) arches=(aarch64) ;;
    '') ;;
    *) echo 'usage: ape/build.sh [--linux|--linux-arm64]' >&2; exit 2 ;;
esac
for arch in "${arches[@]}"; do
    target=$arch-unknown-linux-gnu
    (cd src && "$blood" build --release --target "$target" --emit ir -o "../$arch")
    (
        cd "$arch"
        cc=${CLANG:-$(sed -n 's/^cc-path: //p' MANIFEST.txt)}
        flags=(--target="$target" -Oz -ffp-contract=off -Wno-override-module -ffunction-sections -fdata-sections -fno-pic)
        # Blood cannot combine --emit ir with --lto. Merge unoptimized
        # bitcode first, then run -Oz once across all Blood modules. The
        # final Cosmo link resolves libc and provider symbols.
        merge() {
            sed -i 's/^attributes #0 = { /&minsize optsize /' ./*.ll
            printf "%s\n" ./*.ll | xargs -n1 -P "${JOBS:-6}" "$cc" "${flags[@]}" -Xclang -disable-llvm-passes -flto=full -c -emit-llvm
            ld.lld --lto-emit-llvm -e main --unresolved-symbols=ignore-all ./*.o -o merged.ir
            rm ./*.o
        }
        if [[ $arch == x86_64 ]]; then
            # Force indirect TLS even for IR inputs, then use Cosmo's TLS
            # helpers instead of assuming the ELF thread pointer is in FS.
            # A mov preserves flags; Cosmo TLS helpers do not. Save RFLAGS
            # around each call and forbid red-zone spills under the stack.
            sed -i 's/"target-cpu"="x86-64"/& "indirect-tls-seg-refs" noredzone/g' ./*.ll
            merge
            "$cc" "${flags[@]}" -S -mno-red-zone -x ir merged.ir -o merged.s
            sed -Ei 's/movq[[:space:]]+%fs:0, %(r[a-z0-9]+)/pushfq; call __get_tls_\1; popfq/' ./*.s
            if rg '%fs:' ./*.s; then echo 'unhandled ELF TLS access' >&2; exit 1; fi
            printf '%s\n' ./*.s | xargs -n1 -P "${JOBS:-6}" "$cc" --target="$target" -c
        else
            # Cosmo uses x28 for TLS and x18 is reserved by platform ABIs.
            sed -i 's/"target-cpu"="generic"/& "target-features"="+reserve-x18,+reserve-x28,+neon"/g' ./*.ll
            merge
            "$cc" "${flags[@]}" -c -ffixed-x18 -ffixed-x28 -mno-outline-atomics -x ir merged.ir -o merged.o
        fi
    )
    obj=blood.o
    if [[ $arch == aarch64 ]]; then obj=.aarch64/blood.o; fi
    "$arch-linux-cosmo-ld" -r "$arch"/*.o -o combined.o
    "$arch-linux-cosmo-objcopy" --redefine-syms=runtime.map combined.o "$obj"
    fixupobj "$obj"
    if "$arch-linux-cosmo-nm" -u "$obj" | rg ' (syscall|epoll_\w+|eventfd|signalfd|ioctl)$'; then
        echo 'unexpected platform dependency' >&2; exit 1
    fi
done
flags=(-Oz -Wall -Wextra -Werror "-Wl,--gc-sections")
if [[ ${#arches[@]} == 1 ]]; then
    output=try-cosmo
    if [[ $arch == aarch64 ]]; then output=try-cosmo-arm64; fi
    "$arch-unknown-cosmo-cc" -moptlinux "${flags[@]}" -o linked.dbg "$obj" platform.c runtime.c tty.c
    "$arch-linux-cosmo-strip" -o "$output" linked.dbg
    # optlinux on ARM inherits Cosmo's multi-OS FreeBSD marker.
    "$arch-linux-cosmo-elfedit" --output-osabi none "$output"
    zipcopy linked.dbg "$output"
else
    output=try.com
    # Keep the WinMain stack clear of Wine 11's DLL mapping range.
    cosmocc -mtiny -Wl,--defsym=ape_stack_vaddr=0x600000000000 "${flags[@]}" -o "$output" blood.o platform.c runtime.c tty.c
    # Use the same linked x86-64 image, without the Unix/ARM loaders.
    apelink -V pe -s -o try-windows-x86_64.exe "$output.dbg"
    mv -fT try-windows-x86_64.exe "$OLDPWD/try-windows-x86_64.exe"
fi
chmod 755 "$output"
mv -fT "$output" "$OLDPWD/$output"
