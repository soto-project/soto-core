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
public import Logging
import NIOCore
import SotoCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

@propertyWrapper public struct EnvironmentVariable<Value: LosslessStringConvertible> {
    var defaultValue: Value
    var variableName: String

    public init(_ variableName: String, default: Value) {
        self.defaultValue = `default`
        self.variableName = variableName
    }

    public var wrappedValue: Value {
        guard let value = Environment[variableName] else { return self.defaultValue }
        return Value(value) ?? self.defaultValue
    }
}

public func createAWSClient(
    credentialProvider: CredentialProviderFactory = .default,
    retryPolicy: any RetryPolicy = .noRetry,
    middlewares: AWSMiddlewareProtocol = TestEnvironment.middlewares,
    options: AWSClient.Options = .init(),
    httpClient: AWSHTTPClient = HTTPClient.shared,
    logger: Logger = TestEnvironment.logger
) -> AWSClient {
    AWSClient(
        credentialProvider: credentialProvider,
        retryPolicy: retryPolicy,
        middleware: middlewares,
        options: options,
        httpClient: httpClient,
        logger: logger
    )
}

public func createServiceConfig<each Provider: EndpointProvider>(
    region: Region? = nil,
    amzTarget: String? = nil,
    service: String = "test",
    sdkId: String? = nil,
    signingName: String? = nil,
    serviceProtocol: ServiceProtocol = .restjson,
    apiVersion: String = "01-01-2001",
    endpointProvider: (repeat each Provider),
    errorType: (any (AWSErrorType & Decodable).Type)? = nil,
    xmlNamespace: String? = nil,
    middlewares: AWSMiddlewareProtocol? = nil,
    timeout: Duration? = nil,
    options: AWSServiceConfig.Options = []
) -> AWSServiceConfig {
    AWSServiceConfig(
        region: region,
        amzTarget: amzTarget,
        serviceName: service,
        sdkId: sdkId,
        serviceIdentifier: service,
        signingName: signingName,
        serviceProtocol: serviceProtocol,
        apiVersion: apiVersion,
        endpointProvider: (repeat each endpointProvider),
        errorType: errorType,
        xmlNamespace: xmlNamespace,
        middleware: middlewares,
        timeout: timeout,
        options: options
    )
}

public func createServiceConfig(
    region: Region? = nil,
    amzTarget: String? = nil,
    service: String = "test",
    sdkId: String? = nil,
    signingName: String? = nil,
    serviceProtocol: ServiceProtocol = .restjson,
    apiVersion: String = "01-01-2001",
    errorType: (any (AWSErrorType & Decodable).Type)? = nil,
    xmlNamespace: String? = nil,
    middlewares: AWSMiddlewareProtocol? = nil,
    timeout: Duration? = nil,
    options: AWSServiceConfig.Options = []
) -> AWSServiceConfig {
    AWSServiceConfig(
        region: region,
        amzTarget: amzTarget,
        serviceName: service,
        sdkId: sdkId,
        serviceIdentifier: service,
        signingName: signingName,
        serviceProtocol: serviceProtocol,
        apiVersion: apiVersion,
        endpointProvider: StandardEndpointProvider(),
        errorType: errorType,
        xmlNamespace: xmlNamespace,
        middleware: middlewares,
        timeout: timeout,
        options: options
    )
}

package func withClient<Value>(_ awsClient: AWSClient, operation: () async throws -> Value) async throws -> Value {
    let result: Result<Value, any Error>
    do {
        result = .success(try await operation())
    } catch {
        result = .failure(error)
    }
    try await awsClient.shutdown()
    return try result.get()
}

// create a buffer of random values. Will always create the same given you supply the same z and w values
// Random number generator from https://www.codeproject.com/Articles/25172/Simple-Random-Number-Generation
public func createRandomBuffer(_ w: UInt, _ z: UInt, size: Int) -> [UInt8] {
    var z = z
    var w = w
    func getUInt8() -> UInt8 {
        z = 36969 * (z & 65535) + (z >> 16)
        w = 18000 * (w & 65535) + (w >> 16)
        return UInt8(((z << 16) + w) & 0xFF)
    }
    var data = [UInt8](repeating: 0, count: size)
    for i in 0..<size {
        data[i] = getUInt8()
    }
    return data
}

/// Provide various test environment variables
public enum TestEnvironment {
    /// current list of middleware
    public static var middlewares: AWSMiddlewareProtocol {
        (Environment["AWS_ENABLE_LOGGING"] == "true")
            ? AWSLoggingMiddleware(logger: TestEnvironment.logger, logLevel: .info)
            : AWSMiddleware { request, context, next in
                try await next(request, context)
            }
    }

    public static let logger: Logger = {
        if let loggingLevel = Environment["AWS_LOG_LEVEL"] {
            if let logLevel = Logger.Level(rawValue: loggingLevel.lowercased()) {
                var logger = Logger(label: "soto")
                logger.logLevel = logLevel
                return logger
            }
        }
        return AWSClient.loggingDisabled
    }()
}

/// Run closure and then run teardown closure once closure has either returned or throw an error
public func withTeardown<Value>(_ process: () async throws -> Value, teardown: () async -> Void) async throws -> Value {
    let result: Value
    do {
        result = try await process()
    } catch {
        await teardown()
        throw error
    }
    await teardown()
    return result
}
