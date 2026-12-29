#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# With Xcode installed, `swift test` finds Swift Testing on its own.
# Command Line Tools alone ships Testing.framework outside the default search
# paths; point both the compiler and the dynamic loader at it.
DEV_DIR="$(xcode-select -p)"
FLAGS=()
if [[ "$DEV_DIR" == *CommandLineTools* ]]; then
  FRAMEWORK_DIR="$DEV_DIR/Library/Developer/Frameworks"
  INTEROP_DIR="$DEV_DIR/Library/Developer/usr/lib"
  if [[ -d "$FRAMEWORK_DIR/Testing.framework" ]]; then
    FLAGS+=(-Xswiftc -F -Xswiftc "$FRAMEWORK_DIR")
    FLAGS+=(-Xlinker -rpath -Xlinker "$FRAMEWORK_DIR")
    FLAGS+=(-Xlinker -rpath -Xlinker "$INTEROP_DIR")
  fi
fi

if [ "${#FLAGS[@]}" -gt 0 ]; then
  exec swift test "${FLAGS[@]}" "$@"
else
  exec swift test "$@"
fi
