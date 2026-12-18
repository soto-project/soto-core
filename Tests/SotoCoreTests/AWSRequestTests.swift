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

import HTTPTypes
import NIOCore
import SotoSignerV4
import SotoTestUtils
import SotoXML
import Testing

@testable @_spi(SotoInternal) import SotoCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension AWSHTTPRequestBody {
    func asString() -> String? {
        switch self.storage {
        case .byteBuffer(let buffer):
            return String(buffer: buffer)
        case .asyncSequence:
            return nil
        }
    }
}

class AWSRequestTests {
    struct E: AWSEncodableShape & Decodable {
        let Member = ["memberKey": "memberValue", "memberKey2": "memberValue2"]

        private enum CodingKeys: String, CodingKey {
            case Member
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testPartitionEndpoints() {
        let config = createServiceConfig(
            region: .euwest1,
            endpointProviders: .init(
                ClassicEndpointProvider(
                    serviceEndpoints: ["aws-global": "service.aws.amazon.com"],
                    partitionEndpoints: [.aws: (endpoint: "aws-global", region: .euwest1)]
                )
            )
        )

        #expect(config.region == .euwest1)

        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "test", path: "/", method: .get, configuration: config) }
        #expect(request?.request.url?.absoluteString == "https://service.aws.amazon.com/")
    }

    @available(SotoCore 8.0, *)
    @Test func testCreateAwsRequestWithKeywordInHeader() {
        struct KeywordRequest: AWSEncodableShape {
            let `repeat`: String

            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.repeat, key: "repeat")
            }

