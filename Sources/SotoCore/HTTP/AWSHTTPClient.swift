//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2024 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

public import Logging
import NIOCore

/// Protocol for HTTP clients that work with Soto
@available(SotoCore 8.0, *)
public protocol AWSHTTPClient: Sendable {
    /// Execute an HTTP request
    func execute(
        request: AWSHTTPRequest,
        timeout: Duration,
        logger: Logger
    ) async throws -> AWSHTTPResponse
    /// Shutdown client if Soto created it
    func shutdown() async throws
}

@available(SotoCore 8.0, *)
extension AWSHTTPClient {
    public func shutdown() async throws {}
}
