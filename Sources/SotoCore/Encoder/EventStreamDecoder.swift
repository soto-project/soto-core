//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2023-2026 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

internal import CBOR
import NIOCore
import NIOFoundationEssentialsCompat
internal import SotoXML
import Synchronization

#if canImport(FoundationEssentials)
public import FoundationEssentials
#else
public import Foundation
#endif

/// Event stream decoder. Decodes top level `:event-type` header and then passes the payload
/// to another decoder based off the `:content-type` header
struct EventStreamDecoder {
    init() {}

    func decode<T: Decodable>(_ type: T.Type, from buffer: inout ByteBuffer) throws -> T {
        let decoder = try _EventStreamDecoder(buffer: &buffer)
        let value = try T(from: decoder)
        return value
    }

    /// Read the `initial-response` message from the start of an event stream body.
    ///
    /// In RPC protocols (AWS JSON and Smithy RPC v2 CBOR) the members of an output that are not
    /// the event stream are sent in an `initial-response` message at the start of the stream.
    /// This reads that message and returns its payload along with a body holding the rest of the
    /// stream. If the first message is not an `initial-response`, it stays in the returned body and the
    /// payload is nil. Throws if the first message is an error or exception, or if the stream ends in the
    /// middle of it.
    @available(SotoCore 8.0, *)
    static func readInitialResponse(from body: AWSHTTPBody) async throws -> (payload: ByteBuffer?, body: AWSHTTPBody) {
        var iterator = body.makeAsyncIterator()
        var accumulated = ByteBuffer()
        while var buffer = try await iterator.next() {
            accumulated.writeBuffer(&buffer)
            var remaining = accumulated
            let message: (headers: [String: String], payload: ByteBuffer)
            do {
                message = try _EventStreamDecoder.readEvent(&remaining)
            } catch InternalAWSEventStreamError.needMoreData {
                continue
            }
            switch message.headers[":message-type"] {
            case "error":
                throw AWSEventStreamError.errorMessage(message.headers[":error-code"] ?? "unknown", message.headers[":error-message"])
            case "exception":
                throw AWSEventStreamError.errorMessage(message.headers[":exception-type"] ?? "unknown", String(buffer: message.payload))
            default:
                break
            }
            if message.headers[":message-type"] == "event", message.headers[":event-type"] == "initial-response" {
                return (message.payload, .init(asyncSequence: RemainingBodySequence(buffer: remaining, iterator: iterator), length: nil))
            }
            return (nil, .init(asyncSequence: RemainingBodySequence(buffer: accumulated, iterator: iterator), length: nil))
        }
        // The stream ended. Leftover bytes mean the first message was cut short.
        guard accumulated.readableBytes == 0 else { throw AWSEventStreamError.corruptPayload }
        return (nil, .init(buffer: accumulated))
    }
}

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

/// Internal implementation of `EventStreamDecoder`
private struct _EventStreamDecoder: Decoder {
    var codingPath: [any CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }
    let headers: [String: String]
    let payload: ByteBuffer

    init(buffer: inout ByteBuffer) throws {
        let (headers, payload) = try Self.readEvent(&buffer)
        self.headers = headers
        self.payload = payload
    }

    func container<Key>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> where Key: CodingKey {
        KeyedDecodingContainer(try KDC<Key>(headers: self.headers, payload: self.payload))
    }

    struct KDC<Key: CodingKey>: KeyedDecodingContainerProtocol {
        var codingPath: [any CodingKey] { [] }
        let allKeys: [Key]
        let headers: [String: String]
        let payload: ByteBuffer

        init(headers: [String: String], payload: ByteBuffer) throws {
            self.headers = headers
            self.payload = payload

            switch headers[":message-type"] {
            case "event":
                guard let eventTypeKey = headers[":event-type"].flatMap(Key.init) else {
                    throw AWSEventStreamError.missingHeader(":event-type")
                }
                self.allKeys = [eventTypeKey]
            case "exception":
                guard let exceptionTypeKey = headers[":exception-type"].flatMap(Key.init) else {
                    throw AWSEventStreamError.missingHeader(":exception-type")
                }
                self.allKeys = [exceptionTypeKey]
            case "error":
                guard let errorCode = headers[":error-code"] else {
                    throw AWSEventStreamError.missingHeader(":error-code")
                }
                throw AWSEventStreamError.errorMessage(errorCode, headers[":error-message"])
            case .none:
                throw AWSEventStreamError.missingHeader(":message-type")
            case .some(let messageType):
                throw AWSEventStreamError.unknownMessageType(messageType)
            }
        }

        func contains(_ key: Key) -> Bool {
            self.allKeys.contains { $0.stringValue == key.stringValue }
        }

        func decodeNil(forKey key: Key) throws -> Bool {
            true
        }

