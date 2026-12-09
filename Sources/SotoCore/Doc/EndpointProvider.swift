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

/// Type that provides an endpoint and signing region given a region, service and endpoint type
@available(SotoCore 8.0, *)
public protocol EndpointProvider: Sendable {
    /// Return endpoint for given region, service and endpoint variant
    func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> (String, Region)?
}

@available(SotoCore 8.0, *)
extension EndpointProvider {
    /// By default the signing region is the same as the region provided
    public func getSigningRegion(region: Region, variant: EndpointVariantType) -> Region { region }
}

/// Standard endpoint provider
///
/// See https://smithy.io/2.0/aws/aws-endpoints-region.html#aws-endpoints-standardregionalendpoints-trait
@available(SotoCore 8.0, *)
public struct StandardEndpointProvider: EndpointProvider {
    public struct PartitionSpecialCase: Sendable {
        public init(endpoint: EndpointPattern, dualStack: Bool = false, fips: Bool = false) {
            self.endpoint = endpoint
            self.dualStack = dualStack
            self.fips = fips
        }
        @usableFromInline
        let endpoint: EndpointPattern
        @usableFromInline
        let dualStack: Bool
        @usableFromInline
        let fips: Bool
    }
    public struct RegionSpecialCase: Sendable {
        public init(endpoint: EndpointPattern, dualStack: Bool = false, fips: Bool = false, signingRegion: Region? = nil) {
            self.endpoint = endpoint
            self.dualStack = dualStack
            self.fips = fips
            self.signingRegion = signingRegion
        }
        @usableFromInline
        let endpoint: EndpointPattern
        @usableFromInline
        let dualStack: Bool
        @usableFromInline
        let fips: Bool
        @usableFromInline
        let signingRegion: Region?
    }

    @usableFromInline
    let partitionSpecialCases: [AWSPartition: [PartitionSpecialCase]]
    @usableFromInline
    let regionSpecialCases: [Region: [RegionSpecialCase]]

    public init(partitionSpecialCases: [AWSPartition: [PartitionSpecialCase]] = [:], regionSpecialCases: [Region: [RegionSpecialCase]] = [:]) {
        self.partitionSpecialCases = partitionSpecialCases
        self.regionSpecialCases = regionSpecialCases
    }

    @inlinable
    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> (String, Region)? {
        let partition = region.partition
        // if there is a special case for this partition
        if let partitionSpecialCases = self.partitionSpecialCases[partition] {
            for p in partitionSpecialCases {
                if p.dualStack == variant.contains(.dualstack) && p.fips == variant.contains(.fips) {
                    return p.endpoint.getEndpoint(region: region, service: service).map { ($0, region) }
                }
            }
        }
        // if there is a special case for this region
        if let regionSpecialCases = self.regionSpecialCases[region] {
            for r in regionSpecialCases {
                if r.dualStack == variant.contains(.dualstack) && r.fips == variant.contains(.fips) {
                    return r.endpoint.getEndpoint(region: region, service: service).map { ($0, r.signingRegion ?? region) }
                }
            }
        }
        guard let dnsSuffix = variant.contains(.dualstack) ? partition.dualStackDNSSuffix : partition.dnsSuffix else { return nil }
        if variant.contains(.fips) {
            return ("https://\(service)-fips.\(region).\(dnsSuffix)", region)
        } else {
            return ("https://\(service).\(region).\(dnsSuffix)", region)
        }
    }
}

/// Standard partitional endpoint provider
///
/// See https://smithy.io/2.0/aws/aws-endpoints-region.html#aws-endpoints-standardpartitionalendpoints-trait
@available(SotoCore 8.0, *)
public struct StandardPartitionEndpointProvider: EndpointProvider {
    public enum EndpointPatternType: Sendable {
        case serviceDNSSuffix
        case serviceRegionDNSSuffix
        case awsRecommended
    }
    public struct PartitionEndpointSpecialCase: Sendable {
        public init(endpoint: EndpointPattern? = nil, region: Region? = nil, dualStack: Bool = false, fips: Bool = false) {
            self.endpoint = endpoint
            self.region = region
            self.dualStack = dualStack
            self.fips = fips
        }
        @usableFromInline
        let endpoint: EndpointPattern?
        @usableFromInline
        let region: Region?
        @usableFromInline
        let dualStack: Bool
        @usableFromInline
        let fips: Bool
    }

