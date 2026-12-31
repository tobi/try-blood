# try — a Blood implementation

An inline fuzzy picker for short-lived project directories, based on [tobi/try-cli](https://github.com/tobi/try-cli/tree/1a0bc44). Like [tobi/try](https://github.com/tobi/try), the binary **prints shell scripts**. It can read your workspaces and run the picker, but it never creates, touches, renames, deletes or clones a workspace itself. Only the activated shell executes the suggested actions.

https://github.com/user-attachments/assets/06daf97b-3cb0-4131-b103-01d3747999b2

## Get started

Download a binary from [the latest release](https://github.com/tobi/try-blood/releases/latest). On macOS 15 or later, choose `try-macos-arm64` (Apple Silicon) or `try-macos-x86_64` (Intel). On Linux, choose `try-linux-arm64` or `try-linux-x86_64`. `try.com` is the portable alternative for both architectures. Each release includes `SHA256SUMS`.

For example, from your download directory on Apple Silicon:

```sh
mkdir -p ~/.local/bin
install -m 755 try-macos-arm64 ~/.local/bin/try
```

With `~/.local/bin` on PATH, run the line for your shell. Put that line in your shell config to activate it in every new session:

```sh
source <(command try init zsh)    # Zsh
source <(command try init bash)   # Bash
command try init fish | source    # Fish 4.1+
```

Without the hook, `try` shows [setup for your shell](docs/activation.png) and exits without taking over the terminal. With the hook, `try` opens the picker. `try init` prints a function and never edits your config. It pins the executable and root to absolute paths. Set a custom root with `command try init zsh ~/scratch`, or pass `--path DIR` to any invocation. The default is `~/src/tries`.

**Upgrading from 0.2:** replace any saved `--cd-fd` wrapper with the `init` line above and reload your shell. The old navigation-only protocol is no longer supported.

To build locally, put [Blood](https://github.com/anomalyco/blood) 0.0.23 (`304e45c1`) on PATH or set `BLOOD` to its absolute path. With Clang and `just`, run `just build` for a size-optimized native release (`--opt z --lto full`). For a local checkout replace `command try` with `./try` in the setup line.

## Commands

```sh
try                          # fuzzy picker, most recent first
try redis                    # start with a query
try api redis                # match both words in either order
try -                        # most recent other workspace
try go redis                 # enter the best match; never creates
try path redis               # print its absolute path without touching it
try list --paths --print0    # terminate each path with NUL for xargs -0
try list --paths --limit 5   # five recent absolute paths
try cd new                   # search for a reserved word like “new”
try new two words            # create YYYY-MM-DD-two-words and enter it
try list                     # ranked directory names, one per line
try list redis | head -5     # ordinary pipelines work with the hook
try rename two-words demo    # preserve the date prefix and enter the result
try remove demo              # requires typing YES to confirm
try https://github.com/user/repo.git
try clone git@github.com:user/repo.git demo
try . feature                # shorthand for try worktree feature
try worktree ./repo feature  # explicit Git repository
```

Search prioritizes an exact project name, then prefixes, word starts, substrings and compact subsequences. Date prefixes remain searchable but don’t dominate; recency breaks ties. `try -` skips the current workspace even from a subdirectory, comparing the physical working directory against normalized paths. Symlink aliases can fool this check.

`rename` and `remove` require an exact directory name or a unique suffix after `YYYY-MM-DD-`. They never act on the highest fuzzy match. If ambiguous, use the full name from `try list`. Rename will not replace an existing target. New names allow ASCII letters, numbers, underscores, dots, spaces and hyphens. Spaces and repeated hyphens become one hyphen.

Clones use `YYYY-MM-DD-owner-repo` or `YYYY-MM-DD-name`. Local paths work with `clone`. Worktrees get a numeric suffix on collision. Outside a Git repository `try . feature` creates a plain dated directory. `try ./repo worktree feature` is also supported.

## Picker

![Search results with dated workspaces, highlighted matches and a create row](docs/picker.png)

The header shows your query and result count. The name column is followed by creation date (from the directory name) and time since last use. On narrow screens the date stays with the name. **Tab** jumps between the matches and the green creation row without submitting. **Page Up/Down** move a screen at a time.

Navigate with arrows, Ctrl-P/N or Ctrl-K/J at end of input. Ctrl-A/E, Ctrl-B/F, Ctrl-W, Ctrl-U, Ctrl-K, Delete and Backspace edit the field. Enter visits a match and updates its mtime, or creates the dated directory shown on the new row. Ctrl-R renames the selection. A date prefix is prefilled; Ctrl-U clears it.

Ctrl-D toggles deletion marks. Enter freezes the marked rows in the current filtered results, including offscreen rows. Scroll the review with arrows or Page Up/Down. **In the activated shell, typing `YES` and pressing Enter permanently removes those directories and their contents.** In a preview it only prints the proposed removal script. A marked directory symlink is unlinked, not traversed. Esc or Ctrl-C backs out of a dialog, clears marks, then cancels. Set `NO_COLOR` or pass `--no-colors` to disable styling. `--color` forces it even on a pipe. In auto mode setup/help check stdout, snapshots check stderr, and the live picker uses its controlling terminal. Data and shell scripts never receive styling.

The picker uses `/dev/tty` and up to 16 rows of the normal screen. It redraws from its starting line instead of jumping to the top left or switching to an alternate buffer. Resize, fragmented UTF-8 and escape sequences, bracketed paste, and terminal restoration are handled in `terminal.blood` and `keys.blood`.

## Preview an action

`command try exec` bypasses the hook. The binary accepts workspace commands only after `exec`. Even a confirmed deletion here just prints a script with an activation comment at the top:

```sh
command try exec new demo
command try exec remove demo
command try exec list
```

The hook passes explicit `exec` and `init` requests through unchanged. Otherwise it calls `try exec` for you. The picker and subcommands produce typed requests in `operations.blood`; `scripts.blood` turns those into quoted shell commands. Only the shell creates the root, updates timestamps, calls Git, or applies changes. Git is needed for clones and worktrees.

The hook in `hook.blood` captures scripts on a separate descriptor (`--script-fd=3`) and evaluates only a successful, nonempty script. Directory listings, help and version are ordinary stdout, never code. Diagnostics and cancellation go to stderr. **Do not replace the hook with a blanket `eval` of stdout**: directory names are untrusted data. The hook must point to a binary you trust.

## Portable build

`try.com` is a single Cosmopolitan Actually Portable Executable containing both x86-64 and AArch64 code. Use `./try.com` in place of `./try`, including `source <(./try.com init bash)`. Git is still needed for Git operations. On Unix without an APE handler, launch from a shell (`sh ./try.com --help`); direct `execve` from a non-shell program may report `ENOEXEC`. Cosmopolitan can extract its loader to `$TMPDIR` or `$HOME` on first launch. No global installation is required here.

Build on Linux with Blood 0.0.23, Clang and LLD 23, Bash, GNU utilities, ripgrep, and the unpacked Cosmopolitan 5.1.0 toolchain (download and checksum in `cosmo.sh`):

```sh
export COSMOCC=/path/to/cosmocc/bin/cosmocc
just ape             # build and exercise try.com
just arm             # test that same file via qemu-aarch64 -cpu cortex-a53
just cosmo           # static Linux x86-64 ELF: try-cosmo
just linux-arm       # static Linux ARM64 ELF + QEMU tests
just macos           # cross-link both native Mach-O binaries on Linux
just release         # verify and stage binaries + checksums in dist/
```

`main` selects `provide { Backend }`. The `Files`, `System` and `TerminalHost` services in `platform.blood` isolate read-only filesystem access, executable discovery and the terminal. The linear console must be consumed during cleanup. `native.blood` provides standard Blood layers. `ape/build.sh` stages the same application with `ape/portable.blood.in` instead, adding the Cosmo FFI allowlist only in the temporary package. The C code bridges platform layouts and APIs; selection, naming, confirmation, script generation and navigation remain in Blood.

The build merges release Blood LLVM IR with LLD and optimizes for size (`-Oz`) once per architecture. The APE links Cosmopolitan’s `-mtiny` runtime, trading runtime tracing and some throughput for size. It compiles generic Blood LLVM IR for each architecture, adapts thread-local storage (including preserving x86 flags and reserving ARM registers), and remaps generated runtime calls before linking. This is tied to the compiler ABI: review the IR, runtime map and TLS handling when changing compiler versions. The APE, static Linux binaries and Windows PE share the Cosmopolitan provider. The Windows file is linked from the x86-64 image with `apelink -V pe`. The macOS builds use the native Blood provider, LLVM 23 tools (`llvm-link`, `ld64.lld`, `llvm-objdump`) and a checksum-pinned Zig libSystem stub. They are ad hoc signed, not notarized.

The picker prefers a terminal on stdin, stderr or stdout, then falls back to `/dev/tty`. On native macOS, keep at least one of these streams attached to a terminal: `kqueue` can reject the fallback device. The portable provider uses `select` on Unix for ordinary terminal descriptors.

Linux tests run on x86-64 and under QEMU for ARM64. The macOS cross-build checks validate the file format and signature, not runtime behavior. The Windows x86-64 executable is experimental. For the full shell integration on Windows, use the Linux build in WSL: the hooks target Bash, Zsh and Fish, not PowerShell, and require file descriptor 3 to reach the binary. Named time zones use the host zone database when available, otherwise Cosmopolitan's embedded subset.

## Verification

`just verify` runs Blood check, lint, release tests and build, local Git and shell integration, and real pseudo-terminal tests (requires `uv` and Python 3.11+). Bash is required; Zsh and Fish are exercised when installed. Tests use private temporary roots and local repositories. `just stress` adds development tests, 4,096 seeds per generated property in release, and separate complete and 128-seed runs for ASan, UBSan and both guard-page directions. Blood's `--seeds` selects only parameterized tests. `just verify-all` combines these with both Cosmopolitan builds and ARM emulation; set `QEMU_ARM` to override `qemu-aarch64`.

- [State machines and test boundaries](docs/states.md) describes the CLI gate, input decoder, picker, ranking and output protocol.
- `picker_verification.blood` checks production `press` against bounded expectations: 1,311 transitions from 69 browser states, 1,555 delete edit prefixes and 259 rename edit prefixes. Both submit and both cancel keys are checked at every prefix.
- `property_tests.blood` generates fragmented and malformed input, names, queries, catalogs, viewport sizes and confirmations. `files_tests.blood` uses `provide` with `std.sys.MemFs` to verify that script generation leaves workspaces unchanged.
- The integration suite checks preview versus execution (including confirmed deletion), shell quoting, FD isolation, Git, collisions, symlinks and dates. PTYs cover navigation, paste, resize, cancellation, signals, cursor visibility, no screen switching and exact terminal restoration. Under QEMU direct invocations exercise ARM; a generated hook correctly pins the real binary and re-enters the host architecture.

These are tests and bounded model checks, not an unbounded proof. Native sanitizer runs do not instrument the Cosmopolitan executable. Filesystem preflight checks are not transactions; use a trusted workspace root, not one an attacker can modify concurrently.

For deterministic playback without a terminal:

```sh
./try exec --path /tmp/tries --and-keys 'demo,ENTER'
TRY_WIDTH=72 TRY_HEIGHT=14 ./try exec --path /tmp/tries --no-colors --and-exit
```

`--and-exit` renders to stderr and cancels. Neither live nor replay rendering uses absolute cursor-home. Injected keys can be comma-separated symbolic names, literal text, `TYPE=...` or raw key bytes.

The separate C-era compatibility suite is `tobi/try` commit `7e80ab47a26397616a71c20d8678b413c3ab0b38`. It checks the historical interface; assertions about the old layout, glyphs, raw scores, ranking and cursor-home are not targets for the redesigned UI. Run from this directory with a temporary HOME:

```sh
suite=/path/to/try/spec/tests/runner.sh
home=$(mktemp -d)
HOME=$home bash "$suite" "$PWD/try.com"
HOME=$home bash "$suite" "qemu-aarch64 -cpu cortex-a53 ${COSMOCC%/*}/ape-aarch64.elf $PWD/try.com"
```
