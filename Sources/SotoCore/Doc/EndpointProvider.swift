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
public protocol EndpointProvider: Sendable {
    /// Return endpoint for given region, service and endpoint variant
    func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> String?
    /// Return the signing region for given region and endpoint variant
    func getSigningRegion(region: Region, variant: EndpointVariantType) -> Region
}

extension EndpointProvider {
    /// By default the signing region is the same as the region provided
    public func getSigningRegion(region: Region, variant: EndpointVariantType) -> Region { region }
}

/// Standard endpoint provider
///
/// See https://smithy.io/2.0/aws/aws-endpoints-region.html#aws-endpoints-standardregionalendpoints-trait
public struct StandardEndpointProvider: EndpointProvider {
    public struct PartitionSpecialCase: Sendable {
        public init(endpoint: EndpointPattern, dualStack: Bool = false, fips: Bool = false) {
            self.endpoint = endpoint
            self.dualStack = dualStack
            self.fips = fips
        }
        let endpoint: EndpointPattern
        let dualStack: Bool
        let fips: Bool
    }
    public struct RegionSpecialCase: Sendable {
        public init(endpoint: EndpointPattern, dualStack: Bool = false, fips: Bool = false, signingRegion: Region? = nil) {
            self.endpoint = endpoint
            self.dualStack = dualStack
            self.fips = fips
            self.signingRegion = signingRegion
        }
        let endpoint: EndpointPattern
        let dualStack: Bool
        let fips: Bool
        let signingRegion: Region?
    }

    let partitionSpecialCases: [AWSPartition: [PartitionSpecialCase]]
    let regionSpecialCases: [Region: [RegionSpecialCase]]

    public init(partitionSpecialCases: [AWSPartition: [PartitionSpecialCase]] = [:], regionSpecialCases: [Region: [RegionSpecialCase]] = [:]) {
        self.partitionSpecialCases = partitionSpecialCases
        self.regionSpecialCases = regionSpecialCases
    }

    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> String? {
        let partition = region.partition
        // if there is a special case for this partition
        if let partitionSpecialCases = self.partitionSpecialCases[partition] {
            for p in partitionSpecialCases {
                if p.dualStack == variant.contains(.dualstack) && p.fips == variant.contains(.fips) {
                    return p.endpoint.getEndpoint(region: region, service: service)
                }
            }
        }
        // if there is a special case for this region
        if let regionSpecialCases = self.regionSpecialCases[region] {
            for r in regionSpecialCases {
                if r.dualStack == variant.contains(.dualstack) && r.fips == variant.contains(.fips) {
                    return r.endpoint.getEndpoint(region: region, service: service)
                }
            }
        }
        guard let dnsSuffix = variant.contains(.dualstack) ? partition.dualStackDNSSuffix : partition.dnsSuffix else { return nil }
        if variant.contains(.fips) {
            return "https://\(service)-fips.\(region).\(dnsSuffix)"
        } else {
            return "https://\(service).\(region).\(dnsSuffix)"
        }
    }

    public func getSigningRegion(region: Region, variant: EndpointVariantType) -> Region {
        if let regionSpecialCases = self.regionSpecialCases[region] {
            for r in regionSpecialCases {
                if let region = r.signingRegion, r.dualStack == variant.contains(.dualstack) && r.fips == variant.contains(.fips) {
                    return region
                }
            }
        }
        return region
    }
}

extension EndpointProvider where Self == StandardEndpointProvider {
    public static func standard() -> Self {
        StandardEndpointProvider()
    }
}

public struct EnvironmentEndpointProvider: EndpointProvider {
    let serviceEnvironmentVar: String?

    public init(sdkID: String?) {
        self.serviceEnvironmentVar = sdkID.map { "AWS_ENDPOINT_URL_\($0.replacing(" ", with: "_").uppercased())" }
    }
    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> String? {
        if let serviceEnvironmentVar {
            if let endpoint = Environment[serviceEnvironmentVar] {
                return endpoint
            }
        }
        if let endpoint = Environment["AWS_ENDPOINT_URL"] {
            return endpoint
        }
        return nil
    }
}

extension EndpointProvider where Self == EnvironmentEndpointProvider {
    public static func environment(sdkID: String?) -> Self {
        EnvironmentEndpointProvider(sdkID: sdkID)
    }
}

public struct StaticEndpointProvider: EndpointProvider {
    let endpoint: String

    public init(_ endpoint: String) {
        self.endpoint = endpoint
    }

    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> String? {
        self.endpoint
    }
}

extension EndpointProvider where Self == StaticEndpointProvider {
    public static func `static`(_ endpoint: String) -> Self {
        StaticEndpointProvider(endpoint)
    }
}

struct MultipleEndpointProvider<each Providers: EndpointProvider>: EndpointProvider {
    let providers: (repeat each Providers)

    init(_ providers: repeat each Providers) {
        self.providers = (repeat each providers)
    }

    func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> String? {
        for provider in repeat each providers {
            if let endpoint = provider.getEndpoint(region: region, service: service, variant: variant) {
                return endpoint
            }
        }
        return nil
    }

    func getSigningRegion(region: Region, variant: EndpointVariantType) -> Region {
        for provider in repeat each providers {
            let signingRegion = provider.getSigningRegion(region: region, variant: variant)
            if region != signingRegion {
                return signingRegion
            }
        }
        return region
    }
}

public struct ClassicEndpointProvider: EndpointProvider {
    /// Details about endpoint variants eg fips, dualstack
    public struct EndpointVariant: Sendable {
        public typealias EndpointCallback = @Sendable (String) -> String

        let defaultEndpoint: EndpointCallback?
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

    let serviceEndpoints: [String: String]
    let partitionEndpoints: [AWSPartition: (endpoint: String, region: Region)]
    let variantEndpoints: [EndpointVariantType: EndpointVariant]

    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> String? {
        let serviceHost: String
        if let variantEndpoints = variantEndpoints[variant] {
            if let endpoint = variantEndpoints.endpoints[region.rawValue] {
                serviceHost = endpoint
            } else if let partitionEndpoint = partitionEndpoints[region.partition],
                let endpoint = variantEndpoints.endpoints[partitionEndpoint.endpoint]
            {
                serviceHost = endpoint
            } else if let host = variantEndpoints.defaultEndpoint?(region.rawValue) {
                serviceHost = host
            } else {
                return nil
            }
        } else if let serviceEndpoint = serviceEndpoints[region.rawValue] {
            serviceHost = serviceEndpoint
        } else if let partitionEndpoint = partitionEndpoints[region.partition],
            let globalEndpoint = serviceEndpoints[partitionEndpoint.endpoint]
        {
            serviceHost = globalEndpoint
        } else {
            serviceHost = region.partition.defaultEndpoint(region: region, service: service)
        }
        return "https://\(serviceHost)"
    }
}

extension EndpointProvider where Self == ClassicEndpointProvider {
    public static func classic(
        serviceEndpoints: [String: String] = [:],
        partitionEndpoints: [AWSPartition: (endpoint: String, region: Region)] = [:],
        variantEndpoints: [EndpointVariantType: ClassicEndpointProvider.EndpointVariant] = [:]
    ) -> Self {
        ClassicEndpointProvider(serviceEndpoints: serviceEndpoints, partitionEndpoints: partitionEndpoints, variantEndpoints: variantEndpoints)
    }
}
