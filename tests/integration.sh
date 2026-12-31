#!/usr/bin/env bash
# The quotes and backslashes are literal test data; the nested programs
# deliberately expand variables in the shell under test.
# shellcheck disable=SC2089,SC2090,SC2016
# No network, user config, or persistent Git checkouts.
set -euo pipefail
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" GIT_CONFIG_NOSYSTEM=1
cd "$tmp"
root="$tmp/tries ' \ \$(touch bad)"
export root bin
for sh in bash zsh; do
    command -v "$sh" >/dev/null || continue
    SHELL=$sh "$sh" -ec '
        source <("$bin" init "$SHELL" "$root")
        try --and-keys ENTER "two words" >/dev/null
        test "$PWD" = "$root/$(date +%F)-two-words"
        test "$(try list two | cat)" = "$(date +%F)-two-words"
        test "$(try --version)" = "try 0.5.1"
        try --and-keys CTRL-R,new,ENTER two-words >/dev/null 2>&1
        test "$PWD" = "$root/$(date +%F)-new"
        cd "$HOME"
        try --and-keys CTRL-D,ENTER,YES,ENTER cd new 2>/dev/null
        test "$PWD" = "$HOME"
        test ! -e "$root/$(date +%F)-new"
        if try --and-keys ESC 2>/dev/null; then exit 1; fi
        try exec new temporary >"$HOME/preview"
        test ! -e "$root/$(date +%F)-temporary"
        try new temporary >"$HOME/out"
        test ! -s "$HOME/out"
        try remove temporary --and-keys YES,ENTER
        test "$PWD" = "$root"
        test ! -e "$HOME/bad"
    '
    echo "$sh wrapper OK"
done
if command -v fish >/dev/null; then
    SHELL=fish fish --no-config -c '
        $bin init fish "$root" | source
        try exec new fish >"$HOME/preview"; or exit 1
        test ! -e "$root/"(date +%F)"-fish"; or exit 1
        try --and-keys ENTER fish >/dev/null; or exit 1
        test "$PWD" = "$root/"(date +%F)"-fish"; or exit 1
        try list fish | string match -q (date +%F)"-fish"; or exit 1
        test (try --version) = "try 0.5.1"; or exit 1
        cd "$HOME"
        try --and-keys CTRL-D,ENTER,YES,ENTER fish 2>/dev/null; or exit 1
        test "$PWD" = "$HOME"; or exit 1
        test ! -e "$root/"(date +%F)"-fish"; or exit 1
    '
    echo 'fish wrapper OK'
