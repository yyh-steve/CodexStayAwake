#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
xcrun swiftc -parse-as-library -swift-version 5 -D GUARD_TEST Sources/{System,Policy}.swift Tests/PolicyTests.swift -o .build/guard-tests
.build/guard-tests
xcrun swiftc -parse-as-library -swift-version 5 -D GUARD_TEST Sources/{System,Policy,TaskPolicy,TurnReader,Report}.swift Tests/FollowTests.swift -o .build/follow-tests
.build/follow-tests
if [[ "${1:-}" == "--lease" ]]; then
    xcrun swiftc -parse-as-library -swift-version 5 -D GUARD_TEST Sources/{System,Policy}.swift Tests/LeaseCheck.swift -o .build/test-lease
    .build/test-lease
    xcrun swiftc -parse-as-library -swift-version 5 -D GUARD_TEST Sources/*.swift Tests/ControllerSmoke.swift -o .build/test-controller
    .build/test-controller
    xcrun swiftc -parse-as-library -swift-version 5 -D GUARD_TEST Sources/*.swift Tests/NetworkTests.swift -o .build/test-network
    .build/test-network
fi
python3 -B Tests/PublicSourceTests.py
