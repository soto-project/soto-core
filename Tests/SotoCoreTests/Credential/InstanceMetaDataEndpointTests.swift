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

import Testing

@testable import SotoCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

@Suite("InstanceMetaDataClient endpoint resolution")
struct InstanceMetaDataEndpointTests {
    @Test func defaultsToIPv4() {
        #expect(InstanceMetaDataClient.resolveHost(endpoint: nil, mode: nil) == InstanceMetaDataClient.Host)
        #expect(InstanceMetaDataClient.resolveHost(endpoint: nil, mode: "IPv4") == InstanceMetaDataClient.Host)
    }

    @Test func ipv6ModeSelectsIPv6Address() {
        #expect(InstanceMetaDataClient.resolveHost(endpoint: nil, mode: "IPv6") == "http://[fd00:ec2::254]")
        #expect(InstanceMetaDataClient.resolveHost(endpoint: nil, mode: "ipv6") == "http://[fd00:ec2::254]")
    }

    @Test func unknownModeFallsBackToIPv4() {
        #expect(InstanceMetaDataClient.resolveHost(endpoint: nil, mode: "bogus") == InstanceMetaDataClient.Host)
    }

    @Test func explicitEndpointOverridesMode() {
        #expect(InstanceMetaDataClient.resolveHost(endpoint: "http://localhost:1234", mode: "IPv6") == "http://localhost:1234")
        #expect(InstanceMetaDataClient.resolveHost(endpoint: "http://[fd00:ec2::254]/", mode: nil) == "http://[fd00:ec2::254]")
    }

    @Test func invalidEndpointIsIgnored() {
        #expect(InstanceMetaDataClient.resolveHost(endpoint: "not a url", mode: "IPv6") == "http://[fd00:ec2::254]")
        #expect(InstanceMetaDataClient.resolveHost(endpoint: "", mode: nil) == InstanceMetaDataClient.Host)
    }

    @Test func ipv6HostBuildsValidRequestURLs() throws {
        let host = InstanceMetaDataClient.resolveHost(endpoint: nil, mode: "IPv6")
        let url = try #require(URL(string: "\(host)\(InstanceMetaDataClient.TokenUri)"))
        #expect(url.host == "fd00:ec2::254" || url.host == "[fd00:ec2::254]")
        #expect(url.path == InstanceMetaDataClient.TokenUri)
    }
}
