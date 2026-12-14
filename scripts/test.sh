#!/bin/bash
# Runs the unit tests. With only the Command Line Tools installed, the Swift Testing macro plugin
# lives outside the compiler's default search path, so point the compiler at it.
set -euo pipefail
cd "$(dirname "$0")/.."
PLUGINS="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [[ -d "$PLUGINS" ]]; then
  exec swift test -Xswiftc -plugin-path -Xswiftc "$PLUGINS" "$@"
else
  exec swift test "$@"
fi
