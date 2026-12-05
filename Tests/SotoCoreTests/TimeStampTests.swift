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

import Foundation
import HTTPTypes
import NIOCore
import SotoTestUtils
import SotoXML
import Testing

@testable @_spi(SotoInternal) import SotoCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

class TimeStampTests {
    private let dateFormatter: DateFormatter = {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        return dateFormatter
    }()

    @available(SotoCore 8.0, *)
    struct A: Codable {
        let date: Date
    }

    @available(SotoCore 8.0, *)
    @Test func testDecodeJSON() async throws {
        do {
            struct A: AWSDecodableShape {
                let date: Date
            }
            let byteBuffer = ByteBuffer(string: "{\"date\": 234876345}")
            let response = AWSHTTPResponse(response: HTTPResponse(status: .ok), body: .init(buffer: byteBuffer))
            let a: A = try response.generateOutputShape(operation: "TestOperation", serviceProtocol: .json(version: "1.1"))
            #expect(a.date.timeIntervalSince1970 == 234_876_345)
        } catch {
            Issue.record("\(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testEncodeJSON() async throws {
        struct A: AWSEncodableShape {
            var date: Date
        }
        let a = A(date: Date(timeIntervalSince1970: 23_984_978_378))
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request = try AWSHTTPRequest(operation: "test", path: "/", method: .get, input: a, configuration: createServiceConfig())
        }
        #expect(request?.body.asString() == "{\"date\":23984978378}")
    }

    @available(SotoCore 8.0, *)
    @Test func testDecodeXML() async throws {
        do {
            struct A: AWSDecodableShape {
                let date: Date
                let date2: Date
            }
            let byteBuffer = ByteBuffer(string: "<A><date>2017-01-01T00:01:00.000Z</date><date2>2017-01-01T00:02:00Z</date2></A>")
            let response = AWSHTTPResponse(response: HTTPResponse(status: .ok), body: .init(buffer: byteBuffer))
            let a: A = try response.generateOutputShape(operation: "TestOperation", serviceProtocol: .restxml)
            #expect(self.dateFormatter.string(from: a.date) == "2017-01-01T00:01:00.000Z")
            #expect(self.dateFormatter.string(from: a.date2) == "2017-01-01T00:02:00.000Z")
        } catch {
            Issue.record("\(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testEncodeXML() async throws {
        struct A: AWSEncodableShape {
            var date: Date
        }
        let a = A(date: dateFormatter.date(from: "2017-11-01T00:15:00.000Z")!)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request = try AWSHTTPRequest(
                operation: "test",
                path: "/",
                method: .get,
                input: a,
                configuration: createServiceConfig(serviceProtocol: .restxml)
            )
        }
        #expect(request?.body.asString() == "<?xml version=\"1.0\" encoding=\"UTF-8\"?><A><date>2017-11-01T00:15:00.000Z</date></A>")
    }

    @available(SotoCore 8.0, *)
    @Test func testEncodeQuery() async throws {
        struct A: AWSEncodableShape {
            var date: Date
        }
        let a = A(date: dateFormatter.date(from: "2017-11-01T00:15:00.000Z")!)
        var request: AWSHTTPRequest?
        #expect(throws: Never.self) {
            request = try AWSHTTPRequest(
                operation: "test",
                path: "/",
                method: .get,
                input: a,
                configuration: createServiceConfig(serviceProtocol: .query)
            )
        }
        #expect(request?.body.asString() == "Action=test&Version=01-01-2001&date=2017-11-01T00%3A15%3A00.000Z")
    }

    @available(SotoCore 8.0, *)
    @Test func testDecodeHeader() async throws {
        do {
            struct A: AWSDecodableShape {
                let date: Date
                public init(from decoder: any Decoder) throws {
                    let response = decoder.awsResponseContainer
                    self.date = try response.decodeHeader(Date.self, key: "Date")
                }
            }
            let response = AWSHTTPResponse(response: HTTPResponse(status: .ok, headerFields: [.date: "Tue, 15 Nov 1994 12:45:27 GMT"]))
            let a: A = try response.generateOutputShape(operation: "TestOperation", serviceProtocol: .restxml)
            #expect(self.dateFormatter.string(from: a.date) == "1994-11-15T12:45:27.000Z")
        } catch {
            Issue.record("\(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testDecodeISOFromXML() async throws {
        do {
            struct A: AWSDecodableShape {
                @CustomCoding<ISO8601DateCoder> var date: Date
            }
            let byteBuffer = ByteBuffer(string: "<A><date>2017-01-01T00:01:00.000Z</date></A>")
            let response = AWSHTTPResponse(response: HTTPResponse(status: .ok), body: .init(buffer: byteBuffer))
            let a: A = try response.generateOutputShape(operation: "TestOperation", serviceProtocol: .restxml)
            #expect(self.dateFormatter.string(from: a.date) == "2017-01-01T00:01:00.000Z")
        } catch {
            Issue.record("\(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testDecodeISONoMillisecondFromXML() async throws {
        do {
            struct A: AWSDecodableShape {
                @CustomCoding<ISO8601DateCoder> var date: Date
            }
            let byteBuffer = ByteBuffer(string: "<A><date>2017-01-01T00:01:00Z</date></A>")
            let response = AWSHTTPResponse(response: HTTPResponse(status: .ok), body: .init(buffer: byteBuffer))
            let a: A = try response.generateOutputShape(operation: "TestOperation", serviceProtocol: .restxml)
            #expect(self.dateFormatter.string(from: a.date) == "2017-01-01T00:01:00.000Z")
        } catch {
            Issue.record("\(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testDecodeHttpFormattedTimestamp() async throws {
        do {
            struct A: AWSDecodableShape {
                @CustomCoding<HTTPHeaderDateCoder> var date: Date
            }
            let xml = "<A><date>Tue, 15 Nov 1994 12:45:26 GMT</date></A>"
            let byteBuffer = ByteBuffer(string: xml)
            let response = AWSHTTPResponse(response: HTTPResponse(status: .ok), body: .init(buffer: byteBuffer))
            let a: A = try response.generateOutputShape(operation: "TestOperation", serviceProtocol: .restxml)
            #expect(self.dateFormatter.string(from: a.date) == "1994-11-15T12:45:26.000Z")
        } catch {
            Issue.record("\(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testDecodeUnixEpochTimestamp() async throws {
        do {
            struct A: AWSDecodableShape {
                @CustomCoding<UnixEpochDateCoder> var date: Date
            }
            let xml = "<A><date>1221382800</date></A>"
            let byteBuffer = ByteBuffer(string: xml)
            let response = AWSHTTPResponse(response: HTTPResponse(status: .ok), body: .init(buffer: byteBuffer))
            let a: A = try response.generateOutputShape(operation: "TestOperation", serviceProtocol: .restxml)
            #expect(self.dateFormatter.string(from: a.date) == "2008-09-14T09:00:00.000Z")
        } catch {
            Issue.record("\(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testEncodeISO8601ToXML() async throws {
        struct A: AWSEncodableShape {
            @CustomCoding<ISO8601DateCoder> var date: Date
        }
        let a = A(date: dateFormatter.date(from: "2019-05-01T00:00:00.052Z")!)
        let request = try AWSHTTPRequest(
            operation: "test",
            path: "/",
            method: .get,
            input: a,
            configuration: createServiceConfig(serviceProtocol: .restxml)
        )

        #expect(request.body.asString() == "<?xml version=\"1.0\" encoding=\"UTF-8\"?><A><date>2019-05-01T00:00:00.052Z</date></A>")
    }

    @available(SotoCore 8.0, *)
    @Test func testEncodeHTTPHeaderToJSON() async throws {
        struct A: AWSEncodableShape {
            @CustomCoding<HTTPHeaderDateCoder> var date: Date
        }
        let a = A(date: dateFormatter.date(from: "2019-05-01T00:00:00.001Z")!)
        let request = try AWSHTTPRequest(operation: "test", path: "/", method: .get, input: a, configuration: createServiceConfig())

        #expect(request.body.asString() == "{\"date\":\"Wed, 01 May 2019 00:00:00 GMT\"}")
    }

    @available(SotoCore 8.0, *)
    @Test func testEncodeUnixEpochToJSON() async throws {
        struct A: AWSEncodableShape {
            @CustomCoding<UnixEpochDateCoder> var date: Date
        }
        let a = A(date: Date(timeIntervalSince1970: 23_983_978_378))
        let request = try AWSHTTPRequest(operation: "test", path: "/", method: .get, input: a, configuration: createServiceConfig())

        #expect(request.body.asString() == "{\"date\":23983978378}")
    }
}
