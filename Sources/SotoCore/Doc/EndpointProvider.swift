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

public protocol EndpointProvider: Sendable {
    func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> String?
}

public struct StandardEndpointProvider: EndpointProvider {
    public init() {}

    public func getEndpoint(region: Region, service: String, variant: EndpointVariantType) -> String? {
        let partition = region.partition
        guard let dnsSuffix = variant.contains(.dualstack) ? partition.dualStackDNSSuffix : partition.dnsSuffix else { return nil }
        if variant.contains(.fips) {
            return "https://\(service)-fips.\(region).\(dnsSuffix)"
        } else {
            return "https://\(service).\(region).\(dnsSuffix)"
        }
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
