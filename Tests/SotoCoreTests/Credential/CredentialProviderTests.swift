//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2017-2023 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import AsyncHTTPClient
import Atomics
import Foundation
import Logging
import NIOCore
import NIOPosix
import SotoTestUtils
import Testing

@testable import SotoCore

struct CredentialProviderTests {
    @available(SotoCore 8.0, *)
    @Test func testCredentialProvider() async throws {
        let provider = StaticCredentialProvider(accessKeyId: "abc", secretAccessKey: "123", sessionToken: "xyz")

        let credential = try await provider.getCredential(logger: TestEnvironment.logger)
        #expect(credential.accessKeyId == "abc")
        #expect(credential.secretAccessKey == "123")
        #expect(credential.sessionToken == "xyz")
    }

    // make sure getCredential in client CredentialProvider doesnt get called more than once
    @available(SotoCore 8.0, *)
    @Test func testDeferredCredentialProvider() async throws {
        final class MyCredentialProvider: CredentialProvider {
            let credentialProviderCalled = ManagedAtomic(0)

            init() {}

            func getCredential(logger: Logger) async throws -> Credential {
                self.credentialProviderCalled.wrappingIncrement(ordering: .sequentiallyConsistent)
                return Credential(accessKeyId: "ACCESSKEYID", secretAccessKey: "SECRETACCESSKET")
            }
        }
        let httpClient = HTTPClient.shared
        let context = CredentialProviderFactory.Context(httpClient: httpClient, logger: TestEnvironment.logger, options: .init())
        let myCredentialProvider = MyCredentialProvider()
        let deferredProvider = DeferredCredentialProvider(context: context, provider: myCredentialProvider)
        _ = try await deferredProvider.getCredential(logger: TestEnvironment.logger)
        _ = try await deferredProvider.getCredential(logger: TestEnvironment.logger)
        #expect(myCredentialProvider.credentialProviderCalled.load(ordering: .sequentiallyConsistent) == 1)
    }

    // Verify DeferredCredential provider handlers setup and immediate shutdown
    @available(SotoCore 8.0, *)
    @Test func testDeferredCredentialProviderSetupShutdown() async throws {
        final class MyCredentialProvider: CredentialProvider {
            init() {}
            func getCredential(logger: Logger) async throws -> Credential {
                try await Task.sleep(nanoseconds: 5_000_000_000)
                Issue.record("Should not get here")
                return Credential(accessKeyId: "ACCESSKEYID", secretAccessKey: "SECRETACCESSKET")
            }
        }
        let httpClient = HTTPClient.shared
        let context = CredentialProviderFactory.Context(httpClient: httpClient, logger: TestEnvironment.logger, options: .init())
        let myCredentialProvider = MyCredentialProvider()
        let deferredProvider = DeferredCredentialProvider(context: context, provider: myCredentialProvider)
        try await deferredProvider.shutdown()
    }

    @available(SotoCore 8.0, *)
    @Test func testConfigFileSuccess() async throws {
        let credentials = """
            [default]
            aws_access_key_id = AWSACCESSKEYID
            aws_secret_access_key = AWSSECRETACCESSKEY
            """
        let filename = "testConfigFileSuccess-credentials"
        let filenameURL = URL(fileURLWithPath: filename)
        #expect(throws: Never.self) { try Data(credentials.utf8).write(to: filenameURL) }
        defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: filenameURL) } }

        let httpClient = HTTPClient.shared
        let factory = CredentialProviderFactory.configFile(credentialsFilePath: filenameURL.path)

        let provider = factory.createProvider(context: .init(httpClient: httpClient, logger: TestEnvironment.logger, options: .init()))

        let credential = try await provider.getCredential(logger: TestEnvironment.logger)
        #expect(credential.accessKeyId == "AWSACCESSKEYID")
        #expect(credential.secretAccessKey == "AWSSECRETACCESSKEY")
    }

    @available(SotoCore 8.0, *)
    @Test func testConfigFileNotAvailable() async throws {
        let credentialsFilename = "credentials_not_existing"
        let credentialsFilenameURL = URL(fileURLWithPath: credentialsFilename)

        let configFilename = "config_not_existing"
        let configFilenameURL = URL(fileURLWithPath: configFilename)

        let httpClient = HTTPClient.shared
        let factory = CredentialProviderFactory.configFile(
            credentialsFilePath: credentialsFilenameURL.path,
            configFilePath: configFilenameURL.path,
        )

        let provider = factory.createProvider(context: .init(httpClient: httpClient, logger: TestEnvironment.logger, options: .init()))

        do {
            _ = try await provider.getCredential(logger: TestEnvironment.logger)
            Issue.record("Should provide credential")
        } catch {
            #expect(error as? CredentialProviderError == .noProvider)
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testCredentialSelectorShutdown() async throws {
        final class TestCredentialProvider: CredentialProvider {
            let hasShutdown = ManagedAtomic(false)
            init() {}

            func getCredential(logger: Logger) async throws -> Credential {
                Credential(accessKeyId: "", secretAccessKey: "")
            }

            func shutdown() async throws {
                self.hasShutdown.store(true, ordering: .sequentiallyConsistent)
            }
        }
        let httpClient = HTTPClient.shared
        let context = CredentialProviderFactory.Context(httpClient: httpClient, logger: TestEnvironment.logger, options: .init())
        let testCredentialProvider = TestCredentialProvider()

        let deferredProvider = DeferredCredentialProvider(context: context, provider: testCredentialProvider)
        try await deferredProvider.shutdown()
        #expect(testCredentialProvider.hasShutdown.load(ordering: .sequentiallyConsistent) == true)
    }
}
