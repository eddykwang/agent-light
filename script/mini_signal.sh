#!/usr/bin/env bash
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build_dir="$root_dir/.build/mini-signal-cli"
mkdir -p "$build_dir"
xcrun swiftc -module-cache-path "$build_dir/modules" \
    "$root_dir/Sources/AgentTrafficLights/Services/MiniSignalSerial.swift" \
    "$root_dir/Sources/AgentTrafficLights/Services/MiniSignalFirmwarePackage.swift" \
    "$root_dir/script/mini_signal/main.swift" -o "$build_dir/mini-signal"
exec "$build_dir/mini-signal" "$@"
