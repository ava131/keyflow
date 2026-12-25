#!/bin/zsh
set -eu
cd "$(dirname "$0")"
mkdir -p .build
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/private/tmp}/keyflow-swift-modules"
setopt extendedglob
swiftc -target "$(uname -m)-apple-macosx13.0" Sources/*.swift~Sources/App.swift Tests/Appearance.swift -o .build/appearance-test
.build/appearance-test
