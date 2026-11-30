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

public protocol EndpointProvider {
    func getEndpoint(region: String, partition: AWSPartition, service: String, variant: EndpointVariantType) -> String?
}

struct StandardEndpointProvider: EndpointProvider {
    func getEndpoint(region: String, partition: AWSPartition, service: String, variant: EndpointVariantType) -> String? {
        guard let dnsSuffix = variant.contains(.dualstack) ? partition.dualStackDNSSuffix : partition.dnsSuffix else { return nil }
        if variant.contains(.fips) {
            return "\(service)-fips.\(region).\(dnsSuffix)"
        } else {
            return "\(service).\(region).\(dnsSuffix)"
        }
    }
}

struct StaticEndpointProvider: EndpointProvider {
    let endpoints: [EndpointVariantType: [String: String]]

    func getEndpoint(region: String, partition: AWSPartition, service: String, variant: EndpointVariantType) -> String? {
        endpoints[variant]?[region]
    }
}

struct PartitionEndpointProvider<Provider: EndpointProvider>: EndpointProvider {
    let provider: Provider
    let partitionRegionMap: [AWSPartition: String]

    func getEndpoint(region: String, partition: AWSPartition, service: String, variant: EndpointVariantType) -> String? {
        guard let region = partitionRegionMap[partition] else { return nil }
        return provider.getEndpoint(region: region, partition: partition, service: service, variant: variant)
    }
}

/// Endpoint variant types
public struct EndpointVariantType: OptionSet, Hashable {
    public typealias RawValue = Int
    public let rawValue: Int

    public init(rawValue: RawValue) {
        self.rawValue = rawValue
    }

    public static let fips: Self = .init(rawValue: AWSServiceConfig.Options.useFipsEndpoint.rawValue)
    public static let dualstack: Self = .init(rawValue: AWSServiceConfig.Options.useDualStackEndpoint.rawValue)

    public static let all: Self = [.fips, .dualstack]
}

extension EndpointVariantType: CustomStringConvertible {
    public var description: String {
        var elements: [String] = []
        if self.contains(.fips) {
            elements.append("FIPS")
        }
        if self.contains(.dualstack) {
            elements.append("dualstack")
        }
        return elements.joined(separator: ", ")
    }
}

/// extend AWSServiceConfig options to generate endpoint variant options
extension AWSServiceConfig.Options {
    var endpointVariant: EndpointVariantType {
        .init(rawValue: self.rawValue).intersection(EndpointVariantType.all)
    }
}

extension EndpointVariantType: Sendable {}
