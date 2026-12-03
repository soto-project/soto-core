#!/usr/bin/env swift sh
import AsyncHTTPClient  // swift-server/async-http-client
import Foundation
import NIOCore  // apple/swift-nio
import NIOFoundationCompat
import Stencil  // soto-project/Stencil

struct OutputRegionDesc {
    let `enum`: String
    let name: String
    let description: String?
    let partition: String
}

struct OutputPartition {
    let name: String
    let dnsSuffix: String
    let dualStackDNSSuffix: String?
    let globalRegion: String
}

struct Endpoints: Decodable {
    struct CredentialScope: Decodable {
        var region: String?
        var service: String?
    }

    struct EndpointVariant: Decodable {
        var dnsSuffix: String?
        var hostname: String?
        var tags: Set<String>
    }

    struct Defaults: Decodable {
        var credentialScope: CredentialScope?
        var hostname: String
        var protocols: [String]?
        var signatureVersions: [String]?
        var variants: [EndpointVariant]
    }

    struct RegionDesc: Decodable {
        var description: String
    }

    struct Partition: Decodable {
        var defaults: Defaults
        var dnsSuffix: String
        var partition: String
        var partitionName: String
        var regionRegex: String
        var regions: [String: RegionDesc]
    }

    var partitions: [Partition]
}

struct Partitions: Decodable {
    struct RegionDesc: Decodable {}
    struct PartitionOutputs: Decodable {
        let name: String
        let dnsSuffix: String
        let dualStackDnsSuffix: String
        let supportsFIPS: Bool
        let supportsDualStack: Bool
        let implicitGlobalRegion: String
    }
    struct Partition: Decodable {
        let id: String
        let regions: [String: RegionDesc]
        let outputs: PartitionOutputs
    }

    var partitions: [Partition]
}

/// Load Partitions from URL
/// - Parameter url: url of endpoints file
/// - Returns: Endpoints
func loadPartitions(url: String) throws -> Partitions? {
    let response = try HTTPClient.shared.get(url: url, deadline: .now() + .seconds(10)).wait()
    if let body = response.body {
        let endpoints = try JSONDecoder().decode(Partitions.self, from: body)
        return endpoints
    }
    return nil
}

/// Load Endpoints from URL
/// - Parameter url: url of endpoints file
/// - Returns: Endpoints
func loadEndpoints(url: String) throws -> Endpoints? {
    let httpClient = HTTPClient(eventLoopGroupProvider: .createNew)
    defer {
        try? httpClient.syncShutdown()
    }
    let response = try httpClient.get(url: url, deadline: .now() + .seconds(10)).wait()
    if let body = response.body {
        let endpoints = try JSONDecoder().decode(Endpoints.self, from: body)
        return endpoints
    }
    return nil
}

print("Loading Partitions")

guard
    let partitions = try loadPartitions(
        url:
            "https://raw.githubusercontent.com/smithy-lang/smithy/main/smithy-aws-endpoints/src/main/resources/software/amazon/smithy/rulesengine/aws/language/functions/partition/partitions.json"
    )
else { exit(-1) }

print("Loading Endpoints")
guard
    let endpoints = try loadEndpoints(
        url:
            "https://raw.githubusercontent.com/aws/aws-sdk-go-v2/master/codegen/smithy-aws-go-codegen/src/main/resources/software/amazon/smithy/aws/go/codegen/endpoints.json"
    )
else { exit(-1) }

let outputRegions = endpoints.partitions.flatMap { partition in
    partition.regions.keys.map { region in
        OutputRegionDesc(
            enum: region.filter { $0.isLetter || $0.isNumber },
            name: region,
            description: partition.regions[region]?.description,
            partition: partition.partition.filter { $0.isLetter || $0.isNumber }
        )
    }
}

let outputPartitions = partitions.partitions.compactMap { partition -> OutputPartition? in
    // if partition global region doesn't exist in it region list don't include the partition
    guard outputRegions.contains(where: { $0.name.contains(partition.outputs.implicitGlobalRegion) }) else { return nil }
    
    return OutputPartition(
        name: partition.id.filter { $0.isLetter || $0.isNumber },
        dnsSuffix: partition.outputs.dnsSuffix,
        dualStackDNSSuffix: partition.outputs.dualStackDnsSuffix,
        globalRegion: partition.outputs.implicitGlobalRegion.filter { $0.isLetter || $0.isNumber }
    )
}

print("Loading templates")
let fsLoader = FileSystemLoader(paths: ["./scripts/templates/generate-region"])
let environment = Environment(loader: fsLoader)

print("Creating Region.swift")

let context: [String: Any] = [
    "regions": outputRegions.sorted { $0.name < $1.name },
    "partitions": outputPartitions,
]

let regionsFile = try environment.renderTemplate(name: "Region.stencil", context: context)
try Data(regionsFile.utf8).write(to: URL(fileURLWithPath: "Sources/SotoCore/Doc/Region.swift"))
