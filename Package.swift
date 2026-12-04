// swift-tools-version:6.3
//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2017-2022 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import PackageDescription

/// Minimum OS versions for the SotoCore API. Use `@available(SotoCore 8.0, *)` instead of
/// repeating the version list.
let availabilitySettings: [SwiftSetting] = [
    .enableExperimentalFeature("AvailabilityMacro=SotoCore 8.0:macOS 15, iOS 18, tvOS 18, watchOS 11")
]

let swiftSettings: [SwiftSetting] =
    availabilitySettings + [
        .enableUpcomingFeature("ExistentialAny"),
        .enableUpcomingFeature("MemberImportVisibility"),
        .enableUpcomingFeature("InternalImportsByDefault"),
        .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
        .enableExperimentalFeature("Lifetimes"),
    ]

let package = Package(
    name: "soto-core",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
        .tvOS(.v16),
        .watchOS(.v9),
    ],
    products: [
        .library(name: "SotoCore", targets: ["SotoCore"]),
        .library(name: "SotoTestUtils", targets: ["SotoTestUtils"]),
        .library(name: "SotoSignerV4", targets: ["SotoSignerV4"]),
        .library(name: "SotoSignerCloudFront", targets: ["SotoSignerCloudFront"]),
    ],
    traits: [
        "ServiceLifecycleSupport",
        "ConfigurationSupport",
        .default(
            enabledTraits: [
                "ServiceLifecycleSupport",
                "ConfigurationSupport",
            ]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-algorithms.git", from: "1.2.1"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.100.0"),
        .package(url: "https://github.com/apple/swift-atomics.git", from: "1.1.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "5.0.0"..<"6.0.0"),
        .package(url: "https://github.com/apple/swift-distributed-tracing.git", from: "1.3.0"),
        .package(url: "https://github.com/apple/swift-http-types.git", from: "1.8.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.8.0"),
        .package(url: "https://github.com/apple/swift-metrics.git", "1.0.0"..<"3.0.0"),
        .package(url: "https://github.com/apple/swift-nio-ssl.git", from: "2.7.2"),
        .package(url: "https://github.com/apple/swift-nio-transport-services.git", from: "1.13.1"),
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.30.0"),
        .package(url: "https://github.com/jmespath/jmespath.swift.git", from: "1.2.0"),
        .package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.12.0"),
        .package(url: "https://github.com/swiftlang/swift-subprocess", from: "1.0.0"),
        .package(url: "https://github.com/apple/swift-configuration.git", from: "1.0.0", traits: []),
        .package(url: "https://github.com/brokenhandsio/swift-cbor.git", from: "1.0.0-rc.1"),
    ],
    targets: [
        .target(
            name: "SotoCore",
            dependencies: [
                .byName(name: "SotoSignerV4"),
                .byName(name: "SotoXML"),
                .byName(name: "INIParser"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Algorithms", package: "swift-algorithms"),
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "Atomics", package: "swift-atomics"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "Metrics", package: "swift-metrics"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
                .product(name: "_NIOFileSystem", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
                .product(name: "NIOTransportServices", package: "swift-nio-transport-services"),
                .product(name: "NIOFoundationEssentialsCompat", package: "swift-nio"),
                .product(name: "JMESPath", package: "jmespath.swift"),
                .product(name: "Subprocess", package: "swift-subprocess", condition: .when(platforms: [.macOS, .linux])),
                .product(name: "Tracing", package: "swift-distributed-tracing"),
                .product(name: "CBOR", package: "swift-cbor"),
                .product(
                    name: "ServiceLifecycle",
                    package: "swift-service-lifecycle",
                    condition: .when(traits: ["ServiceLifecycleSupport"])
                ),
                .product(
                    name: "Configuration",
                    package: "swift-configuration",
                    condition: .when(traits: ["ConfigurationSupport"])
                ),
            ],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SotoSignerV4",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SotoSignerCloudFront",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "_CryptoExtras", package: "swift-crypto"),
            ],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SotoTestUtils",
            dependencies: [
                .byName(name: "SotoCore"),
                .byName(name: "SotoXML"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "NIO", package: "swift-nio"),
                .product(name: "NIOFoundationEssentialsCompat", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOTestUtils", package: "swift-nio"),
            ],
            swiftSettings: availabilitySettings
        ),
        .target(
            name: "SotoXML",
            dependencies: [
                .byName(name: "CSotoExpat")
            ],
            swiftSettings: swiftSettings
        ),
        .target(name: "CSotoExpat", dependencies: []),
        .target(
            name: "INIParser",
            dependencies: [],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SotoCoreTests",
            dependencies: [
                .byName(name: "SotoCore"),
                .byName(name: "SotoTestUtils"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "_NIOFileSystem", package: "swift-nio"),
                .product(name: "InMemoryTracing", package: "swift-distributed-tracing"),
                .product(name: "InMemoryLogging", package: "swift-log"),
                .product(name: "CBOR", package: "swift-cbor"),
            ],
            resources: [
                .copy("Resources/credential-process-test-helper.sh")
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SotoSignerV4Tests",
            dependencies: [
                .byName(name: "SotoSignerV4")
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SotoSignerCloudFrontTests",
            dependencies: [
                .byName(name: "SotoSignerCloudFront"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "_CryptoExtras", package: "swift-crypto"),
                .product(name: "NIOCore", package: "swift-nio"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SotoXMLTests",
            dependencies: [
                .byName(name: "SotoXML"),
                .byName(name: "SotoCore"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "INIParserTests",
            dependencies: [
                .byName(name: "INIParser")
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