    @usableFromInline
    let endpointPatternType: EndpointPatternType
    @usableFromInline
    let partitionEndpointSpecialCases: [AWSPartition: [PartitionEndpointSpecialCase]]

    public init(endpointPatternType: EndpointPatternType, partitionEndpointSpecialCases: [AWSPartition: [PartitionEndpointSpecialCase]] = [:]) {
        self.endpointPatternType = endpointPatternType
        self.partitionEndpointSpecialCases = partitionEndpointSpecialCases
    }

    @inlinable
    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> (String, Region)? {
        let partition = region.partition
        var overrideRegion: Region?
        var overrideEndpointPattern: EndpointPattern?

        // if there is a special case for this partition
        if let partitionEndpointSpecialCases = self.partitionEndpointSpecialCases[partition] {
            for p in partitionEndpointSpecialCases {
                if p.dualStack == variant.contains(.dualstack) && p.fips == variant.contains(.fips) {
                    overrideEndpointPattern = p.endpoint
                    overrideRegion = p.region
                    break
                }
            }
        }
        let region = overrideRegion ?? partition.globalRegion
        if let overrideEndpointPattern {
            return overrideEndpointPattern.getEndpoint(region: region, service: service).map { ($0, region) }
        }
        guard let dnsSuffix = variant.contains(.dualstack) ? partition.dualStackDNSSuffix : partition.dnsSuffix else { return nil }
        return
            switch (endpointPatternType, partition, variant.contains(.fips))
        {
        case (.serviceDNSSuffix, _, true):
            ("https://\(service)-fips.\(dnsSuffix)", region)
        case (.serviceDNSSuffix, _, false):
            ("https://\(service).\(dnsSuffix)", region)

        case (.serviceRegionDNSSuffix, _, true):
            ("https://\(service)-fips.\(region).\(dnsSuffix)", region)
        case (.serviceRegionDNSSuffix, _, false):
            ("https://\(service).\(region).\(dnsSuffix)", region)

        case (.awsRecommended, .awsusgov, true):
            ("https://\(service)-fips.us-gov.\(dnsSuffix)", region)
        case (.awsRecommended, .awsusgov, false):
            ("https://\(service).us-gov.\(dnsSuffix)", region)

        case (.awsRecommended, _, true):
            ("https://\(service)-fips.global.\(dnsSuffix)", region)
        case (.awsRecommended, _, false):
            ("https://\(service).global.\(dnsSuffix)", region)
        }
    }
}

/// Get endpoint from the environment
@available(SotoCore 8.0, *)
public struct EnvironmentEndpointProvider: EndpointProvider {
    @usableFromInline
    let serviceEnvironmentVar: String?

    public init(sdkID: String?) {
        self.serviceEnvironmentVar = sdkID.map { "AWS_ENDPOINT_URL_\($0.replacing(" ", with: "_").uppercased())" }
    }

    @inlinable
    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> (String, Region)? {
        if let serviceEnvironmentVar {
            if let endpoint = Environment[serviceEnvironmentVar] {
                return (endpoint, region)
            }
        }
        if let endpoint = Environment["AWS_ENDPOINT_URL"] {
            return (endpoint, region)
        }
        return nil
    }
}

@available(SotoCore 8.0, *)
extension EndpointProvider where Self == EnvironmentEndpointProvider {
    public static func environment(sdkID: String?) -> Self {
        EnvironmentEndpointProvider(sdkID: sdkID)
    }
}

/// Get endpoint from a statically defined value
@available(SotoCore 8.0, *)
public struct StaticEndpointProvider: EndpointProvider {
    @usableFromInline
    let endpoint: String

    public init(_ endpoint: String) {
        self.endpoint = endpoint
    }

    @inlinable
    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> (String, Region)? {
        (self.endpoint, region)
    }
}

