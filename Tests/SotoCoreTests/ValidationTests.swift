//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2017-2020 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import Testing

@testable import SotoCore

class ValidationTests {
    /// test validation
    func testValidationFail(_ shape: any AWSEncodableShape, sourceLocation: SourceLocation = #_sourceLocation) {
        do {
            try shape.validate()
            Issue.record("Validation should fail", sourceLocation: sourceLocation)
        } catch let error as AWSClientError where error == AWSClientError.validationError {
            print(error.message ?? "")
        } catch {
            Issue.record(error, sourceLocation: sourceLocation)
        }
    }

    func testValidationSuccess(_ shape: any AWSEncodableShape, sourceLocation: SourceLocation = #_sourceLocation) {
        do {
            try shape.validate()
        } catch {
            Issue.record(error, sourceLocation: sourceLocation)
        }
    }

    @Test func testNumericMinMaxValidation() {
        struct A: AWSEncodableShape {
            let size: Int?

            public func validate(name: String) throws {
                try self.validate(self.size, name: "size", parent: name, max: 100)
                try self.validate(self.size, name: "size", parent: name, min: 1)
            }
        }
        let a1 = A(size: 23)
        self.testValidationSuccess(a1)
        let a2 = A(size: 0)
        self.testValidationFail(a2)
        let a3 = A(size: 1000)
        self.testValidationFail(a3)
    }

    @Test func testFloatingPointMinMaxValidation() {
        struct A: AWSEncodableShape {
            let size: Float?

            public func validate(name: String) throws {
                try self.validate(self.size, name: "size", parent: name, max: 50.0)
                try self.validate(self.size, name: "size", parent: name, min: 1.0)
            }
        }
        let a1 = A(size: 23)
        self.testValidationSuccess(a1)
        let a2 = A(size: 0)
        self.testValidationFail(a2)
        let a3 = A(size: 1000)
        self.testValidationFail(a3)
    }

    @Test func testStringLengthMinMaxValidation() {
        struct A: AWSEncodableShape {
            let string: String?

            public func validate(name: String) throws {
                try self.validate(self.string, name: "string", parent: name, max: 24)
                try self.validate(self.string, name: "string", parent: name, min: 2)
            }
        }
        let a1 = A(string: "hello")
        self.testValidationSuccess(a1)
        let a2 = A(string: "This string is so long it will fail")
        self.testValidationFail(a2)
        let a3 = A(string: "a")
        self.testValidationFail(a3)
    }

    @Test func testArrayLengthMinMaxValidation() {
        struct A: AWSEncodableShape {
            let numbers: [Int]?

            public func validate(name: String) throws {
                try self.validate(self.numbers, name: "numbers", parent: name, max: 4)
                try self.validate(self.numbers, name: "numbers", parent: name, min: 2)
            }
        }
        let a1 = A(numbers: [1, 2])
        self.testValidationSuccess(a1)
        let a2 = A(numbers: [1, 2, 3, 4, 5])
        self.testValidationFail(a2)
        let a3 = A(numbers: [1])
        self.testValidationFail(a3)
    }

    @Test func testStringPatternValidation() {
        struct A: AWSEncodableShape {
            let string: String?

            public func validate(name: String) throws {
                try self.validate(self.string, name: "string", parent: name, pattern: "^[A-Za-z]{3}$")
            }
        }
        let a1 = A(string: "abc")
        self.testValidationSuccess(a1)
        let a2 = A(string: "abcd")
        self.testValidationFail(a2)
        let a3 = A(string: "a-c")
        self.testValidationFail(a3)
    }

    @Test func testStringPattern2Validation() {
        struct A: AWSEncodableShape {
            let path: String

            public func validate(name: String) throws {
                try self.validate(self.path, name: "path", parent: name, pattern: "((/[A-Za-z0-9\\.,\\+@=_-]+)+)/")
            }
        }
        let a1 = A(path: "/hello/test/")
        self.testValidationSuccess(a1)
        let a2 = A(path: "hello/test")
        self.testValidationFail(a2)
        let a3 = A(path: "hello\\test")
        self.testValidationFail(a3)
        // this shouldn't really work but I had to limit it to finding a match, not the whole string matching. MediaConvert seems to assume that is it finding a match
        let a4 = A(path: "/%hello/test/")
        self.testValidationSuccess(a4)
    }

    @Test func testUnsupportedPatternIsSkipped() {
        // Lambda's S3Bucket pattern. Swift Regex does not support lookbehind.
        struct A: AWSEncodableShape {
            let bucket: String?

            public func validate(name: String) throws {
                try self.validate(self.bucket, name: "bucket", parent: name, pattern: "^[0-9A-Za-z\\.\\-_]*(?<!\\.)$")
            }
        }
        let a1 = A(bucket: "my-bucket")
        self.testValidationSuccess(a1)
    }

    @Test func testRegexValidation() {
        struct A: AWSEncodableShape {
            let string: String?

            public func validate(name: String) throws {
                try self.validate(self.string, name: "string", parent: name, regex: /^[A-Za-z]{3}$/)
            }
        }
        let a1 = A(string: "abc")
        self.testValidationSuccess(a1)
        let a2 = A(string: "abcd")
        self.testValidationFail(a2)
        let a3 = A(string: "a-c")
        self.testValidationFail(a3)
    }

    @Test func testRegex2Validation() {
        struct A: AWSEncodableShape {
            let path: String

            public func validate(name: String) throws {
                try self.validate(self.path, name: "path", parent: name, regex: /((\/[A-Za-z0-9\\.,\\+@=_-]+)+)\//)
            }
        }
        let a1 = A(path: "/hello/test/")
        self.testValidationSuccess(a1)
        let a2 = A(path: "hello/test")
        self.testValidationFail(a2)
        let a3 = A(path: "hello\\test")
        self.testValidationFail(a3)
        // this shouldn't really work but I had to limit it to finding a match, not the whole string matching. MediaConvert seems to assume that is it finding a match
        let a4 = A(path: "/%hello/test/")
        self.testValidationSuccess(a4)
    }
}
