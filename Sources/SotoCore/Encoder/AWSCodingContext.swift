//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2026 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

extension Encoder {
    /// The request container of the request that is being encoded.
    ///
    /// Encoding a shape without ``RequestEncodingContainer/current`` set is a programmer error and stops the program.
    @inlinable
    @available(SotoCore 8.0, *)
    public var awsRequestContainer: RequestEncodingContainer {
        guard let container = RequestEncodingContainer.current else {
            fatalError("Encoding an AWS shape requires Task Local RequestEncodingContainer.current to be set")
        }
        return container
    }
}

extension Decoder {
    /// The response container of the response that is being decoded.
    ///
    /// Decoding a shape without ``ResponseDecodingContainer/current`` set is a programmer error and stops the program.
    @inlinable
    public var awsResponseContainer: ResponseDecodingContainer {
        guard let container = ResponseDecodingContainer.current else {
            fatalError("Decoding an AWS shape requires Task Local ResponseDecodingContainer.current to be set")
        }
        return container
    }

    /// The event container of the event that is being decoded.
    ///
    /// Decoding an event without ``EventDecodingContainer/current`` set is a programmer error and stops the program.
    @inlinable
    public var awsEventContainer: EventDecodingContainer {
        guard let container = EventDecodingContainer.current else {
            fatalError("Decoding an AWS event requires Task Local EventDecodingContainer.current to be set")
        }
        return container
    }
}
