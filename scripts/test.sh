#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clangcache"
export SWIFT_MODULECACHE_PATH="$PWD/.build/modulecache"
export MACPICK_7ZZ="$PWD/tools/7zz-arm64"
mkdir -p .build/clangcache .build/modulecache
swift run --disable-sandbox --cache-path "$PWD/.build/cache" --config-path "$PWD/.build/config" --security-path "$PWD/.build/security" MacPickSelfTest
