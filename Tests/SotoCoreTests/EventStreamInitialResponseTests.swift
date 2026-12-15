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

import CBOR
import HTTPTypes
import NIOCore
import NIOFoundationEssentialsCompat
import SotoTestUtils
import Testing

@testable @_spi(SotoInternal) import SotoCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Tests for event stream outputs in RPC protocols, where the members that are not the event
/// stream come in an initial-response message at the start of the stream
extension AWSResponseTests {
    /// Output with an event stream and two other members, decoded the way generated code does
    @available(SotoCore 8.0, *)
    struct InitialResponseOutput: AWSDecodableShape {
        static let _options: AWSShapeOptions = [.rawPayload, .eventStreamInitialResponse]
        let eventStream: AWSEventStream<TestEventStream>
        let sessionId: String
        let sequenceNumber: Int64

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.eventStream = try AWSEventStream<TestEventStream>(from: decoder)
            self.sessionId = try container.decode(String.self, forKey: .sessionId)
            self.sequenceNumber = try container.decode(Int64.self, forKey: .sequenceNumber)
        }

        private enum CodingKeys: String, CodingKey {
            case sessionId
            case sequenceNumber
        }
    }

    /// Output with only an event stream member
    @available(SotoCore 8.0, *)
    struct EventStreamOnlyOutput: AWSDecodableShape {
        static let _options: AWSShapeOptions = [.rawPayload, .eventStreamInitialResponse]
        let eventStream: AWSEventStream<TestEventStream>

        init(from decoder: any Decoder) throws {
            self.eventStream = try AWSEventStream<TestEventStream>(from: decoder)
        }
    }

    struct InitialResponse: Encodable {
        let sessionId: String
        let sequenceNumber: Int64
    }

    /// Process a response for an operation the way AWSClient does
    @available(SotoCore 8.0, *)
    func processResponse<Output: AWSDecodableShape>(
        _ buffer: ByteBuffer,
        serviceProtocol: ServiceProtocol
    ) async throws -> Output {
        let client = createAWSClient(credentialProvider: .empty)
        let config = createServiceConfig(serviceProtocol: serviceProtocol)
        return try await withClient(client) {
            // split the body into small chunks so messages are split across buffers
            let response = AWSHTTPResponse(
                response: HTTPResponse(status: .ok),
                body: .init(asyncSequence: buffer.asyncSequence(chunkSize: 7), length: nil)
            )
            return try await client.processResponse(operation: "Test", response: response, serviceConfig: config, logger: TestEnvironment.logger)
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testJSONEventStreamInitialResponse() async throws {
        let shape = TestEventStream.ShapeEvent(string: "Testing", integer: 590)
        var buffer = ByteBuffer()
        self.writeEvent(
            headers: [":message-type": "event", ":event-type": "initial-response", ":content-type": "application/json"],
            payload: try JSONEncoder().encodeAsByteBuffer(InitialResponse(sessionId: "session1", sequenceNumber: 3), allocator: .init()),
            to: &buffer
        )
        // AWS JSON services send events with the protocol content type
        self.writeEvent(
            headers: [":message-type": "event", ":event-type": "Shape", ":content-type": "application/x-amz-json-1.1"],
            payload: try JSONEncoder().encodeAsByteBuffer(shape, allocator: .init()),
            to: &buffer
        )

        let output: InitialResponseOutput = try await self.processResponse(buffer, serviceProtocol: .json(version: "1.1"))
        #expect(output.sessionId == "session1")
        #expect(output.sequenceNumber == 3)
        var iterator = output.eventStream.makeAsyncIterator()
        let event = try await iterator.next()
        guard case .shape(let shapeResult) = event else {
            Issue.record("Expected shape event, got \(String(describing: event))")
            return
        }
        #expect(shapeResult == shape)
        #expect(try await iterator.next() == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testCBOREventStreamInitialResponse() async throws {
        let shape = TestEventStream.ShapeEvent(string: "Testing", integer: 590)
        var buffer = ByteBuffer()
        self.writeEvent(
            headers: [":message-type": "event", ":event-type": "initial-response", ":content-type": "application/cbor"],
            payload: ByteBuffer(bytes: try CBOREncoder().encode(InitialResponse(sessionId: "session1", sequenceNumber: 3))),
            to: &buffer
        )
        self.writeEvent(
            headers: [":message-type": "event", ":event-type": "Shape", ":content-type": "application/cbor"],
            payload: ByteBuffer(bytes: try CBOREncoder().encode(shape)),
            to: &buffer
        )

        let output: InitialResponseOutput = try await self.processResponse(buffer, serviceProtocol: .rpcv2Cbor)
        #expect(output.sessionId == "session1")
        #expect(output.sequenceNumber == 3)
        var iterator = output.eventStream.makeAsyncIterator()
        let event = try await iterator.next()
        guard case .shape(let shapeResult) = event else {
            Issue.record("Expected shape event, got \(String(describing: event))")
            return
        }
        #expect(shapeResult == shape)
        #expect(try await iterator.next() == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testEventStreamOnlyOutputSkipsEmptyInitialResponse() async throws {
        var buffer = ByteBuffer()
        self.writeEvent(
            headers: [":message-type": "event", ":event-type": "initial-response", ":content-type": "application/cbor"],
            payload: ByteBuffer(bytes: [0xA0]),
            to: &buffer
        )
        self.writeEvent(headers: [":message-type": "event", ":event-type": "Empty"], payload: ByteBuffer(), to: &buffer)

        let output: EventStreamOnlyOutput = try await self.processResponse(buffer, serviceProtocol: .rpcv2Cbor)
        var iterator = output.eventStream.makeAsyncIterator()
        let event = try await iterator.next()
        guard case .empty = event else {
            Issue.record("Expected empty event, got \(String(describing: event))")
            return
        }
        #expect(try await iterator.next() == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testEventStreamOnlyOutputWithoutInitialResponse() async throws {
        let shape = TestEventStream.ShapeEvent(string: "Testing", integer: 590)
        var buffer = ByteBuffer()
        self.writeEvent(
            headers: [":message-type": "event", ":event-type": "Shape", ":content-type": "application/json"],
            payload: try JSONEncoder().encodeAsByteBuffer(shape, allocator: .init()),
            to: &buffer
        )
        self.writeEvent(headers: [":message-type": "event", ":event-type": "Empty"], payload: ByteBuffer(), to: &buffer)

        let output: EventStreamOnlyOutput = try await self.processResponse(buffer, serviceProtocol: .json(version: "1.1"))
        var iterator = output.eventStream.makeAsyncIterator()
        let first = try await iterator.next()
        guard case .shape(let shapeResult) = first else {
            Issue.record("Expected shape event, got \(String(describing: first))")
            return
        }
        #expect(shapeResult == shape)
        let second = try await iterator.next()
        guard case .empty = second else {
            Issue.record("Expected empty event, got \(String(describing: second))")
            return
        }
        #expect(try await iterator.next() == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testExceptionAsFirstMessageThrows() async throws {
        var buffer = ByteBuffer()
        self.writeEvent(
            headers: [":message-type": "exception", ":exception-type": "throttlingException", ":content-type": "application/json"],
            payload: ByteBuffer(string: #"{"message":"slow down"}"#),
            to: &buffer
        )
        await #expect(throws: AWSEventStreamError.self) {
            let _: InitialResponseOutput = try await self.processResponse(buffer, serviceProtocol: .json(version: "1.1"))
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testErrorAsFirstMessageThrows() async throws {
        var buffer = ByteBuffer()
        self.writeEvent(
            headers: [":message-type": "error", ":error-code": "InternalFailure", ":error-message": "oops"],
            payload: ByteBuffer(),
            to: &buffer
        )
        await #expect(throws: AWSEventStreamError.self) {
            let _: InitialResponseOutput = try await self.processResponse(buffer, serviceProtocol: .rpcv2Cbor)
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testTruncatedFirstMessageThrows() async throws {
        var buffer = ByteBuffer()
        self.writeEvent(
            headers: [":message-type": "event", ":event-type": "initial-response", ":content-type": "application/cbor"],
            payload: ByteBuffer(bytes: try CBOREncoder().encode(InitialResponse(sessionId: "session1", sequenceNumber: 3))),
            to: &buffer
        )
        buffer = buffer.getSlice(at: 0, length: buffer.readableBytes - 3)!
        await #expect(throws: AWSEventStreamError.self) {
            let _: InitialResponseOutput = try await self.processResponse(buffer, serviceProtocol: .rpcv2Cbor)
        }
    }
}