        func decode<T>(_ type: T.Type, forKey key: Key) throws -> T where T: Decodable {
            try AWSCodingContext.$event.withValue(EventDecodingContainer(headers: self.headers, payload: self.payload)) {
                switch self.headers[":content-type"] {
                case "application/json", "application/x-amz-json-1.0", "application/x-amz-json-1.1":
                    let jsonDecoder = JSONDecoder()
                    jsonDecoder.dateDecodingStrategy = .secondsSince1970
                    return try jsonDecoder.decode(T.self, from: self.payload)

                case "application/cbor":
                    return try CBORDecoder().decode(T.self, from: Array(self.payload.readableBytesView))

                case "text/xml", "application/xml":
                    let xmlDocument = try XML.Document(buffer: self.payload)
                    let xmlElement = xmlDocument.rootElement() ?? .init(name: "__empty_element")
                    return try XMLDecoder().decode(T.self, from: xmlElement)

                case "application/octet-stream":
                    // if content-type is a raw buffer then use JSONDecoder() to pass this to `init(from:)`
                    // via the event container
                    let jsonDecoder = JSONDecoder()
                    jsonDecoder.dateDecodingStrategy = .secondsSince1970
                    return try jsonDecoder.decode(T.self, from: .init(staticString: "{}"))

                case .none:
                    // if there is no content-type then create object using JSONDecoder() and some empty json
                    return try JSONDecoder().decode(T.self, from: .init(staticString: "{}"))

                case .some(let header):
                    throw AWSEventStreamError.unsupportedContentType(header)
                }
            }
        }

        func nestedContainer<NestedKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws -> KeyedDecodingContainer<NestedKey>
        where NestedKey: CodingKey {
            preconditionFailure("Nested containers are not supported")
        }

        func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
            preconditionFailure("Nested unkeyed containers are not supported")
        }

        func superDecoder() throws -> any Decoder {
            preconditionFailure("Super decoders are not supported")
        }

        func superDecoder(forKey key: Key) throws -> any Decoder {
            preconditionFailure("Super decoders are not supported")
        }
    }

    /// Read event from ByteBuffer. See https://docs.aws.amazon.com/AmazonS3/latest/API/RESTSelectObjectAppendix.html for more details
    /// - Parameter byteBuffer: ByteBuffer containing event
    /// - Returns: Headers and event payload
    static func readEvent(_ byteBuffer: inout ByteBuffer) throws -> ([String: String], ByteBuffer) {
        // read header values from ByteBuffer. Format is uint8 name length, name, 7, uint16 value length, value
        func readHeaderValues(_ byteBuffer: ByteBuffer) throws -> [String: String] {
            var byteBuffer = byteBuffer
            var headers: [String: String] = [:]
            while byteBuffer.readableBytes > 0 {
                guard let headerLength: UInt8 = byteBuffer.readInteger(),
                    let header: String = byteBuffer.readString(length: Int(headerLength)),
                    let byte: UInt8 = byteBuffer.readInteger(), byte == 7,
                    let valueLength: UInt16 = byteBuffer.readInteger(),
                    let value: String = byteBuffer.readString(length: Int(valueLength))
                else {
                    throw AWSEventStreamError.corruptHeader
                }
                headers[header] = value
            }
            return headers
        }

        guard byteBuffer.readableBytes > 0 else { throw InternalAWSEventStreamError.needMoreData }

        // get prelude buffer and crc. Throw `needMoreData` if we don't have enough data
        guard var preludeBuffer = byteBuffer.getSlice(at: byteBuffer.readerIndex, length: 8) else { throw InternalAWSEventStreamError.needMoreData }
        guard let preludeCRC: UInt32 = byteBuffer.getInteger(at: byteBuffer.readerIndex + 8) else { throw InternalAWSEventStreamError.needMoreData }
        // verify crc
        let calculatedPreludeCRC = soto_crc32(0, bytes: ByteBufferView(preludeBuffer))
        guard UInt(preludeCRC) == calculatedPreludeCRC else { throw AWSEventStreamError.corruptPayload }
        // get lengths
        guard let totalLength: Int32 = preludeBuffer.readInteger(),
            let headerLength: Int32 = preludeBuffer.readInteger()
        else { throw InternalAWSEventStreamError.needMoreData }

        // get message and message CRC. Throw `needMoreData` if we don't have enough data
        guard var messageBuffer = byteBuffer.readSlice(length: Int(totalLength - 4)),
            let messageCRC: UInt32 = byteBuffer.readInteger()
        else { throw InternalAWSEventStreamError.needMoreData }
        // verify message CRC
        let calculatedCRC = soto_crc32(0, bytes: ByteBufferView(messageBuffer))
        guard UInt(messageCRC) == calculatedCRC else { throw AWSEventStreamError.corruptPayload }

        // skip past prelude
        messageBuffer.moveReaderIndex(forwardBy: 12)

        // get headers
        guard let headerBuffer: ByteBuffer = messageBuffer.readSlice(length: Int(headerLength)) else {
            throw AWSEventStreamError.corruptHeader
        }
        let headers = try readHeaderValues(headerBuffer)

        let payloadSize = Int(totalLength - headerLength - 16)
        let payloadBuffer = messageBuffer.readSlice(length: payloadSize)

        return (headers, payloadBuffer ?? .init())
    }

    func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        preconditionFailure("Unkeyed containers are not supported")
    }

    func singleValueContainer() throws -> any SingleValueDecodingContainer {
        preconditionFailure("Single value containers are not supported")
    }
}

