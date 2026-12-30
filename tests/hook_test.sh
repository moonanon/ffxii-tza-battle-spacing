#!/usr/bin/env bash
# Assembles the hook with the loader's assembler and runs it against the real game code.
# usage: ASSEMBLE=path/to/assemble LUA=lua5.4 tests/hook_test.sh path/to/FFXII_TZA.exe
# ASSEMBLE is tests/assemble.cpp built against asmjit and asmtk.
set -euo pipefail
cd "$(dirname "$0")/.."
exe=${1:?path to FFXII_TZA.exe}
out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
gcc -O1 -Wall -fPIE -pie -o "$out/harness" tests/hook_harness.c -lm
LUA_PATH="x64/scripts/?.lua" "${LUA:-lua}" -e 'io.write(require("battle_spacing.push_port").stub)' > "$out/stub.s"
labels=$("${ASSEMBLE:?}" 10000000 "$out/stub.bin" bs_hook bs_count bs_orders bs_walk bs_walkers bs_goals bs_lead < "$out/stub.s")
# shellcheck disable=SC2086
timeout 20 "$out/harness" "$exe" "$out/stub.bin" 10000000 $labels
