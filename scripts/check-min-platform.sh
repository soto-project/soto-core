#!/bin/bash
##===----------------------------------------------------------------------===##
##
## This source file is part of the Soto for AWS open source project
##
## Copyright (c) 2026 the Soto project authors
## Licensed under Apache License v2.0
##
## See LICENSE.txt for license information
## See CONTRIBUTORS.txt for the list of Soto project authors
##
## SPDX-License-Identifier: Apache-2.0
##
##===----------------------------------------------------------------------===##

# Check that a package declaring `platforms: [.macOS(.v13)]` can depend on SotoCore
# and call it behind `if #available(macOS 15, *)`.
#
# Usage: scripts/check-min-platform.sh [path-to-soto-core] [extra swift build flags...]
# The path defaults to this repository.

set -eu

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
soto_core="$(cd "${1:-$here/..}" && pwd)"
shift || true

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/Sources/App"

cat >"$work/Package.swift" <<EOF
// swift-tools-version:6.3
import PackageDescription

let package = Package(
    name: "min-platform-check",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "$soto_core")],
    targets: [
        .executableTarget(
            name: "App",
            dependencies: [.product(name: "SotoCore", package: "$(basename "$soto_core" | tr '[:upper:]' '[:lower:]')")]
        )
    ]
)
EOF

cat >"$work/Sources/App/main.swift" <<'EOF'
import SotoCore

if #available(macOS 15, *) {
    let client = AWSClient()
    try await client.shutdown()
}
EOF

swift build --package-path "$work" "$@"
echo "SotoCore builds in a package with a macOS 13 minimum."
