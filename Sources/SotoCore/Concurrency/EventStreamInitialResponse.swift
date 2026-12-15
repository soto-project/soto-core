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

import NIOCore
import Synchronization

/// AsyncSequence of ByteBuffers that returns a buffer already read from a body and then
/// the rest of that body.
///
/// The body iterator has already been created, and HTTP response bodies can only be read
/// once, so this sequence can only be iterated once.
@available(SotoCore 8.0, *)
struct RemainingBodySequence: AsyncSequence, Sendable {
    typealias Element = ByteBuffer
    typealias BaseIterator = AnyAsyncSequence<ByteBuffer>.AsyncIterator

    final class Storage: Sendable {
        let iterator: Mutex<BaseIterator?>

        init(_ iterator: sending BaseIterator) {
            self.iterator = .init(iterator)
        }
    }

    let buffer: ByteBuffer
    let storage: Storage

    init(buffer: ByteBuffer, iterator: sending BaseIterator) {
        self.buffer = buffer
        self.storage = .init(iterator)
    }

    struct AsyncIterator: AsyncIteratorProtocol {
        var buffer: ByteBuffer?
        var base: BaseIterator

        mutating func next() async throws -> ByteBuffer? {
            if let buffer = self.buffer {
                self.buffer = nil
                if buffer.readableBytes > 0 {
                    return buffer
                }
            }
            return try await self.base.next()
        }
    }

    func makeAsyncIterator() -> AsyncIterator {
        guard let base = self.storage.iterator.withLock({ $0.take() }) else {
            preconditionFailure("Response body can only be iterated once")
        }
        return .init(buffer: self.buffer, base: base)
    }
}

@available(SotoCore 8.0, *)
extension AWSHTTPResponse {
    /// Read the `initial-response` message from the start of an event stream body.
    ///
    /// In RPC protocols (AWS JSON and Smithy RPC v2 CBOR) the members of an output that are not
    /// the event stream are sent in an `initial-response` message at the start of the stream.
    /// This reads that message and returns its payload. The response body is replaced with the
    /// rest of the stream. If the first message is not an `initial-response`, it is left in the body
    /// and nil is returned.
    mutating func readEventStreamInitialResponse() async throws -> ByteBuffer? {
        var iterator = self.body.makeAsyncIterator()
        var accumulated = ByteBuffer()
        while var buffer = try await iterator.next() {
            accumulated.writeBuffer(&buffer)
            var remaining = accumulated
            let message: (headers: [String: String], payload: ByteBuffer)
            do {
                message = try EventStreamDecoder.readMessage(&remaining)
            } catch InternalAWSEventStreamError.needMoreData {
                continue
            }
            if message.headers[":message-type"] == "event", message.headers[":event-type"] == "initial-response" {
                self.body = .init(asyncSequence: RemainingBodySequence(buffer: remaining, iterator: iterator), length: nil)
                return message.payload
            } else {
                self.body = .init(asyncSequence: RemainingBodySequence(buffer: accumulated, iterator: iterator), length: nil)
                return nil
            }
        }
        self.body = .init(buffer: accumulated)
        return nil
    }
}