@available(SotoCore 8.0, *)
extension EndpointProvider where Self == StaticEndpointProvider {
    public static func `static`(_ endpoint: String) -> Self {
        StaticEndpointProvider(endpoint)
    }
}

/// Endpoint provider that always supplies a dual stack endpoint
/// See https://smithy.io/2.0/aws/aws-endpoints-region.html#aws-endpoints-dualstackonlyendpoints-trait
@available(SotoCore 8.0, *)
public struct DualStackOnlyEndpointProvider<Base: EndpointProvider>: EndpointProvider {
    @usableFromInline
    let base: Base

    public init(_ base: Base) {
        self.base = base
    }

    @inlinable
    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> (String, Region)? {
        base.getEndpoint(region: region, service: service, variant: variant.union(.dualstack))
    }
}

/// Internally used by AWSServiceConfig . This combines multiple endpoint providers in a variadic list.
///
/// The first provider to return an endpoint or different region is the one that is chosen
@available(SotoCore 8.0, *)
public struct EndpointProviderList<each Providers: EndpointProvider>: EndpointProvider {
    let providers: (repeat each Providers)

    public init(_ providers: repeat each Providers) {
        self.providers = (repeat each providers)
    }

    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> (String, Region)? {
        for provider in repeat each providers {
            if let endpoint = provider.getEndpoint(region: region, service: service, variant: variant) {
                return endpoint
            }
        }
        return nil
    }
}

/// Endpoint provider using the decision making process that we have previously used
@available(SotoCore 8.0, *)
public struct ClassicEndpointProvider: EndpointProvider {
    /// Details about endpoint variants eg fips, dualstack
    public struct EndpointVariant: Sendable {
        public typealias EndpointCallback = @Sendable (String) -> String

        @usableFromInline
        let defaultEndpoint: EndpointCallback?
        @usableFromInline
        let endpoints: [String: String]

        public init(defaultEndpoint: EndpointCallback? = nil, endpoints: [String: String] = [:]) {
            self.defaultEndpoint = defaultEndpoint
            self.endpoints = endpoints
        }

        func getEndpoint(region: String) -> String? {
            if let endpoint = self.endpoints[region] {
                return endpoint
            } else if let endpointCallback = self.defaultEndpoint {
                return endpointCallback(region)
            }
            return nil
        }
    }

    public init(
        serviceEndpoints: [String: String] = [:],
        partitionEndpoints: [AWSPartition: (endpoint: String, region: Region)] = [:],
        variantEndpoints: [EndpointVariantType: EndpointVariant] = [:]
    ) {
        self.serviceEndpoints = serviceEndpoints
        self.partitionEndpoints = partitionEndpoints
        self.variantEndpoints = variantEndpoints
    }

    @usableFromInline
    let serviceEndpoints: [String: String]
    @usableFromInline
    let partitionEndpoints: [AWSPartition: (endpoint: String, region: Region)]
    @usableFromInline
    let variantEndpoints: [EndpointVariantType: EndpointVariant]

    @inlinable
    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> (String, Region)? {
        if let variantEndpoints = variantEndpoints[variant] {
            if let endpoint = variantEndpoints.endpoints[region.rawValue] {
                return ("https://\(endpoint)", region)
            } else if let partitionEndpoint = partitionEndpoints[region.partition],
                let endpoint = variantEndpoints.endpoints[partitionEndpoint.endpoint]
            {
                return ("https://\(endpoint)", region)
            } else if let host = variantEndpoints.defaultEndpoint?(region.rawValue) {
                return ("https://\(host)", region)
            } else {
                return nil
            }
        } else if let serviceEndpoint = serviceEndpoints[region.rawValue] {
            return ("https://\(serviceEndpoint)", region)
        } else if let partitionEndpoint = partitionEndpoints[region.partition] {
            if let globalEndpoint = serviceEndpoints[partitionEndpoint.endpoint] {
                return ("https://\(globalEndpoint)", partitionEndpoint.region)
            }
        }
        return StandardEndpointProvider().getEndpoint(region: region, service: service, variant: variant)
    }
}