fi
for zone in Pacific/Auckland America/Los_Angeles; do
    today=$(TZ=$zone date +%F)
    script=$(TZ=$zone "$bin" exec --path "$root" clone https://example.org/user/repo.git)
    [[ $script == *"$today-user-repo"* ]]
done
# Nothing runs until the shell receives a successful script. Even listing,
# cancellation and creation previews must leave a missing root absent.
newroot="$tmp/channel"
cli=("$bin" exec --path "$newroot")
SHELL=/bin/zsh "$bin" --path "$newroot" >out
[[ $(<out) == *'hooked into your shell'* && $(<out) == *'try init zsh'* ]]
if "$bin" --path "$newroot" new demo >out; then exit 1; fi
"${cli[@]}" list >out
test ! -s out
if "${cli[@]}" --and-keys ESC >out 2>/dev/null; then exit 1; fi
test ! -s out
"${cli[@]}" new demo >script
[[ $(<script) == '# if you can read this'* && $(<script) == *'try init bash'* ]]
test ! -e "$newroot"
sh -n script
bash script
target="$newroot/$(date +%F)-demo"
test -d "$target"
touch -t 200001010000 "$target"
"${cli[@]}" --and-keys ENTER >script
test "$(stat -c %Y "$target")" = "$(date -d '2000-01-01' +%s)"
"${cli[@]}" rename demo renamed >script
test -d "$target"
if "${cli[@]}" remove demo --and-keys NO,ENTER >out 2>/dev/null; then exit 1; fi
test ! -s out
if "$bin" --path "$newroot" remove demo --and-keys YES,ENTER >out; then exit 1; fi
"${cli[@]}" remove demo --and-keys YES,ENTER >script
[[ $(<script) == '# '* && $(<script) == *'rm -rf'* ]]
"${cli[@]}" --and-keys CTRL-D,ENTER,YES,ENTER >script
[[ $(<script) == *'rm -rf'* ]]
test -d "$target"
"${cli[@]}" remove demo --and-keys YES,ENTER --script-fd=7 7>script >out
test ! -s out
test -d "$target"
bash script
test ! -e "$target"
echo 'unhooked operations are read-only, including confirmed removal'

# Shell data and script channels cannot be confused, even by hostile names.
mkdir "$newroot/touch BAD"
"${cli[@]}" list --script-fd=7 7>script >out
test ! -s script
test "$(cat out)" = 'touch BAD'
# shellcheck disable=SC1090
source <("$bin" init bash "$newroot")
try list >out
test ! -e BAD
try remove 'touch BAD' --and-keys YES,ENTER
if try new blocked --script-fd=7 7>script 2>/dev/null; then exit 1; fi
test ! -e "$newroot/$(date +%F)-blocked"
mkdir -p "$tmp/target" "$newroot/tree/sub"
touch "$tmp/target/safe"
ln -s "$tmp/target" "$newroot/link"
ln -s "$tmp/target" "$newroot/tree/sub/outside"
try remove link --and-keys YES,ENTER
test ! -L "$newroot/link"
try remove tree --and-keys YES,ENTER
test ! -e "$newroot/tree"
test -f "$tmp/target/safe"
mkdir "$newroot/a" "$newroot/b"
"${cli[@]}" --and-keys CTRL-D,DOWN,CTRL-D,ENTER,YES,ENTER >script
rmdir "$newroot/b"
if bash script; then exit 1; fi
test -d "$newroot/a"
try new demo
if try new demo 2>err; then exit 1; fi
cd "$tmp"
try rename demo renamed
test "$PWD" = "$newroot/$(date +%F)-renamed"
cd "$tmp"
mkdir "$newroot/2000-01-01-renamed"
if try remove renamed --and-keys YES,ENTER 2>/dev/null; then exit 1; fi
test -d "$newroot/2000-01-01-renamed"
echo 'data isolation, collisions, preflight, rename and symlinks OK'

repo="$tmp/git source"
git init -q "$repo"
git -C "$repo" -c user.name=Test -c user.email=test@example.org commit --allow-empty -qm initial
"${cli[@]}" clone "$repo" local >script
test ! -e "$newroot/$(date +%F)-local"
try clone "$repo" local >/dev/null
test -d "$newroot/$(date +%F)-local/.git"
"${cli[@]}" worktree "$repo" topic >script
test ! -e "$newroot/$(date +%F)-topic"
try worktree "$repo" topic >/dev/null
test -f "$newroot/$(date +%F)-topic/.git"
(cd "$repo" && try . topic >/dev/null)
test -f "$newroot/$(date +%F)-topic-2/.git"
if "${cli[@]}" clone "$repo" ../escape >/dev/null 2>&1; then exit 1; fi
cd "$tmp"
mkdir "$tmp/bin"
printf '%s\n' '#!/bin/sh' 'touch git-started' 'exit 42' >"$tmp/bin/git"
chmod +x "$tmp/bin/git"
PATH="$tmp/bin:$PATH" "${cli[@]}" clone "$repo" preview >script
test ! -e git-started
if PATH="$tmp/bin:$PATH" try clone "$repo" preview; then exit 1; fi
test -e git-started
test "$PWD" = "$tmp"
for zone in Pacific/Kiritimati America/Los_Angeles; do
    (TZ=$zone try --path "$tmp/$zone" new dated && test "$PWD" = "$tmp/$zone/$(TZ=$zone date +%F)-dated")
done
echo 'shell-only Git, worktrees, failure propagation and local dates OK'

# The read-only fast paths must never leak control sequences or shell code.
SHELL=/bin/fish "$bin" >out
[[ $(<out) != *$'\033'* && $(<out) == *'command try init fish'* ]]
NO_COLOR=1 "$bin" --color >out
[[ $(<out) == *$'\033['* ]]
fast="$tmp/fast"
mkdir -p "$fast/2020-01-01-orbit/sub" "$fast/orbital" "$fast/sky-orbit-blue"
touch -t 200001010000 "$fast/2020-01-01-orbit"
touch -t 200101010000 "$fast/sky-orbit-blue"
# shellcheck disable=SC1090
source <("$bin" init bash "$fast")
test "$(try list orbit --limit 1)" = 2020-01-01-orbit
test "$(try path orbit)" = "$fast/2020-01-01-orbit"
test "$(try list --paths blue sky)" = "$fast/sky-orbit-blue"
"$bin" exec --path "$fast" --color path orbit --script-fd=3 3>script >out
test ! -s script
test "$(cat out)" = "$fast/2020-01-01-orbit"
if try go unmatched-query 2>err; then exit 1; fi
test ! -e "$fast/$(date +%F)-unmatched-query"
try go orbit
test "$PWD" = "$fast/2020-01-01-orbit"
cd sub
try -
test "$PWD" = "$fast/orbital"
try --and-keys TAB,ENTER orbit
test "$PWD" = "$fast/$(date +%F)-orbit"
echo 'ranked jumps, previous, data isolation, limits and quick creation OK'
