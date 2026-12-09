//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2017-2026 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import AsyncHTTPClient
import Testing

@testable import SotoCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

@Suite("InstanceMetaDataClient endpoint resolution", .serialized)
struct InstanceMetaDataEndpointTests {
    @available(SotoCore 8.0, *)
    @Test func defaultsToIPv4() {
        #expect(InstanceMetaDataClient.resolveHost(endpoint: nil, mode: nil) == InstanceMetaDataClient.Host)
        #expect(InstanceMetaDataClient.resolveHost(endpoint: nil, mode: "IPv4") == InstanceMetaDataClient.Host)
    }

    @available(SotoCore 8.0, *)
    @Test func ipv6ModeSelectsIPv6Address() {
        #expect(InstanceMetaDataClient.resolveHost(endpoint: nil, mode: "IPv6") == "http://[fd00:ec2::254]")
        #expect(InstanceMetaDataClient.resolveHost(endpoint: nil, mode: "ipv6") == "http://[fd00:ec2::254]")
    }

    @available(SotoCore 8.0, *)
    @Test func unknownModeFallsBackToIPv4() {
        #expect(InstanceMetaDataClient.resolveHost(endpoint: nil, mode: "bogus") == InstanceMetaDataClient.Host)
    }

    @available(SotoCore 8.0, *)
    @Test func explicitEndpointOverridesMode() {
        #expect(InstanceMetaDataClient.resolveHost(endpoint: "http://localhost:1234", mode: "IPv6") == "http://localhost:1234")
        #expect(InstanceMetaDataClient.resolveHost(endpoint: "http://[fd00:ec2::254]/", mode: nil) == "http://[fd00:ec2::254]")
    }

    @available(SotoCore 8.0, *)
    @Test func invalidEndpointIsIgnored() {
        #expect(InstanceMetaDataClient.resolveHost(endpoint: "not a url", mode: "IPv6") == "http://[fd00:ec2::254]")
        #expect(InstanceMetaDataClient.resolveHost(endpoint: "", mode: nil) == InstanceMetaDataClient.Host)
    }

    @available(SotoCore 8.0, *)
    @Test func ipv6HostBuildsValidRequestURLs() throws {
        let host = InstanceMetaDataClient.resolveHost(endpoint: nil, mode: "IPv6")
        let url = try #require(URL(string: "\(host)\(InstanceMetaDataClient.TokenUri)"))
        // `URL.host` drops the brackets of an IPv6 literal. macOS and Linux (Amazon Linux 2023) return the same value.
        #expect(url.host == "fd00:ec2::254")
    }

    @available(SotoCore 8.0, *)
    @Test func defaultInitUsesEnvironmentVariables() throws {
        Environment.set("IPv6", for: InstanceMetaDataClient.EndpointModeEnvironmentName)
        defer { Environment.unset(name: InstanceMetaDataClient.EndpointModeEnvironmentName) }
        Environment.unset(name: InstanceMetaDataClient.EndpointEnvironmentName)
        let httpClient = HTTPClient(eventLoopGroupProvider: .singleton)
        defer { try? httpClient.syncShutdown() }

        let client = InstanceMetaDataClient(httpClient: httpClient)
        #expect(client.host == "http://[fd00:ec2::254]")

        Environment.set("http://localhost:1234", for: InstanceMetaDataClient.EndpointEnvironmentName)
        defer { Environment.unset(name: InstanceMetaDataClient.EndpointEnvironmentName) }
        let overridden = InstanceMetaDataClient(httpClient: httpClient)
        #expect(overridden.host == "http://localhost:1234")
    }
}
