#!/bin/bash
set -euo pipefail
APP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLAN=0
if [[ "${1:-}" == "--plan" ]]; then PLAN=1; shift; fi
MODE="${1:-run}"
if [[ $# -gt 0 ]]; then shift; fi
case "$MODE" in run|--verify|--build|--preview|--logs|--telemetry|--debug) ;; *) echo "Unknown mode: $MODE" >&2; exit 2;; esac
cd "$APP_ROOT"
STOP=1
if [[ "$MODE" == "--build" ]]; then STOP=0; fi
if (( PLAN )); then
    printf '{"mode":"%s","stops_process":%d,"writes":[".build","dist"]}\n' "$MODE" "$STOP"
    exit 0
fi
if (( STOP )); then pkill -x AvailableTime >/dev/null 2>&1 || true; fi
mkdir -p .build/native
export CLANG_MODULE_CACHE_PATH="$APP_ROOT/.build/NativeModules"
xcrun clang -arch arm64 -arch x86_64 -fobjc-arc -fmodules -O2 -Wall -Wextra -Wno-unused-parameter \
    -mmacosx-version-min=14.0 -framework Cocoa -framework QuartzCore \
    -I SourcesNative SourcesNative/TimeCore.m SourcesNative/TimeUI.m SourcesNative/main.m \
    -o .build/native/AvailableTime
APP_BUNDLE="$APP_ROOT/dist/余时.app"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp .build/native/AvailableTime "$APP_BUNDLE/Contents/MacOS/AvailableTime"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
if [[ ! -f "$APP_ROOT/dist/AppIcon.icns" ]]; then
    mkdir -p "$APP_ROOT/dist/AppIcon.iconset"
    .build/native/AvailableTime --make-icon "$APP_ROOT/dist/AppIcon.png"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$APP_ROOT/dist/AppIcon.png" --out "$APP_ROOT/dist/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z "$double" "$double" "$APP_ROOT/dist/AppIcon.png" --out "$APP_ROOT/dist/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$APP_ROOT/dist/AppIcon.iconset" -o "$APP_ROOT/dist/AppIcon.icns"
fi
cp "$APP_ROOT/dist/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP_BUNDLE/Contents/Resources/"
plutil -lint "$APP_BUNDLE/Contents/Info.plist"
codesign --force --sign - --identifier com.lishangrong.availabletime "$APP_BUNDLE"
python3 -I -B script/check.py package "$APP_BUNDLE"
case "$MODE" in
    --build) ;;
    --preview) open -g -n "$APP_BUNDLE" --args --preview-clock=2026-10-25T17:20:00+08:00 --show-panel "$@" ;;
    --debug) lldb -- "$APP_BUNDLE/Contents/MacOS/AvailableTime" "$@" ;;
    *)
        open -g -n "$APP_BUNDLE" --args "$@"
        if [[ "$MODE" == "--verify" ]]; then sleep 2; pgrep -x AvailableTime; fi
        if [[ "$MODE" == "--logs" || "$MODE" == "--telemetry" ]]; then
            /usr/bin/log stream --level info --style compact --predicate 'subsystem == "com.lishangrong.availabletime"'
        fi
        ;;
esac
