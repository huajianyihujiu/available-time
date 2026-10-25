#!/bin/bash
set -euo pipefail
APP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-run}"
if [[ $# -gt 0 ]]; then shift; fi
case "$MODE" in run|--verify|--build|--preview|--logs|--telemetry|--debug) ;; *) echo "Unknown mode: $MODE" >&2; exit 2;; esac
cd "$APP_ROOT"
if [[ "$MODE" != "--build" ]]; then pkill -x AvailableTime >/dev/null 2>&1 || true; fi
swift build
APP_BUNDLE="$APP_ROOT/dist/余时.app"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$(swift build --show-bin-path)/AvailableTime" "$APP_BUNDLE/Contents/MacOS/AvailableTime"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
if [[ ! -f "$APP_ROOT/dist/AppIcon.icns" ]]; then
    swift script/make_icon.swift "$APP_ROOT/dist"
    iconutil -c icns "$APP_ROOT/dist/AppIcon.iconset" -o "$APP_ROOT/dist/AppIcon.icns"
fi
cp "$APP_ROOT/dist/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
if [[ -f THIRD_PARTY_NOTICES.md ]]; then cp THIRD_PARTY_NOTICES.md "$APP_BUNDLE/Contents/Resources/"; fi
plutil -lint "$APP_BUNDLE/Contents/Info.plist"
codesign --force --sign - --identifier com.lishangrong.availabletime "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"
case "$MODE" in
    --build) ;;
    --preview) open -n "$APP_BUNDLE" --args --preview-clock=2026-10-25T17:20:00+08:00 --show-panel "$@" ;;
    --debug) lldb -- "$APP_BUNDLE/Contents/MacOS/AvailableTime" "$@" ;;
    *)
        open -n "$APP_BUNDLE" --args "$@"
        if [[ "$MODE" == "--verify" ]]; then sleep 2; pgrep -x AvailableTime; fi
        if [[ "$MODE" == "--logs" || "$MODE" == "--telemetry" ]]; then
            /usr/bin/log stream --level info --style compact --predicate 'subsystem == "com.lishangrong.availabletime"'
        fi
        ;;
esac
