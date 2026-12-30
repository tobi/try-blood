#!/usr/bin/env bash
# Exercise the standalone ELF without registering a system binfmt handler.
set -euo pipefail
cd "$(dirname "$0")/.."
export QEMU_ARM="${QEMU_ARM:-qemu-aarch64}"
export ARM_BIN="$PWD/try-cosmo-arm64"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export ARM_WRAPPER="$tmp/arm"
cat >"$ARM_WRAPPER" <<'EOF'
#!/usr/bin/env bash
set -eo pipefail
if [[ ${1:-} == init ]]; then
    # Re-enter QEMU on the host for calls made by the generated shell function.
    "$QEMU_ARM" -cpu cortex-a53 "$ARM_BIN" "$@" | while IFS= read -r line; do
        printf '%s\n' "${line//"$ARM_BIN"/"$ARM_WRAPPER"}"
    done
else
    exec "$QEMU_ARM" -cpu cortex-a53 "$ARM_BIN" "$@"
fi
EOF
chmod +x "$ARM_WRAPPER"
"$QEMU_ARM" -cpu cortex-a53 "$ARM_BIN" init bash | rg -F "$ARM_BIN" >/dev/null
bash tests/integration.sh "$ARM_WRAPPER"
uv run --no-project tests/terminal.py "$ARM_WRAPPER"
