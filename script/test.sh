#!/bin/bash
set -euo pipefail
APP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-core}"
case "$MODE" in core|--ui) ;; *) echo "Unknown test mode: $MODE" >&2; exit 2;; esac
cd "$APP_ROOT"
python3 -I -B script/check.py lint
python3 -I -B TestsNative/repository_tests.py
mkdir -p .build/native
export CLANG_MODULE_CACHE_PATH="$APP_ROOT/.build/NativeModules"
xcrun clang -fobjc-arc -fmodules -Wall -Wextra -mmacosx-version-min=14.0 \
    -framework Foundation -I SourcesNative SourcesNative/TimeCore.m TestsNative/core_tests.m \
    -o .build/native/core-tests
.build/native/core-tests
if [[ "$MODE" == "--ui" ]]; then
    xcrun clang -fobjc-arc -fmodules -O2 -Wall -Wextra -Wno-unused-parameter \
        -mmacosx-version-min=14.0 -framework Cocoa -framework QuartzCore -I SourcesNative \
        SourcesNative/TimeCore.m SourcesNative/TimeUI.m TestsNative/line_tests.m \
        -o .build/native/line-tests
    .build/native/line-tests "${2:-.build/native/line-transition-samples.json}"
fi
