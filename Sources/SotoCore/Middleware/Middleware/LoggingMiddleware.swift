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

public import HTTPTypes
public import Logging
import NIOCore

#if canImport(FoundationEssentials)
public import FoundationEssentials
#else
public import Foundation
#endif

/// Middleware that outputs the contents of requests being sent to AWS and the contents of the responses received.
public struct AWSLoggingMiddleware: AWSMiddlewareProtocol {
    @usableFromInline
    let outputBody: Bool
    @usableFromInline
    let log: @Sendable (@autoclosure () -> String) -> Void

    public typealias LoggingFunction = @Sendable (String) -> Void
    /// initialize AWSLoggingMiddleware
    /// - parameters:
    ///     - log: Function to call with logging output
    public init(outputBody: Bool = true, log: @escaping LoggingFunction = { print($0) }) {
        self.outputBody = outputBody
        self.log = { log($0()) }
    }

    /// initialize AWSLoggingMiddleware to use Logger
    /// - Parameters:
    ///   - logger: Logger to use
    ///   - logLevel: Log level to output at
    public init(outputBody: Bool = true, logger: Logger, logLevel: Logger.Level = .info) {
        self.outputBody = outputBody
        self.log = { logger.log(level: logLevel, "\($0())") }
    }

    @inlinable
    public func handle(_ request: AWSHTTPRequest, context: AWSMiddlewareContext, next: AWSMiddlewareNextHandler) async throws -> AWSHTTPResponse {
        self.log(
            """
            Request:
              \(request.method) \(request.request.url?.absoluteString ?? "")\(context.operation)
              Headers: \(self.getHeadersOutput(request.headers))
            \(self.outputBody ? "  Body: \(self.getBodyOutput(request.body))" : "")
            """
        )
        let response = try await next(request, context)
        self.log(
            """
            Response:
              Status : \(response.status.code)
              Headers: \(self.getHeadersOutput(response.headers)))
            \(self.outputBody ? "  Body: \(self.getBodyOutput(response.body))" : "")
            """
        )
        return response
    }

    @usableFromInline
    func getBodyOutput(_ body: AWSHTTPRequestBody) -> String {
        var output = ""
        switch body.storage {
        case .byteBuffer(let buffer):
            output += "\(String(buffer: buffer))"
        default:
            output += "binary data"
        }
        return output
    }

    @usableFromInline
    func getBodyOutput(_ body: AWSHTTPResponseBody) -> String {
        var output = ""
        switch body.storage {
        case .byteBuffer(let buffer):
            output += "\(String(buffer: buffer))"
        default:
            output += "binary data"
        }
        return output
    }

    @usableFromInline
    func getHeadersOutput(_ headers: HTTPFields) -> String {
        if headers.count == 0 {
            return "[]"
        }
        var output = "["
        for header in headers {
            output += "\n    \(header.name) : \(header.value)"
        }
        return output + "\n  ]"
    }
}
