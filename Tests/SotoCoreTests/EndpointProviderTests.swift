//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2021-2022 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import SotoTestUtils
import Testing

@testable import SotoCore

struct EndpointProviderTests {
    struct TestService: AWSService {
        var client: AWSClient
        var config: AWSServiceConfig

        /// init
        init(client: AWSClient, config: AWSServiceConfig) {
            self.client = client
            self.config = config
        }

        /// patch init
        init(from: Self, patch: AWSServiceConfig.Patch) {
            self.client = from.client
            self.config = from.config.with(patch: patch)
        }
    }

    @Test func staticEndpoint() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(endpointProviders: .init(.static("https://my-endpoint.com")))
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://my-endpoint.com")
        }
    }

    @Test(arguments: [
        ("https://{service}.{region}.{dnsSuffix}", "https://s3.us-east-1.amazonaws.com"),
        ("https://{service}-fips.{region}.{dnsSuffix}", "https://s3-fips.us-east-1.amazonaws.com"),
        ("https://{service}-fips.{dnsSuffix}", "https://s3-fips.amazonaws.com"),
        ("https://{service}.{region}.{dualStackDnsSuffix}", "https://s3.us-east-1.api.aws"),
    ])
    func endpointPattern(patternString: String, result: String) {
        let pattern = EndpointPattern(patternString)
        let endpoint = pattern.getEndpoint(region: .useast1, service: "s3")
        #expect(endpoint == result)
    }

    #if DEBUG
    // Android doesn't support #expect(processExitsWith:)
    #if !os(Android)
    @Test
    func invalidEndpointPattern() async {
        await #expect(processExitsWith: .failure) {
            _ = EndpointPattern("https://{service}.{region}.{dnsSuffix")
        }
    }
    #endif
    #endif

    @Test(arguments: [
        (Region.useast2, "s3", AWSServiceConfig.Options(), "https://s3.us-east-2.amazonaws.com"),
        (.euwest1, "api-gateway", .init(), "https://api-gateway.eu-west-1.amazonaws.com"),
        (.cnnorth1, "sqs", .init(), "https://sqs.cn-north-1.amazonaws.com.cn"),
        (.mecentral1, "sns", .init([.useFipsEndpoint]), "https://sns-fips.me-central-1.amazonaws.com"),
        (.eucentral2, "test", .init([.useDualStackEndpoint]), "https://test.eu-central-2.api.aws"),
        (.cnnorthwest1, "test", .init([.useDualStackEndpoint, .useFipsEndpoint]), "https://test-fips.cn-northwest-1.api.amazonwebservices.com.cn"),
    ])
    func standardEndpoint(
        region: Region,
        service: String,
        options: AWSServiceConfig.Options,
        endpoint: String
    ) async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: region,
                service: service,
                endpointProviders: .init(StandardEndpointProvider()),
                options: options
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == endpoint)
        }
    }

    @Test
    func standardEndpointPartitionException() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .useast2,
                service: "s3",
                endpointProviders:
                    .init(
                        StandardEndpointProvider(partitionSpecialCases: [
                            .aws: [.init(endpoint: .init("https://{service}-custom.{region}.{dnsSuffix}"))]
                        ])
                    ),
                options: []
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://s3-custom.us-east-2.amazonaws.com")
        }
    }

    @Test
    func standardEndpointRegionException() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .useast2,
                service: "s3",
                endpointProviders:
                    .init(
                        StandardEndpointProvider(regionSpecialCases: [
                            .useast2: [.init(endpoint: .init("https://{service}-custom.us-east-1.{dnsSuffix}"), signingRegion: .useast1)]
                        ])
                    ),
                options: []
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://s3-custom.us-east-1.amazonaws.com")
            #expect(service.region == .useast1)
        }
    }

    @Test
    func standardPartitionEndpointDNSSuffix() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .useast2,
                service: "iam",
                endpointProviders:
                    .init(StandardPartitionEndpointProvider(endpointPatternType: .serviceDNSSuffix)),
                options: []
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://iam.global.amazonaws.com")
            #expect(service.region == .useast1)
        }
    }

    @Test
    func standardPartitionServiceDNSRegionSuffixEndpoint() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .useast2,
                service: "iam",
                endpointProviders:
                    .init(StandardPartitionEndpointProvider(endpointPatternType: .serviceRegionDNSSuffix)),
                options: []
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://iam.us-east-1.amazonaws.com")
            #expect(service.region == .useast1)
        }
    }

    @Test
    func standardPartitionEndpointRegionException() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .cnnorthwest1,
                service: "iam",
                endpointProviders:
                    .init(
                        StandardPartitionEndpointProvider(
                            endpointPatternType: .serviceDNSSuffix,
                            partitionEndpointSpecialCases: [.awscn: [.init(region: .cnnorth1)]]
                        )
                    ),
                options: []
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://iam.global.amazonaws.com.cn")
            #expect(service.region == .cnnorth1)
        }
    }

    @Test
    func standardPartitionEndpointEndpointException() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .cnnorthwest1,
                service: "iam",
                endpointProviders:
                    .init(
                        StandardPartitionEndpointProvider(
                            endpointPatternType: .serviceDNSSuffix,
                            partitionEndpointSpecialCases: [.awscn: [.init(endpoint: "https://{service}.{dnsSuffix}")]]
                        )
                    ),
                options: []
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://iam.amazonaws.com.cn")
            #expect(service.region == .cnnorthwest1)
        }
    }

    @Test func classicPartitionEndpoint() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .uswest2,
                endpointProviders: .init(
                    ClassicEndpointProvider(
                        serviceEndpoints: ["aws-global": "aws-global.com"],
                        partitionEndpoints: [.aws: (endpoint: "aws-global", region: .uswest2)]
                    )
                )
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://aws-global.com")
            #expect(service.region == .uswest2)
        }
    }

    @Test func classicFallback() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .uswest2,
                service: "test",
                endpointProviders: .init(
                    ClassicEndpointProvider(serviceEndpoints: ["us-east-1": "test.us-east-1.com"])
                )
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://test.us-west-2.amazonaws.com")
            #expect(service.region == .uswest2)
        }
    }

    #if !os(Android)
    @Test func classicVariantNoFallback() async throws {
        await #expect(processExitsWith: .failure) {
            _ = createServiceConfig(
                region: .uswest2,
                service: "test",
                endpointProviders: .init(
                    ClassicEndpointProvider(
                        serviceEndpoints: ["us-east-1": "test.us-east-1.com"],
                        variantEndpoints: [.fips: .init(endpoints: ["us-east-1": "https://test-fips.us-west-2.amazonaws.com"])]
                    )
                ),
                options: .useFipsEndpoint
            )
        }
    }

    #endif

    @Test func classicVariantEndpoint() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .cacentral1,
                endpointProviders: .init(
                    ClassicEndpointProvider(
                        variantEndpoints: [.fips: .init(endpoints: ["ca-central-1": "my-service-fips.com"])]
                    )
                ),
                options: .useFipsEndpoint
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://my-service-fips.com")
        }
    }

    @Test func classicVariantCallbackEndpoint() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .euwest3,
                service: "my-service",
                endpointProviders:
                    .init(
                        ClassicEndpointProvider(
                            variantEndpoints: [.fips: .init(defaultEndpoint: { "my-service-fips.\($0).aws.com" })]
                        )
                    ),
                options: .useFipsEndpoint
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://my-service-fips.eu-west-3.aws.com")
        }
    }

    @Test func classicVariantPartitionEndpoint() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .uswest2,
                endpointProviders: .init(
                    ClassicEndpointProvider(
                        serviceEndpoints: ["aws-global": "aws-global.com"],
                        partitionEndpoints: [.aws: (endpoint: "aws-global", region: .uswest2)],
                        variantEndpoints: [.fips: .init(endpoints: ["aws-global": "aws-fips-global.com"])]
                    )
                ),
                options: .useFipsEndpoint
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://aws-fips-global.com")
            #expect(service.region == .uswest2)
        }
    }

    @Test func dualStackOnly() async throws {
        let client = createAWSClient(credentialProvider: .empty)
        try await withClient(client) {
            let serviceConfig = createServiceConfig(
                region: .uswest2,
                service: "test",
                endpointProviders: .init(DualStackOnlyEndpointProvider(StandardEndpointProvider())),
                options: .useFipsEndpoint
            )
            let service = TestService(client: client, config: serviceConfig)
            #expect(service.endpoint == "https://test-fips.us-west-2.api.aws")
        }
    }

    @Suite(.serialized)
    struct EnvironmentProvider {
        @Test func testEnvironmentEndpoint() {
            Environment.set("http://localhost:4566", for: "AWS_ENDPOINT_URL")
            defer { Environment.unset(name: "AWS_ENDPOINT_URL") }

            let config = createServiceConfig(endpointProviders: .init(.environment(sdkID: nil)))
            #expect(config.endpoint == "http://localhost:4566")
            Environment.set("http://localhost:1234", for: "AWS_ENDPOINT_URL")
            #expect(config.endpoint == "http://localhost:4566")
            #expect(config.with(region: .uswest2).endpoint == "http://localhost:1234")
        }

        @Test func testServiceEnvironmentEndpoint() {
            Environment.set("http://localhost:1234", for: "AWS_ENDPOINT_URL")
            Environment.set("http://localhost:4566", for: "AWS_ENDPOINT_URL_API_GATEWAY")
            defer {
                Environment.unset(name: "AWS_ENDPOINT_URL")
                Environment.unset(name: "AWS_ENDPOINT_URL_API_GATEWAY")
            }

            let config = createServiceConfig(endpointProviders: .init(.environment(sdkID: "API Gateway")))
            #expect(config.endpoint == "http://localhost:4566")
            Environment.set("http://localhost:7890", for: "AWS_ENDPOINT_URL_API_GATEWAY")
            let updatedConfig = config.with(options: .useFipsEndpoint)
            #expect(updatedConfig.endpoint == "http://localhost:7890")
            Environment.unset(name: "AWS_ENDPOINT_URL_API_GATEWAY")
            #expect(updatedConfig.with(region: .uswest2).endpoint == "http://localhost:1234")
        }
    }
}
