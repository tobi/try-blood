blood := env('BLOOD', 'blood')

build:
    BLOOD_CPU=generic "{{blood}}" build --release --opt z --lto full -o try
    chmod 755 try

check:
    "{{blood}}" check
    "{{blood}}" lint
    "{{blood}}" test --release

verify: check build
    bash tests/integration.sh ./try
    uv run --no-project tests/terminal.py ./try

cosmo:
    BLOOD_CPU=generic ./cosmo.sh
    bash tests/integration.sh ./try-cosmo
    uv run --no-project tests/terminal.py ./try-cosmo

# --seeds selects only parameterized tests. Run the complete suite separately.
stress:
    #!/usr/bin/env bash
    set -eu
    export BLOOD_NO_VERDICT_CACHE=1
    "{{blood}}" test
    "{{blood}}" test --release --seeds 4096
    for mode in --asan --ubsan --guard --guard=underflow; do
        "{{blood}}" test "$mode"
        "{{blood}}" test "$mode" --seeds 128
    done

ape:
    ./ape/build.sh
    bash tests/integration.sh ./try.com
    uv run --no-project tests/terminal.py ./try.com

arm:
    bash tests/arm.sh

verify-all: verify stress cosmo ape arm

linux-arm:
    ./ape/build.sh --linux-arm64
    bash tests/linux-arm.sh

macos:
    bash release/macos.sh

# Build only; publication is a separate step. Use a clean checkout.
release: verify-all linux-arm macos
    install -m755 try-cosmo dist/try-linux-x86_64
    install -m755 try-cosmo-arm64 dist/try-linux-arm64
    install -m755 try.com try-windows-x86_64.exe dist/
    cd dist && sha256sum try-linux-arm64 try-linux-x86_64 try-macos-arm64 try-macos-x86_64 try-windows-x86_64.exe try.com > SHA256SUMS
