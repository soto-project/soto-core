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
import Logging
import SotoTestUtils
import Testing

@testable import SotoCore

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin.C
#elseif canImport(Android)
import Android
#else
#error("Unsupported platform")
#endif

@available(SotoCore 8.0, *)
extension Environment {
    static func set(_ value: String, for name: String) {
        guard setenv(name, value, 1) == 0 else {
            Issue.record("Failed to set environment")
            return
        }
    }

    static func unset(name: String) {
        #expect(unsetenv(name) == 0)
    }
}

/// Move all credential provider tests that change the credential environment variables into
/// one test suite that can be executed serially to avoid the tests conflicting with each other
@Suite(.serialized)
struct EnvironmentCredentialProviderTests {
    @available(SotoCore 8.0, *)
    @Test func testSuccess() async throws {
        let accessKeyId = "AWSACCESSKEYID"
        let secretAccessKet = "AWSSECRETACCESSKEY"
        let sessionToken = "AWSSESSIONTOKEN"

        Environment.set(accessKeyId, for: "AWS_ACCESS_KEY_ID")
        Environment.set(secretAccessKet, for: "AWS_SECRET_ACCESS_KEY")
        Environment.set(sessionToken, for: "AWS_SESSION_TOKEN")
        defer {
            Environment.unset(name: "AWS_ACCESS_KEY_ID")
            Environment.unset(name: "AWS_SECRET_ACCESS_KEY")
            Environment.unset(name: "AWS_SESSION_TOKEN")
        }

        let staticCredentials = StaticCredentialProvider.fromEnvironment()
        let cred = try await staticCredentials?.getCredential(logger: .init(label: #function))

        #expect(cred?.accessKeyId == accessKeyId)
        #expect(cred?.secretAccessKey == secretAccessKet)
        #expect(cred?.sessionToken == sessionToken)
    }

    @available(SotoCore 8.0, *)
    @Test func testFailWithoutAccessKeyId() {
        let secretAccessKet = "AWSSECRETACCESSKEY"
        let sessionToken = "AWSSESSIONTOKEN"

        Environment.set(secretAccessKet, for: "AWS_SECRET_ACCESS_KEY")
        Environment.set(sessionToken, for: "AWS_SESSION_TOKEN")
        defer {
            Environment.unset(name: "AWS_SECRET_ACCESS_KEY")
            Environment.unset(name: "AWS_SESSION_TOKEN")
        }

        let cred = StaticCredentialProvider.fromEnvironment()

        #expect(cred == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testFailWithoutSecretAccessKey() {
        let accessKeyId = "AWSACCESSKEYID"
        let sessionToken = "AWSSESSIONTOKEN"

        Environment.set(accessKeyId, for: "AWS_ACCESS_KEY_ID")
        Environment.set(sessionToken, for: "AWS_SESSION_TOKEN")
        defer {
            Environment.unset(name: "AWS_ACCESS_KEY_ID")
            Environment.unset(name: "AWS_SESSION_TOKEN")
        }

        let cred = StaticCredentialProvider.fromEnvironment()

        #expect(cred == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testSuccessWithoutSessionToken() async throws {
        let accessKeyId = "AWSACCESSKEYID"
        let secretAccessKet = "AWSSECRETACCESSKEY"

        Environment.set(accessKeyId, for: "AWS_ACCESS_KEY_ID")
        Environment.set(secretAccessKet, for: "AWS_SECRET_ACCESS_KEY")
        defer {
            Environment.unset(name: "AWS_ACCESS_KEY_ID")
            Environment.unset(name: "AWS_SECRET_ACCESS_KEY")
        }

        let staticCredentials = StaticCredentialProvider.fromEnvironment()
        let cred = try await staticCredentials?.getCredential(logger: .init(label: #function))

        #expect(cred?.accessKeyId == accessKeyId)
        #expect(cred?.secretAccessKey == secretAccessKet)
        #expect(cred?.sessionToken == nil)
    }

    @available(SotoCore 8.0, *)
    @Test func testCredentialProviderSourceEnvironment() async throws {
        let accessKey = "AKIAIOSFODNN7EXAMPLE"
        let secretKey = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
        let profile = "marketingadmin"
        let roleArn = "arn:aws:iam::123456789012:role/marketingadminrole"
        let credentialsFile = """
            [\(profile)]
            role_arn = \(roleArn)
            credential_source = Environment
            """

        Environment.set(accessKey, for: "AWS_ACCESS_KEY_ID")
        Environment.set(secretKey, for: "AWS_SECRET_ACCESS_KEY")
        defer {
            Environment.unset(name: "AWS_ACCESS_KEY_ID")
            Environment.unset(name: "AWS_SECRET_ACCESS_KEY")
        }
        let filename = #function
        let filenameURL = URL(fileURLWithPath: filename)
        #expect(throws: Never.self) { try Data(credentialsFile.utf8).write(to: filenameURL) }

        let httpClient = MockHTTPClient { _ in fatalError() }
        let context = CredentialProviderFactory.Context(httpClient: httpClient, logger: TestEnvironment.logger, options: .init())

        defer {
            #expect(throws: Never.self) { try FileManager.default.removeItem(at: filenameURL) }
        }

        let sharedCredentials = try await ConfigFileLoader.loadSharedCredentials(
            credentialsFilePath: filename,
            configFilePath: "/dev/null",
            profile: profile
        )

        switch sharedCredentials {
        case .assumeRole(let aRoleArn, _, _, let sourceCredentialProvider):
            let credentials = try await sourceCredentialProvider.createProvider(context: context).getCredential(logger: context.logger)
            #expect(credentials.accessKeyId == accessKey)
            #expect(credentials.secretAccessKey == secretKey)
            #expect(aRoleArn == roleArn)
        default:
            Issue.record("Expected STS Assume Role")
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testAWSProfileConfigFile() async throws {
        let credentials = """
            [test-profile]
            aws_access_key_id = TESTPROFILE-AWSACCESSKEYID
            aws_secret_access_key = TESTPROFILE-AWSSECRETACCESSKEY
            """
        Environment.set("test-profile", for: "AWS_PROFILE")
        defer { Environment.unset(name: "AWS_PROFILE") }

        let filename = #function
        let filenameURL = URL(fileURLWithPath: filename)
        #expect(throws: Never.self) { try Data(credentials.utf8).write(to: filenameURL) }
        defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: filenameURL) } }

        let httpClient = MockHTTPClient { _ in fatalError() }
        let factory = CredentialProviderFactory.configFile(credentialsFilePath: filenameURL.path)

        let provider = factory.createProvider(context: .init(httpClient: httpClient, logger: TestEnvironment.logger, options: .init()))

        let credential = try await provider.getCredential(logger: TestEnvironment.logger)
        #expect(credential.accessKeyId == "TESTPROFILE-AWSACCESSKEYID")
        #expect(credential.secretAccessKey == "TESTPROFILE-AWSSECRETACCESSKEY")
    }

    @available(SotoCore 8.0, *)
    @Test func testFoundEnvironmentProvider() async throws {
        let accessKeyId = "AWSACCESSKEYID"
        let secretAccessKey = "AWSSECRETACCESSKEY"
        let sessionToken = "AWSSESSIONTOKEN"

        Environment.set(accessKeyId, for: "AWS_ACCESS_KEY_ID")
        Environment.set(secretAccessKey, for: "AWS_SECRET_ACCESS_KEY")
        Environment.set(sessionToken, for: "AWS_SESSION_TOKEN")
        defer {
            Environment.unset(name: "AWS_ACCESS_KEY_ID")
            Environment.unset(name: "AWS_SECRET_ACCESS_KEY")
            Environment.unset(name: "AWS_SESSION_TOKEN")
        }
        let client = createAWSClient(credentialProvider: .selector(.environment, .empty))
        try await withClient(client) {
            let credential = try await client.credentialProvider.getCredential(logger: TestEnvironment.logger)
            #expect(credential.accessKeyId == accessKeyId)
            #expect(credential.secretAccessKey == secretAccessKey)
            #expect(credential.sessionToken == sessionToken)
            let internalProvider = try await (client.credentialProvider as? RuntimeSelectorCredentialProvider)?.getCredentialProviderTask()
            #expect(internalProvider is StaticCredentialProvider)
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testEnvironmentProviderFail() async throws {
        Environment.unset(name: "AWS_ACCESS_KEY_ID")

        let provider: CredentialProviderFactory = .selector(.environment)
        let client = createAWSClient(credentialProvider: provider)
        try await withClient(client) {
            do {
                _ = try await client.credentialProvider.getCredential(logger: TestEnvironment.logger)
                Issue.record("Should not get here")
            } catch {
                #expect(error as? CredentialProviderError == CredentialProviderError.noProvider)
            }
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testWebIdentityProviderIsRotating() async throws {
        Environment.unset(name: "AWS_ACCESS_KEY_ID")
        Environment.unset(name: "AWS_SECRET_ACCESS_KEY")
        Environment.set("arn:aws:iam::000000000000:role/test", for: "AWS_ROLE_ARN")
        Environment.set("session", for: "AWS_ROLE_SESSION_NAME")
        Environment.set("/dev/null", for: "AWS_WEB_IDENTITY_TOKEN_FILE")
        defer {
            Environment.unset(name: "AWS_ROLE_ARN")
            Environment.unset(name: "AWS_ROLE_SESSION_NAME")
            Environment.unset(name: "AWS_WEB_IDENTITY_TOKEN_FILE")
        }

        let httpClient = MockHTTPClient { _ in fatalError() }
        let factory: CredentialProviderFactory = .environment
        let provider = factory.createProvider(
            context: .init(httpClient: httpClient, logger: TestEnvironment.logger, options: .init())
        )
        try await provider.shutdown()

        #expect(provider is RotatingCredentialProvider)
    }

    @available(SotoCore 8.0, *)
    @Test func testECSProvider() async throws {
        let path = "/" + UUID().uuidString
        Environment.set(path, for: ECSMetaDataClient.RelativeURIEnvironmentName)
        defer { Environment.unset(name: ECSMetaDataClient.RelativeURIEnvironmentName) }

        let customECS: CredentialProviderFactory = .custom { context in
            if let client = ECSMetaDataClient(httpClient: context.httpClient) {
                return RotatingCredentialProvider(context: context, provider: client)
            }
            // fallback
            return NullCredentialProvider()
        }
        let provider: CredentialProviderFactory = .selector(customECS, .empty)
        let client = AWSClient(credentialProvider: provider, httpClient: MockHTTPClient.ecsMetadataServer(path: path))
        try await withClient(client) {
            let credential = try await client.credentialProvider.getCredential(logger: TestEnvironment.logger)

            #expect(credential.accessKeyId == MockHTTPClient.ECSMetaData.default.accessKeyId)
            #expect(credential.secretAccessKey == MockHTTPClient.ECSMetaData.default.secretAccessKey)
            #expect(credential.sessionToken == MockHTTPClient.ECSMetaData.default.token)
            let internalProvider = try await (client.credentialProvider as? RuntimeSelectorCredentialProvider)?.getCredentialProviderTask()
            #expect(internalProvider is RotatingCredentialProvider)
        }
    }

    @available(SotoCore 8.0, *)
    @Test func testECSProviderFail() async throws {
        Environment.unset(name: ECSMetaDataClient.RelativeURIEnvironmentName)

        let provider: CredentialProviderFactory = .selector(.ecs)
        let client = AWSClient(credentialProvider: provider, httpClient: MockHTTPClient())
        try await withClient(client) {
            let error = await #expect(throws: CredentialProviderError.self) {
                _ = try await client.credentialProvider.getCredential(logger: TestEnvironment.logger)
            }
            #expect(error == .noProvider)

        }
    }
}
