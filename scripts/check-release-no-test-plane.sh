#!/usr/bin/env bash
# Fails if a release binary contains test-only code (step 10 / step 21).
#
# Test-only code lives behind `#if TESTING`, which Package.swift defines only
# for debug builds. This script looks for markers of that code in the release
# binary, so a missing `#if` or a wrong build flag is caught in CI.
#
# Usage: scripts/check-release-no-test-plane.sh <path-to-release-binary>
set -euo pipefail

bin="${1:?usage: $0 <release-binary>}"
[[ -f "$bin" ]] || { echo "binary not found: $bin" >&2; exit 2; }

# Markers that must only appear in TESTING builds:
#   _test               route prefix of the test control plane (/_test/reset, ...)
#   TestControlPlane    protocol for injectable seed and clock
#   TestAuthProvider    test-only sign-in that bypasses Apple
markers='_test/|"_test"|TestControlPlane|TestAuthProvider'

if strings -a "$bin" | grep -E -n "$markers"; then
    echo "FAIL: release binary contains test-only code (see matches above)" >&2
    exit 1
fi
echo "OK: no test-only markers in $bin"
