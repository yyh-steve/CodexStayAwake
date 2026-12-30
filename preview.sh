#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
xcrun swiftc -swift-version 5 -D GUARD_TEST -parse-as-library Sources/*.swift Tests/Preview.swift -o .build/render-previews
.build/render-previews

# Use the reviewed example and the same icon generator as the app.
mkdir -p .build/showcase.iconset
xcrun swift -swift-version 5 BuildTools/AppIcon.swift .build/showcase.iconset
xcrun swift -swift-version 5 BuildTools/Showcase.swift
