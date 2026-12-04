//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2025 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

#if ServiceLifecycleSupport

public import ServiceLifecycle

@available(SotoCore 8.0, *)
extension AWSClient: Service {
    public func run() async throws {
        // Wait until graceful shutdown has been triggered, ignoring any
        // cancellation errors
        try? await gracefulShutdown()
        try await self.shutdown()
    }
}

#endif  // ServiceLifecycleSupport
