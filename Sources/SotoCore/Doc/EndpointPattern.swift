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

/// Endpoint pattern with region, service and dns suffix substitions
public struct EndpointPattern: ExpressibleByStringLiteral, Sendable {
    let pattern: String

    public init(_ pattern: String) {
        self.pattern = pattern
        #if DEBUG
        var index = pattern.startIndex
        while index != pattern.endIndex {
            let c = pattern[index]
            if c == "{" {
                guard let endIndex = pattern[index...].firstIndex(of: "}") else {
                    fatalError("Invalid endpoint pattern: \(pattern)")
                }
                index = endIndex
            }
            index = pattern.index(after: index)
        }
        #endif
    }

    public init(stringLiteral value: String) {
        self = .init(value)
    }

    /// Get endpoint given region and service
    @usableFromInline
    func getEndpoint(region: Region, service: String) -> String? {
        var string = ""
        var index = pattern.startIndex
        while index != pattern.endIndex {
            let c = pattern[index]
            if c == "{" {
                index = pattern.index(after: index)
                if let endIndex = pattern[index...].firstIndex(of: "}") {
                    switch pattern[index..<endIndex] {
                    case "region":
                        string.append(region.rawValue)
                    case "service":
                        string.append(service)
                    case "dnsSuffix":
                        string.append(region.partition.dnsSuffix)
                    case "dualStackDnsSuffix":
                        guard let suffix = region.partition.dualStackDNSSuffix else { return nil }
                        string.append(suffix)
                    default:
                        string.append(contentsOf: pattern[index..<endIndex])
                    }
                    index = endIndex
                } else {
                    return nil
                }
            } else {
                string.append(c)
            }
            index = pattern.index(after: index)
        }
        return string
    }
}