            private enum CodingKeys: CodingKey {}
        }
        let config = createServiceConfig()
        let request = KeywordRequest(repeat: "Repeat")
        var awsRequest: AWSHTTPRequest?
        #expect(throws: Never.self) {
            awsRequest = try AWSHTTPRequest(operation: "Keyword", path: "/", method: .post, input: request, configuration: config)
        }
        #expect(awsRequest?.headers[HTTPField.Name("repeat")!] == "Repeat")
    }

    @available(SotoCore 8.0, *)
    @Test func testCreateAwsRequestWithKeywordInQuery() {
        struct KeywordRequest: AWSEncodableShape {
            let `throw`: String

            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeQuery(self.throw, key: "throw")
            }

            private enum CodingKeys: CodingKey {}
        }
        let config = createServiceConfig(region: .cacentral1, service: "s3")

        let request = KeywordRequest(throw: "KeywordRequest")
        var awsRequest: AWSHTTPRequest?
        #expect(throws: Never.self) {
            awsRequest = try AWSHTTPRequest(operation: "Keyword", path: "/", method: .post, input: request, configuration: config)
        }
        #expect(awsRequest?.request.url == URL(string: "https://s3.ca-central-1.amazonaws.com/?throw=KeywordRequest")!)
    }

    @available(SotoCore 8.0, *)
    @Test func testCreateNIORequest() throws {
        let input2 = E()

        let config = createServiceConfig(region: .useast1, service: "kinesis", serviceProtocol: .json(version: "1.1"))

        var awsRequest: AWSHTTPRequest = try AWSHTTPRequest(
            operation: "PutRecord",
            path: "/",
            method: .post,
            input: input2,
            configuration: config
        )

        let signer = AWSSigner(
            credentials: Credential(accessKeyId: "foo", secretAccessKey: "bar"),
            name: config.signingName,
            region: config.region.rawValue
        )

        awsRequest.signHeaders(signer: signer, serviceConfig: config)
        #expect(awsRequest.method == .post)
        #expect(awsRequest.request.authority == "kinesis.us-east-1.amazonaws.com")
        #expect(awsRequest.headers[.contentType] == "application/x-amz-json-1.1")
    }

    @available(SotoCore 8.0, *)
    @Test func testUnsignedClient() throws {
        let input = E()
        let config = createServiceConfig()

        var awsRequest: AWSHTTPRequest = try AWSHTTPRequest(
            operation: "CopyObject",
            path: "/",
            method: .put,
            input: input,
            configuration: config
        )

        let signer = AWSSigner(
            credentials: Credential(accessKeyId: "", secretAccessKey: ""),
            name: config.signingName,
            region: config.region.rawValue
        )

        awsRequest.signHeaders(signer: signer, serviceConfig: config)
        #expect(awsRequest.headers[.authorization] == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testSignedClient() throws {
        let input = E()
        let config = createServiceConfig()

        let signer = AWSSigner(
            credentials: Credential(accessKeyId: "foo", secretAccessKey: "bar"),
            name: config.signingName,
            region: config.region.rawValue
        )

        for httpMethod in [HTTPRequest.Method.get, .head, .put, .delete, .post, .patch] {
            var awsRequest: AWSHTTPRequest = try AWSHTTPRequest(
                operation: "Test",
                path: "/",
                method: httpMethod,
                input: input,
                configuration: config
            )

            awsRequest.signHeaders(signer: signer, serviceConfig: config)
            #expect(awsRequest.headers[.authorization] != nil)
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testProtocolContentType() throws {
        struct Object: AWSEncodableShape {
            let string: String
        }
        struct Object2: AWSEncodableShape {
            var _payload: any AWSEncodableShape { self.payload }
            let payload: AWSHTTPRequestBody

            func encode(to encoder: any Encoder) throws {
                try self.payload.encode(to: encoder)
            }
        }
        let object = Object(string: "Name")
        let object2 = Object2(payload: .init(string: "Payload"))

        let config = createServiceConfig(serviceProtocol: .json(version: "1.1"))
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request = try AWSHTTPRequest(operation: "test", path: "/", method: .post, input: object, configuration: config)
        }
        #expect(request?.headers[.contentType] == "application/x-amz-json-1.1")

        let config2 = createServiceConfig(serviceProtocol: .restjson)
        var request2: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request2 = try AWSHTTPRequest(operation: "test", path: "/", method: .post, input: object, configuration: config2)
        }
        #expect(request2?.headers[.contentType] == "application/json")
        var rawRequest2: AWSHTTPRequest?
        #expect(throws: Never.self) {
            rawRequest2 = try AWSHTTPRequest(operation: "test", path: "/", method: .post, input: object2, configuration: config2)
        }
        #expect(rawRequest2?.headers[.contentType] == "binary/octet-stream")

        let config3 = createServiceConfig(serviceProtocol: .query)
        var request3: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request3 = try AWSHTTPRequest(operation: "test", path: "/", method: .post, input: object, configuration: config3)
        }
        #expect(request3?.headers[.contentType] == "application/x-www-form-urlencoded; charset=utf-8")

        let config4 = createServiceConfig(serviceProtocol: .ec2)
        var request4: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request4 = try AWSHTTPRequest(operation: "test", path: "/", method: .post, input: object, configuration: config4)
        }
        #expect(request4?.headers[.contentType] == "application/x-www-form-urlencoded; charset=utf-8")

        let config5 = createServiceConfig(serviceProtocol: .restxml)
        var request5: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request5 = try AWSHTTPRequest(operation: "test", path: "/", method: .post, input: object, configuration: config5)
        }
        #expect(request5?.headers[.contentType] == "application/octet-stream")
    }

    @available(SotoCore 8.0, *)
    @Test func testHeaderEncoding() {
        struct Input: AWSEncodableShape {
            let h: String
            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.h, key: "header-member")
            }

            private enum CodingKeys: CodingKey {}
        }
        let input = Input(h: "TestHeader")
        let config = createServiceConfig()
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[HTTPField.Name("header-member")!] == "TestHeader")
    }

    @available(SotoCore 8.0, *)
    @Test func testHeaderDateEncoding() {
        struct Input: AWSEncodableShape {
            let httpDate: Date
            @OptionalCustomCoding<ISO8601DateCoder>
            var iso8601Date: Date?

            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.httpDate, key: "date")
                requestContainer.encodeHeader(self._iso8601Date, key: "iso8601-date")
            }

            private enum CodingKeys: CodingKey {}
        }
        let input = Input(
            httpDate: Date(timeIntervalSince1970: 1_000_000),
            iso8601Date: Date(timeIntervalSince1970: 1_000_000)
        )
        let config = createServiceConfig()
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.date] == "Mon, 12 Jan 1970 13:46:40 GMT")
        #expect(request?.headers[HTTPField.Name("iso8601-date")!] == "1970-01-12T13:46:40.000Z")
    }

    @available(SotoCore 8.0, *)
    @Test func testHeaderEncodedArray() {
        enum Attribute: String, CustomStringConvertible {
            case eTag = "ETag"
            case objectSize = "ObjectSize"
            var description: String { self.rawValue }
        }
        struct Input: AWSEncodableShape {
            let list: [Attribute]
            let optionalList: [String]?
            let emptyList: [Int]
            let nilList: [String]?

            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.list, key: "list")
                requestContainer.encodeHeader(self.optionalList, key: "optional-list")
                requestContainer.encodeHeader(self.emptyList, key: "empty-list")
                requestContainer.encodeHeader(self.nilList, key: "nil-list")
            }

            private enum CodingKeys: CodingKey {}
        }
        let input = Input(list: [.eTag, .objectSize], optionalList: ["a", "b", "c"], emptyList: [], nilList: nil)
        let config = createServiceConfig()
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[HTTPField.Name("list")!] == "ETag,ObjectSize")
        #expect(request?.headers[HTTPField.Name("optional-list")!] == "a,b,c")
        #expect(request?.headers[HTTPField.Name("empty-list")!] == nil)
        #expect(request?.headers[HTTPField.Name("nil-list")!] == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testHeaderPrefix() {
        struct Input: AWSEncodableShape {
            let content: [String: String]
            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.content, key: "x-aws-metadata-")
            }

            private enum CodingKeys: CodingKey {}
        }
        let input = Input(content: ["one": "first", "two": "second"])
        let config = createServiceConfig(region: .useast2, service: "myservice", serviceProtocol: .restxml)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[HTTPField.Name("x-aws-metadata-one")!] == "first")
        #expect(request?.headers[HTTPField.Name("x-aws-metadata-two")!] == "second")
    }

    @available(SotoCore 8.0, *)
    @Test func testURIEncoding() {
        struct Input: AWSEncodableShape {
            let u: String
            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodePath(self.u, key: "key")
            }

            private enum CodingKeys: CodingKey {}
        }
        let input = Input(u: "MyKey")
        let config = createServiceConfig(region: .cacentral1, service: "s3")
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request = try AWSHTTPRequest(operation: "Test", path: "/{key}", method: .get, input: input, configuration: config)
        }
        #expect(request?.request.url?.absoluteString == "https://s3.ca-central-1.amazonaws.com/MyKey")
    }

    struct QueryProtocol {
        @available(SotoCore 8.0, *)
        @Test func testQueryEncoding() {
            struct Input: AWSEncodableShape {
                let p: String?
                let q: String
                let r: String?
                func encode(to encoder: any Encoder) throws {
                    _ = encoder.container(keyedBy: CodingKeys.self)
                    let requestContainer = encoder.awsRequestContainer
                    requestContainer.encodeQuery(self.p, key: "puery")
                    requestContainer.encodeQuery(self.q, key: "query")
                    requestContainer.encodeQuery(self.r, key: "ruery")
                }

                private enum CodingKeys: CodingKey {}
            }
            let input = Input(p: "hmmm", q: "=3+5897^sdfjh&", r: nil)
            let config = createServiceConfig(region: .useast1)
            var request: AWSHTTPRequest?
            #expect(throws: Never.self) {
                request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config)
            }
            #expect(request?.request.url?.absoluteString == "https://test.us-east-1.amazonaws.com/?puery=hmmm&query=%3D3%2B5897%5Esdfjh%26")
        }

        @available(SotoCore 8.0, *)
        @Test func testQueryEncodedArray() {
            struct Input: AWSEncodableShape {
                let q: [String]?
                func encode(to encoder: any Encoder) throws {
                    _ = encoder.container(keyedBy: CodingKeys.self)
                    let requestContainer = encoder.awsRequestContainer
                    requestContainer.encodeQuery(self.q, key: "query")
                }

                private enum CodingKeys: CodingKey {}
            }
            let input = Input(q: ["=3+5897^sdfjh&", "test"])
            let config = createServiceConfig(region: .useast1)

            var request: AWSHTTPRequest?
            #expect(throws: Never.self) {
                request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config)
            }
            #expect(request?.request.url?.absoluteString == "https://test.us-east-1.amazonaws.com/?query=%3D3%2B5897%5Esdfjh%26&query=test")
        }

        @available(SotoCore 8.0, *)
        @Test func testQueryEncodedDictionary() {
            struct Input: AWSEncodableShape {
                let q: [String: Int]?
                func encode(to encoder: any Encoder) throws {
                    _ = encoder.container(keyedBy: CodingKeys.self)
                    let requestContainer = encoder.awsRequestContainer
                    requestContainer.encodeQuery(self.q)
                }

                private enum CodingKeys: CodingKey {}
            }
            let input = Input(q: ["one": 1, "two": 2])
            let config = createServiceConfig(region: .useast2, service: "myservice")
            var request: AWSHTTPRequest?
            #expect(throws: Never.self) {
                request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config)
            }
            #expect(request?.request.url?.absoluteString == "https://myservice.us-east-2.amazonaws.com/?one=1&two=2")
        }

        @available(SotoCore 8.0, *)
        @Test func testQueryDate() {
            struct Input: AWSEncodableShape {
                let d: Date?
                func encode(to encoder: any Encoder) throws {
                    _ = encoder.container(keyedBy: CodingKeys.self)
                    let requestContainer = encoder.awsRequestContainer
                    requestContainer.encodeQuery(self.d, key: "d")
                }

                private enum CodingKeys: CodingKey {}
            }
            let input = Input(d: Date(timeIntervalSince1970: 1_000_000))
            let config = createServiceConfig(region: .useast2, service: "myservice")
            var request: AWSHTTPRequest?
            #expect(throws: Never.self) {
                request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config)
            }
            #expect(request?.request.url?.absoluteString == "https://myservice.us-east-2.amazonaws.com/?d=1000000")
        }

        @available(SotoCore 8.0, *)
        @Test func testQueryInPath() {
            struct Input: AWSEncodableShape {
                let q: String
                func encode(to encoder: any Encoder) throws {
                    _ = encoder.container(keyedBy: CodingKeys.self)
                    let requestContainer = encoder.awsRequestContainer
                    requestContainer.encodeQuery(self.q, key: "query")
                }

                private enum CodingKeys: CodingKey {}
            }
            let input = Input(q: "path")
            let config = createServiceConfig(region: .useast1)
            var request: AWSHTTPRequest?
            #expect(throws: Never.self) {
                request = try AWSHTTPRequest(operation: "Test", path: "/?test=true", method: .get, input: input, configuration: config)
            }
            #expect(request?.request.url?.absoluteString == "https://test.us-east-1.amazonaws.com/?query=path&test=true")
        }

        @available(SotoCore 8.0, *)
        @Test func testQueryProtocolEmptyRequest() {
            let config = createServiceConfig(region: .useast2, service: "myservice", serviceProtocol: .query)
            var request: AWSHTTPRequest?
            #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, configuration: config) }
            #expect(request?.body.asString() == "Action=Test&Version=01-01-2001")
        }
    }

    struct XMLProtocol {
        @available(SotoCore 8.0, *)
        @Test func testCreateWithXMLNamespace() throws {
            struct Input: AWSEncodableShape {
                public static let _xmlNamespace: String? = "https://test.amazonaws.com/doc/2020-03-11/"
                let number: Int
            }
            let input = Input(number: 5)
            let xmlConfig = createServiceConfig(serviceProtocol: .restxml)
            var request: AWSHTTPRequest?
            #expect(throws: Never.self) {
                request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: xmlConfig)
            }
            guard case .byteBuffer(let buffer) = request?.body.storage else {
                Issue.record("Shouldn't get here")
                return
            }
            let element = try XML.Document(buffer: buffer).rootElement()
            #expect(element?.xmlString == "<Input xmlns=\"https://test.amazonaws.com/doc/2020-03-11/\"><number>5</number></Input>")
        }

        @available(SotoCore 8.0, *)
        @Test func testServiceXMLNamespace() throws {
            struct Input: AWSEncodableShape {
                let number: Int
            }
            let input = Input(number: 5)
            let xmlConfig = createServiceConfig(serviceProtocol: .restxml, xmlNamespace: "https://test.amazonaws.com/doc/2020-03-11/")
            var request: AWSHTTPRequest?
            #expect(throws: Never.self) {
                request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: xmlConfig)
            }
            guard case .byteBuffer(let buffer) = request?.body.storage else {
                Issue.record("Shouldn't get here")
                return
            }
            let element = try XML.Document(buffer: buffer).rootElement()
            #expect(element?.xmlString == "<Input xmlns=\"https://test.amazonaws.com/doc/2020-03-11/\"><number>5</number></Input>")
        }

        @available(SotoCore 8.0, *)
        @Test func testXMLPayload() throws {
            struct Payload: AWSEncodableShape {
                let number: Int
            }
            struct Input: AWSEncodableShape {
                static let _xmlRootNodeName: String? = "Payload"
                let payload: Payload

                func encode(to encoder: any Encoder) throws {
                    try self.payload.encode(to: encoder)
                }
            }
            let input = Input(payload: .init(number: 12_345_678))
            let config = createServiceConfig(serviceProtocol: .restxml)
            let request = try AWSHTTPRequest(
                operation: "Test",
                path: "/",
                method: .post,
                input: input,
                configuration: config
            )

            #expect(request.body.asString() == #"<?xml version="1.0" encoding="UTF-8"?><Payload><number>12345678</number></Payload>"#)
        }
    }

    struct JsonProtocol {
        @available(SotoCore 8.0, *)
        @Test func testDataInPayload() {
            struct DataContainer: AWSEncodableShape {
                let data: Data
            }
            struct J: AWSEncodableShape {
                var _payload: DataContainer { self.dataContainer }
                let dataContainer: DataContainer
            }
            let input = J(dataContainer: DataContainer(data: Data("test data".utf8)))
            let jsonConfig = createServiceConfig(serviceProtocol: .json(version: "1.1"))
            #expect(throws: Never.self) {
                try AWSHTTPRequest(operation: "PutRecord", path: "/", method: .post, input: input, configuration: jsonConfig)
            }
        }

        @available(SotoCore 8.0, *)
        @Test func testJSONPayload() throws {
            struct Payload: AWSEncodableShape {
                let number: Int
            }
            struct Input: AWSEncodableShape {
                var _payload: Payload { self.payload }
                let payload: Payload

                func encode(to encoder: any Encoder) throws {
                    try self.payload.encode(to: encoder)
                }
            }
            let input = Input(payload: .init(number: 12_345_678))
            let config = createServiceConfig(serviceProtocol: .json(version: "1.0"))
            let request = try AWSHTTPRequest(
                operation: "Test",
                path: "/",
                method: .post,
                input: input,
                configuration: config
            )

            #expect(request.body.asString() == #"{"number":12345678}"#)
        }

        /// JSON requests require a body even if there is no data if method isn't get, head, delete
        @available(SotoCore 8.0, *)
        @Test(arguments: [
            (HTTPRequest.Method.get, true),
            (HTTPRequest.Method.head, true),
            (HTTPRequest.Method.delete, true),
            (HTTPRequest.Method.put, false),
            (HTTPRequest.Method.patch, false),
        ]) func testJsonNoInput(method: HTTPRequest.Method, isEmpty: Bool) throws {
            let config = createServiceConfig(serviceProtocol: .json(version: "1.0"))
            let request = try AWSHTTPRequest(operation: "Test", path: "/", method: method, configuration: config)
            if isEmpty {
                #expect(request.body.isEmpty)
                #expect(request.headers[.contentType] == nil)
            } else {
                #expect(request.body.asString() == "{}")
                #expect(request.headers[.contentType] == "application/x-amz-json-1.0")
            }
        }

        /// Test JSON request body with an empty input. Different should not output a body if it is empty ie `{}`
        @available(SotoCore 8.0, *)
        @Test(arguments: [
            (HTTPRequest.Method.get, true),
            (HTTPRequest.Method.head, true),
            (HTTPRequest.Method.delete, true),
            (HTTPRequest.Method.put, false),
            (HTTPRequest.Method.patch, false),
        ]) func testJsonEmptyInput(method: HTTPRequest.Method, isEmpty: Bool) throws {
            struct Input: AWSEncodableShape {}
            let input = Input()
            let config = createServiceConfig(serviceProtocol: .json(version: "1.0"))
            let request = try AWSHTTPRequest(operation: "Test", path: "/", method: method, input: input, configuration: config)
            if isEmpty {
                #expect(request.body.isEmpty)
                #expect(request.headers[.contentType] == nil)
            } else {
                #expect(request.body.asString() == "{}")
                #expect(request.headers[.contentType] == "application/x-amz-json-1.0")
            }
        }

        @available(SotoCore 8.0, *)
        @Test func testJSONPayloadAndHeader() throws {
            struct Payload: AWSEncodableShape {
                let number: Int
            }
            struct Input: AWSEncodableShape {
                var _payload: Payload { self.payload }
                let payload: Payload
                let contentType: String

                func encode(to encoder: any Encoder) throws {
                    let requestContainer = encoder.awsRequestContainer
                    requestContainer.encodeHeader(self.contentType, key: "content-type")
                    try self.payload.encode(to: encoder)
                }
            }
            let input = Input(payload: .init(number: 12_345_678), contentType: "image/jpeg")
            let config = createServiceConfig(serviceProtocol: .json(version: "1.0"))
            let request = try AWSHTTPRequest(
                operation: "Test",
                path: "/",
                method: .post,
                input: input,
                configuration: config
            )

            #expect(request.body.asString() == #"{"number":12345678}"#)
            #expect(request.headers[.contentType] == "image/jpeg")
        }
    }

    struct EC2Protocol {
        /// Verify EC2 variables start with a capital letter
        @available(SotoCore 8.0, *)
        @Test func testEC2ClientRequest() {
            struct Input: AWSEncodableShape {
                let array: [String]
            }
            let input = Input(array: ["entry1", "entry2"])
            let config = createServiceConfig(serviceProtocol: .ec2, apiVersion: "2013-12-02")
            var request: AWSHTTPRequest?
            #expect(throws: Never.self) {
                request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config)
            }
            #expect(request?.body.asString() == "Action=Test&Array.1=entry1&Array.2=entry2&Version=2013-12-02")
        }
    }
    @available(SotoCore 8.0, *)
    @Test func testPercentEncodePath() {
        struct Input: AWSEncodableShape {
            let path: String
            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodePath(self.path, key: "path")
            }

            private enum CodingKeys: CodingKey {}
        }
        let input = Input(path: "Test me/once+?")
        let config = createServiceConfig(endpointProviders: .init(.static("https://test.com")))
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request = try AWSHTTPRequest(operation: "Test", path: "/{path+}", method: .get, input: input, configuration: config)
        }
        #expect(request?.request.url?.absoluteString == "https://test.com/Test%20me/once%2B%3F")
        #expect(throws: Never.self) {
            request = try AWSHTTPRequest(operation: "Test", path: "/{path}", method: .get, input: input, configuration: config)
        }
        #expect(request?.request.url?.absoluteString == "https://test.com/Test%20me%2Fonce%2B%3F")
    }

    @available(SotoCore 8.0, *)
    @Test func testSortedArrayQuery() {
        struct Input: AWSEncodableShape {
            let items: [String]
            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeQuery(self.items, key: "item")
            }

            private enum CodingKeys: CodingKey {}
        }
        let input = Input(items: ["orange", "apple"])
        let config = createServiceConfig(endpointProviders: .init(.static("https://test.com")))
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.request.url == URL(string: "https://test.com/?item=apple&item=orange")!)
    }

    @available(SotoCore 8.0, *)
    @Test func testCustomEncoderInQuery() {
        struct Input: AWSEncodableShape {
            @OptionalCustomCoding<HTTPHeaderDateCoder>
            var date: Date?
            @CustomCoding<StandardArrayCoder>
            var values: [Int]
            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeQuery(self._date, key: "date")
                requestContainer.encodeQuery(self._values, key: "values")
            }

            private enum CodingKeys: CodingKey {}
        }
        let input = Input(date: Date(timeIntervalSince1970: 10_000_000), values: [1])
        let config = createServiceConfig(endpointProviders: .init(.static("https://test.com")))
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.request.url?.absoluteString == "https://test.com/?date=Sun%2C%2026%20Apr%201970%2017%3A46%3A40%20GMT")
    }

    /// Test host prefix
    @available(SotoCore 8.0, *)
    @Test func testHostPrefix() throws {
        struct Input: AWSEncodableShape {}
        let input = Input()
        let config = createServiceConfig(serviceProtocol: .json(version: "1.0"), endpointProviders: .init(.static("https://test.com")))
        let request = try AWSHTTPRequest(
            operation: "Test",
            path: "/",
            method: .post,
            input: input,
            hostPrefix: "foo.",
            configuration: config
        )
        #expect(request.request.url?.absoluteString == "https://foo.test.com/")
    }

    /// Test host prefix without input
    @available(SotoCore 8.0, *)
    @Test func testHostPrefixWithoutInput() throws {
        struct Input: AWSEncodableShape {}
        let config = createServiceConfig(serviceProtocol: .json(version: "1.0"), endpointProviders: .init(.static("https://test.com")))
        let request = try AWSHTTPRequest(
            operation: "Test",
            path: "/",
            method: .post,
            hostPrefix: "foo.",
            configuration: config
        )
        #expect(request.request.url?.absoluteString == "https://foo.test.com/")
    }

    /// Test host prefix
    @available(SotoCore 8.0, *)
    @Test func testHostPrefixLabel() throws {
        struct Input: AWSEncodableShape {
            let accountId: String
            func encode(to encoder: any Encoder) throws {
                _ = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHostPrefix(self.accountId, key: "AccountId")
            }

            private enum CodingKeys: CodingKey {}
        }
        let input = Input(accountId: "12345678")
        let config = createServiceConfig(serviceProtocol: .json(version: "1.0"), endpointProviders: .init(.static("https://test.com")))
        let request = try AWSHTTPRequest(
            operation: "Test",
            path: "/",
            method: .post,
            input: input,
            hostPrefix: "{AccountId}.",
            configuration: config
        )

        #expect(request.request.url?.absoluteString == "https://12345678.test.com/")
    }

    /// Test disable S3 chunked upload flag works
    @available(SotoCore 8.0, *)
    @Test func testDisableS3ChunkedUpload() throws {
        struct Input: AWSEncodableShape {
            var _payload: AWSHTTPRequestBody { self.payload }
            public static let _options: AWSShapeOptions = [.rawPayload, .allowStreaming]
            public static let _payloadPath: String = "payload"
            let payload: AWSHTTPRequestBody
            let member: String

            private enum CodingKeys: String, CodingKey {
                case member
            }
        }
        let config = createServiceConfig(service: "s3", signingName: "s3", serviceProtocol: .restxml, options: .s3DisableChunkedUploads)
        let signer = AWSSigner(
            credentials: Credential(accessKeyId: "foo", secretAccessKey: "bar"),
            name: config.signingName,
            region: config.region.rawValue
        )
        let buffer = ByteBuffer(string: "This is a test")
        let stream = AWSHTTPRequestBody(asyncSequence: buffer.asyncSequence(chunkSize: 16), length: buffer.readableBytes)
        let input = Input(payload: stream, member: "test")
        var optionalAWSRequest: AWSHTTPRequest?
        #expect(throws: Never.self) {
            optionalAWSRequest = try AWSHTTPRequest(operation: "Test", path: "/", method: .post, input: input, configuration: config)
        }
        var awsRequest = try #require(optionalAWSRequest)
        awsRequest.signHeaders(signer: signer, serviceConfig: config)
        #expect(awsRequest.headers[.xAmzDecodedContentLength] == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testRequiredMD5Checksum() {
        struct Input: AWSEncodableShape {
            static let _options: AWSShapeOptions = .checksumRequired
            let q: [String]
        }
        let input = Input(q: ["one", "two", "three", "four"])
        let config = createServiceConfig(region: .useast2, service: "myservice")
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.contentMD5] == "3W1MVcXgkODdv+m6VeZqdQ==")
    }

    @available(SotoCore 8.0, *)
    @Test func testMD5ChecksumHeader() {
        struct Input: AWSEncodableShape {
            static let _options: AWSShapeOptions = .md5ChecksumHeader
            let q: [String]
        }
        let input = Input(q: ["one", "two", "three", "four"])
        let config = createServiceConfig(region: .useast2, service: "myservice", options: .calculateMD5)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.contentMD5] == "3W1MVcXgkODdv+m6VeZqdQ==")

        let config2 = createServiceConfig(region: .useast2, service: "myservice")
        var request2: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request2 = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config2)
        }
        #expect(request2?.headers[.contentMD5] == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testMD5ChecksumSetAlready() {
        struct Input: AWSEncodableShape {
            static let _options: AWSShapeOptions = .checksumRequired
            let checksum: String?
            let q: [String: Int]
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.checksum, key: "Content-MD5")
                try container.encode(self.q, forKey: .q)
            }

            private enum CodingKeys: String, CodingKey {
                case q
            }
        }
        let input = Input(checksum: "Set already", q: ["one": 1, "two": 2])
        let config = createServiceConfig(region: .useast2, service: "myservice")
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.contentMD5] == "Set already")
    }

    @available(SotoCore 8.0, *)
    @Test func testSHA1Checksum() {
        struct Input: AWSEncodableShape {
            static let _options: AWSShapeOptions = .checksumHeader
            let q: [String]
            let checksum: String
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.checksum, key: "x-amz-sdk-checksum-algorithm")
                try container.encode(self.q, forKey: .q)
            }

            private enum CodingKeys: String, CodingKey {
                case q
            }
        }
        let input = Input(q: ["one", "two", "three", "four"], checksum: "SHA1")
        let config = createServiceConfig(region: .useast2, service: "myservice", serviceProtocol: .restxml)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.xAmzChecksumSHA1] == "wVl5w+ffNcoxzbahfTthTZsuivs=")
    }

    @available(SotoCore 8.0, *)
    @Test func testCRC32Checksum() {
        struct Input: AWSEncodableShape {
            static let _options: AWSShapeOptions = .checksumHeader
            let q: [String]
            let checksum: String
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.checksum, key: "x-amz-sdk-checksum-algorithm")
                try container.encode(self.q, forKey: .q)
            }

            private enum CodingKeys: String, CodingKey {
                case q
            }
        }
        let input = Input(q: ["one", "two", "three", "four"], checksum: "CRC32")
        let config = createServiceConfig(region: .useast2, service: "myservice", serviceProtocol: .restxml)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.xAmzChecksumCRC32] == "BNgzYg==")
    }

    @available(SotoCore 8.0, *)
    @Test func testCRC32CChecksum() {
        struct Input: AWSEncodableShape {
            static let _options: AWSShapeOptions = .checksumHeader
            let q: [String]
            let checksum: String
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.checksum, key: "x-amz-sdk-checksum-algorithm")
                try container.encode(self.q, forKey: .q)
            }

            private enum CodingKeys: String, CodingKey {
                case q
            }
        }
        let input = Input(q: ["one", "two", "three", "four"], checksum: "CRC32C")
        let config = createServiceConfig(region: .useast2, service: "myservice", serviceProtocol: .restxml)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.xAmzChecksumCRC32C] == "CJR8DA==")
    }

    @available(SotoCore 8.0, *)
    @Test func testSHA256Checksum() {
        struct Input: AWSEncodableShape {
            static let _options: AWSShapeOptions = .checksumHeader
            let q: [String]
            let checksum: String
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.checksum, key: "x-amz-sdk-checksum-algorithm")
                try container.encode(self.q, forKey: .q)
            }

            private enum CodingKeys: String, CodingKey {
                case q
            }
        }
        let input = Input(q: ["one", "two", "three", "four"], checksum: "SHA256")
        let config = createServiceConfig(region: .useast2, service: "myservice", serviceProtocol: .restxml)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.xAmzChecksumSHA256] == "QTQclc9fXffjuWqvYJnh/EUMgSdZcp1uOoUeq4SmiFY=")
    }

    @available(SotoCore 8.0, *)
    @Test func testXXHASH64Checksum() {
        struct Input: AWSEncodableShape {
            static let _options: AWSShapeOptions = .checksumHeader
            let q: [String]
            let checksum: String
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.checksum, key: "x-amz-sdk-checksum-algorithm")
                try container.encode(self.q, forKey: .q)
            }

            private enum CodingKeys: String, CodingKey {
                case q
            }
        }
        let input = Input(q: ["one", "two", "three", "four"], checksum: "XXHASH64")
        let config = createServiceConfig(region: .useast2, service: "myservice", serviceProtocol: .restxml)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.xAmzChecksumXXHASH64] == "R+oh5RLZ6s8=")
    }

    @available(SotoCore 8.0, *)
    @Test func testXXHASH3Checksum() {
        struct Input: AWSEncodableShape {
            static let _options: AWSShapeOptions = .checksumHeader
            let q: [String]
            let checksum: String
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.checksum, key: "x-amz-sdk-checksum-algorithm")
                try container.encode(self.q, forKey: .q)
            }

            private enum CodingKeys: String, CodingKey {
                case q
            }
        }
        let input = Input(q: ["one", "two", "three", "four"], checksum: "XXHASH3")
        let config = createServiceConfig(region: .useast2, service: "myservice", serviceProtocol: .restxml)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.xAmzChecksumXXHASH3] == "u8DpeCCkx4M=")
    }

    @available(SotoCore 8.0, *)
    @Test func testXXHASH128Checksum() {
        struct Input: AWSEncodableShape {
            static let _options: AWSShapeOptions = .checksumHeader
            let q: [String]
            let checksum: String
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                let requestContainer = encoder.awsRequestContainer
                requestContainer.encodeHeader(self.checksum, key: "x-amz-sdk-checksum-algorithm")
                try container.encode(self.q, forKey: .q)
            }

            private enum CodingKeys: String, CodingKey {
                case q
            }
        }
        let input = Input(q: ["one", "two", "three", "four"], checksum: "XXHASH128")
        let config = createServiceConfig(region: .useast2, service: "myservice", serviceProtocol: .restxml)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) { request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: input, configuration: config) }
        #expect(request?.headers[.xAmzChecksumXXHASH128] == "y+v9w4D1PZYYVPN7Z7nUDg==")
    }

    @available(SotoCore 8.0, *)
    @Test func testDocument() throws {
        struct Input: AWSEncodableShape {
            let doc: AWSDocument
        }
        let config = createServiceConfig(region: .useast2, service: "myservice", serviceProtocol: .restjson)
        var request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: Input(doc: "Hello"), configuration: config)
        #expect(request.body.asString() == #"{"doc":"Hello"}"#)
        request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: Input(doc: .integer(4)), configuration: config)
        #expect(request.body.asString() == #"{"doc":4}"#)
        request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: Input(doc: .double(5.25)), configuration: config)
        #expect(request.body.asString() == #"{"doc":5.25}"#)
        request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: Input(doc: .double(5.25)), configuration: config)
        #expect(request.body.asString() == #"{"doc":5.25}"#)
        request = try AWSHTTPRequest(operation: "Test", path: "/", method: .get, input: Input(doc: false), configuration: config)
        #expect(request.body.asString() == #"{"doc":false}"#)
        request = try AWSHTTPRequest(
            operation: "Test",
            path: "/",
            method: .get,
            input: Input(doc: .array([.string("Hello"), .string("World")])),
            configuration: config
        )
        #expect(request.body.asString() == #"{"doc":["Hello","World"]}"#)
        request = try AWSHTTPRequest(
            operation: "Test",
            path: "/",
            method: .get,
            input: Input(doc: .map(["first": .integer(1), "second": 2])),
            configuration: config
        )
        #expect(request.body.asString() == #"{"doc":{"first":1,"second":2}}"# || request.body.asString() == #"{"doc":{"second":2,"first":1}}"#)
    }
}