/// Container used for passed event payload to decoders
public struct EventDecodingContainer: Sendable {
    /// Event headers
    @usableFromInline
    let headers: [String: String]
    /// Event payload
    let payload: ByteBuffer

    /// Decode header to type conforming to RawRepresentable
    @inlinable
    public func decodeHeader<Value: RawRepresentable>(_ type: Value.Type = Value.self, key header: String) throws -> Value
    where Value.RawValue == String {
        guard let value = try decodeHeaderIfPresent(type, key: header) else {
            throw HeaderDecodingError.headerNotFound(header)
        }
        return value
    }

    /// Decode header to type conforming to LosslessStringConvertible
    @inlinable
    public func decodeHeader<Value: LosslessStringConvertible>(_ type: Value.Type = Value.self, key header: String) throws -> Value {
        guard let value = try decodeHeaderIfPresent(type, key: header) else {
            throw HeaderDecodingError.headerNotFound(header)
        }
        return value
    }
    /// Decode header to Date. Assumes the date format is HTTP date time
    @inlinable
    public func decodeHeader(_ type: Date.Type = Date.self, key header: String) throws -> Date {
        guard let date = try decodeHeaderIfPresent(type, key: header) else {
            throw HeaderDecodingError.headerNotFound(header)
        }
        return date
    }

    /// Decode header if present to type conforming to RawRepresentable
    @inlinable
    public func decodeHeaderIfPresent<Value: RawRepresentable>(
        _ type: Value.Type = Value.self,
        key header: String
    ) throws -> Value? where Value.RawValue == String {
        guard let headerValue = self.headers[header] else { return nil }
        if let result = Value(rawValue: headerValue) {
            return result
        } else {
            throw HeaderDecodingError.typeMismatch(header, expectedType: "\(Value.self)")
        }
    }

    /// Decode header if present to type conforming to LosslessStringConvertible
    @inlinable
    public func decodeHeaderIfPresent<Value: LosslessStringConvertible>(_ type: Value.Type = Value.self, key header: String) throws -> Value? {
        guard let headerValue = self.headers[header] else { return nil }
        if let result = Value(headerValue) {
            return result
        } else {
            throw HeaderDecodingError.typeMismatch(header, expectedType: "\(Value.self)")
        }
    }

    /// Decode header if present to Date. Assumes the date format is HTTP date time
    @inlinable
    public func decodeHeaderIfPresent(_ type: Date.Type = Date.self, key header: String) throws -> Date? {
        guard let headerValue = self.headers[header] else { return nil }
        if let result = Date(httpHeader: headerValue) {
            return result
        } else {
            throw HeaderDecodingError.typeMismatch(header, expectedType: "Date")
        }
    }

    /// Return payload from EventStream payload
    /// - Returns: Payload as ByteBuffer
    func decodePayload() -> ByteBuffer {
        self.payload
    }
}

/// Errors thrown while decoding the event stream buffers
public struct AWSEventStreamError: Error {
    @nonexhaustive
    public enum Code: Sendable {
        /// The message headers are corrupt
        case corruptHeader
        /// An event stream message headers is missing
        case missingHeader
        /// The message payload is corrupt
        case corruptPayload
        /// The message was an error
        case errorMessage
        /// Unsupported content type
        case unsupportedContentType
        /// Unknown message type
        case unknownMessageType
    }
    public let code: Code
    public let message: String?

    init(code: Code, message: String? = nil) {
        self.code = code
        self.message = message
    }

    /// The message headers are corrupt
    public static var corruptHeader: Self { .init(code: .corruptHeader) }
    /// An event stream message headers is missing
    public static func missingHeader(_ header: String) -> Self {
        .init(code: .missingHeader, message: "Eventstream header '\(header)' is missing")
    }
    /// The message payload is corrupt
    public static var corruptPayload: Self { .init(code: .corruptPayload) }
    /// The message was an error
    public static func errorMessage(_ errorCode: String, _ errorMessage: String?) -> Self {
        .init(code: .errorMessage, message: "Eventstream Error: \(errorCode)\(errorMessage.map { " \($0)" } ?? "")")
    }
    /// Unsupported content type
    public static func unsupportedContentType(_ contentType: String) -> Self {
        .init(code: .unsupportedContentType, message: "Unsupported content-type '\(contentType)'")
    }
    /// Unknown message type
    public static func unknownMessageType(_ messageType: String) -> Self {
        .init(code: .unknownMessageType, message: "Unknown message type '\(messageType)'")
    }
}

/// Internal error used to indicate we need more data to parse this message
internal enum InternalAWSEventStreamError: Error {
    case needMoreData
}
