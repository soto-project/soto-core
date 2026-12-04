//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2023 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import Atomics
import Foundation
import Testing

@testable import SotoCore

final class ExpiringValueTests {
    /// Test value returned from closure is given back
    @available(SotoCore 8.0, *)
    @Test func testValue() async throws {
        let expiringValue = ExpiringValue<Int>()
        let value = try await expiringValue.getValue {
            try await Task.sleep(nanoseconds: 1000)
            return (1, Date())
        }
        #expect(value == 1)
    }

    /// Test an expired value is updated
    @available(SotoCore 8.0, *)
    @Test func testExpiredValue() async throws {
        let expiringValue = ExpiringValue<Int>(0, expires: Date())
        let value = try await expiringValue.getValue {
            try await Task.sleep(nanoseconds: 1000)
            return (1, Date())
        }
        #expect(value == 1)
    }

    /// Test an expiration value gets updated
    @Test func testExpirationIsUpdated() async throws {
        let expiringValue = ExpiringValue<Int>(0, expires: Date() + 0.1, threshold: 0.001)
        var value = try await expiringValue.getValue {
            (1, Date() + 0.1)
        }
        #expect(value == 0)
        // sleep for half a second so value expires
        try await Task.sleep(for: .milliseconds(500))
        let newExpiration = Date() + 0.1
        value = try await expiringValue.getValue {
            (2, newExpiration)
        }
        #expect(value == 2)
        let expiringValueState = await expiringValue.state
        guard case .withValue(let value, let expiration) = expiringValueState else {
            Issue.record()
            return
        }
        #expect(value == 2)
        #expect(expiration == newExpiration)
    }

    /// Test when a value is just about to expire it returns current value and kicks off
    /// new task to get new value
    @available(SotoCore 8.0, *)
    @Test func testJustAboutToExpireValue() async throws {
        let expiringValue = ExpiringValue<Int>(0, expires: Date() + 1, threshold: 3)
        let (stream, source) = AsyncStream<Void>.makeStream()
        let value = try await expiringValue.getValue {
            source.finish()
            try await Task.sleep(nanoseconds: 1000)
            return (1, Date())
        }
        await stream.first { _ in true }
        // test it return current value
        #expect(value == 0)
    }

    /// Test closure is not called if value has not expired
    @available(SotoCore 8.0, *)
    @Test func testClosureNotCalled() async throws {
        let called = ManagedAtomic(false)
        let expiringValue = ExpiringValue<Int>(0, expires: Date.distantFuture, threshold: 1)
        let value = try await expiringValue.getValue {
            called.store(true, ordering: .relaxed)
            try await Task.sleep(nanoseconds: 1000)
            return (1, Date())
        }
        #expect(value == 0)
        #expect(called.load(ordering: .relaxed) == false)
    }

    /// Test closure is only called once even though we asked for value 100 times
    @available(SotoCore 8.0, *)
    @Test func testClosureCalledOnce() async throws {
        let callCount = ManagedAtomic(0)
        let expiringValue = ExpiringValue<Int>()
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<100 {
                group.addTask {
                    try await expiringValue.getValue {
                        callCount.wrappingIncrement(by: 1, ordering: .relaxed)
                        try await Task.sleep(nanoseconds: 100_000)
                        return (123, Date.distantFuture)
                    }
                }
            }
            for try await result in group {
                #expect(result == 123)
            }
        }
        #expect(callCount.load(ordering: .relaxed) == 1)
    }

    /// Test value returned from closure is given back
    @available(SotoCore 8.0, *)
    @Test func testInitialClosure() async throws {
        let expiringValue = ExpiringValue<Int> {
            try await Task.sleep(nanoseconds: 1000)
            return (1, Date() + 3)
        }
        let value = try await expiringValue.getValue {
            (2, Date())
        }
        #expect(value == 1)
    }

    /// Test expiring value shutdowns correctly
    @Test func testShutdownWithoutValue() async throws {
        let stream = AsyncStream.makeStream(of: Int.self)
        let expiringValue = ExpiringValue<Int> {
            do {
                try await Task.sleep(for: .seconds(30))
                stream.continuation.yield(0)
            } catch {
                stream.continuation.yield(1)
            }
            return (1, Date() + 3)
        }
        await expiringValue.shutdown()
        stream.continuation.yield(2)

        var iterator = stream.stream.makeAsyncIterator()
        await #expect(iterator.next() == 1)
        await #expect(iterator.next() == 2)
    }

    /// Test expiring value shutdowns correctly
    @Test func testShutdownWithValue() async throws {
        // non-expiring
        let expiringValue = ExpiringValue<Int>(0, expires: Date() + 1, threshold: 3)
        await expiringValue.shutdown()
        // expiring
        let expiringValue2 = ExpiringValue<Int>(0, expires: Date() + 5, threshold: 2)
        await expiringValue2.shutdown()
    }

    /// getValue throws after shutdown, even if the outstanding closure ignores cancellation
    @Test func testGetValueAfterShutdownWithUncancellableTask() async throws {
        let started = AsyncStream.makeStream(of: Void.self)
        let expiringValue = ExpiringValue<Int>(0, expires: Date() - 1)
        let getValueTask = Task {
            try await expiringValue.getValue {
                started.continuation.yield()
                // swallow the cancellation error so the closure still returns a value
                try? await Task.sleep(for: .milliseconds(200))
                return (5, Date() + 60)
            }
        }
        var iterator = started.stream.makeAsyncIterator()
        await iterator.next()
        await expiringValue.shutdown()
        _ = try? await getValueTask.value
        await #expect(throws: ExpiringValueError.shutdown) {
            try await expiringValue.getValue { (0, Date() + 60) }
        }
    }
}
