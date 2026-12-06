#!/bin/bash
# Local verification on a machine without Xcode.
#
# `swift build` / `swift test` need a complete toolchain: SwiftPM's
# PackageDescription module and XCTest ship with Xcode. On a bare Command Line
# Tools install neither exists, so this script compiles each library into a
# static module directly with swiftc and runs its probe.
#
# CI (macOS runner with full Xcode) runs `swift test` for both packages and
# `xcodebuild` for the app; this script is the bare-machine equivalent.
set -u
set -o pipefail
cd "$(dirname "$0")/.." || exit 1

STATUS=0
OUT="${TMPDIR:-/tmp}/levee-verify"
rm -rf "$OUT"
mkdir -p "$OUT"

step() {
  local label="$1"; shift
  echo "── $label"
  if "$@" 2>&1 | sed 's/^/   /'; then
    :
  else
    echo "   FAILED"
    STATUS=1
  fi
}

# build_module <module-name> <out-dir> <sources...>
build_module() {
  local name="$1" dir="$2"; shift 2
  swiftc -O -emit-module -emit-library -static \
         -module-name "$name" -o "$dir/lib$name.a" "$@" || return 1
  return 0
}

# run_probe <module-name> <out-dir> <probe-source> <binary-name>
run_probe() {
  local name="$1" dir="$2" source="$3" bin="$4"
  swiftc -O -I "$dir" -L "$dir" -l"$name" -o "$dir/$bin" "$source" || return 1
  "$dir/$bin"
}

echo "swift: $(swift --version 2>&1 | head -1)"
echo

MC_SRC=Packages/MarkdownCore/Sources/MarkdownCore
MC_PROBE=Packages/MarkdownCore/Sources/MarkdownProbe/main.swift
step "MarkdownCore: compile" build_module MarkdownCore "$OUT" $MC_SRC/*.swift
step "MarkdownCore: invariants" run_probe MarkdownCore "$OUT" "$MC_PROBE" markdown-probe
echo

VK_SRC=Packages/VaultKit/Sources/VaultKit
VK_PROBE=Packages/VaultKit/Sources/VaultProbe/main.swift
step "VaultKit: compile" build_module VaultKit "$OUT" $VK_SRC/*.swift
step "VaultKit: invariants (incl. byte round trip)" run_probe VaultKit "$OUT" "$VK_PROBE" vault-probe
echo

if [ "$STATUS" -eq 0 ]; then
  echo "RESULT: all local checks passed"
else
  echo "RESULT: failures above"
fi
exit "$STATUS"
