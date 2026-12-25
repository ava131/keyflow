#!/bin/zsh
set -eu
cd "$(dirname "$0")"
mkdir -p .build
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/private/tmp}/keyflow-swift-modules"
swiftc Sources/Patch.swift Sources/Watcher.swift Tests/Tests.swift -o .build/tests
swiftc Sources/{Overlay,Patch,Watcher,Player,Attachment,Activity,Projects,AgentFeed,AgentLog,Visibility}.swift Tests/Playback.swift -o .build/playback-test
swiftc Sources/{Overlay,Patch,Watcher,Player,Attachment,Activity,Projects,AgentFeed,AgentLog,Visibility}.swift Tests/Discovery.swift -o .build/discover
swiftc Sources/{Overlay,Patch,Watcher,Player,Attachment,Activity,Projects,AgentFeed,AgentLog,Visibility}.swift Tests/Commands.swift -o .build/commands
.build/commands
.build/discover
.build/tests
.build/playback-test
