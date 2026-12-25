#!/bin/zsh
set -eu
cd "$(dirname "$0")"
app="Keyflow.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/Keyflow.iconset
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/private/tmp}/keyflow-swift-modules"
swiftc -O -target "$(uname -m)-apple-macosx13.0" Sources/*.swift -o .build/Keyflow
mv -f .build/Keyflow "$app/Contents/MacOS/Keyflow"
cp Resources/dsh-events.cjs "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
icon="$app/Contents/Resources/Keyflow.icns"
if [[ ! -s "$icon" || Tests/Icon.swift -nt "$icon" ]]; then
    swift Tests/Icon.swift "$PWD/.build/Keyflow.iconset"
    iconutil -c icns .build/Keyflow.iconset -o "$icon"
fi
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" Keyflow-macOS.zip
