#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache"
mkdir -p "$CLANG_MODULE_CACHE_PATH"
configuration="${1:-Debug}"
shift || true
xcodebuild -project GrabIt.xcodeproj -scheme GrabIt -configuration "$configuration" -derivedDataPath .build/xcode CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO ENABLE_DEBUG_DYLIB=NO "$@" build
