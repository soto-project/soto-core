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

// Login Credential Provider Tests

import Crypto
import HTTPTypes
import Logging
import NIOCore
import NIOFoundationEssentialsCompat
@_spi(SotoInternal) import SotoSignerV4
import SotoTestUtils
import Testing

@testable import SotoCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

@Suite("Login Credential Provider", .serialized)
final class LoginCredentialProviderTests {

    // Helper to create a unique temp directory for each test
    @available(SotoCore 8.0, *)
    func createTempDirectory() throws -> URL {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        return tempDir
    }

    // Helper to clean up temp directory
    @available(SotoCore 8.0, *)
    func removeTempDirectory(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    @available(SotoCore 8.0, *)
    @Test("Get credentials successfully with full flow")
    func getCredentialsSuccess() async throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        // Setup token file
        let privateKey = P256.Signing.PrivateKey()
        let pemKey = privateKey.pemRepresentation

        // Properly escape the PEM key for JSON
        let escapedPemKey = pemKey.replacing("\n", with: "\\n")

        let tokenData = """
            {
                "accessToken": {
                    "accessKeyId": "AKIAOLD123",
                    "secretAccessKey": "oldsecret",
                    "sessionToken": "oldsession",
                    "accountId": "123456789012",
                    "expiresAt": "2025-12-31T23:59:59Z"
                },
                "refreshToken": "refresh-token-123",
                "dpopKey": "\(escapedPemKey)",
                "clientId": "client-id-123",
                "idToken": "id-token-123",
                "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4"
            }
            """

        // Calculate SHA256 hash of login session
        let sessionData = Data("test-session".utf8)
        let hash = SHA256.hash(data: sessionData)
        let hashString = hash.hexDigest()

        let tokenPath = tempDirectory.appendingPathComponent("\(hashString).json")
        try tokenData.write(to: tokenPath, atomically: true, encoding: .utf8)

        // Setup mock HTTP client and response
        let mockHTTPClient = MockHTTPClient { request in
            // Verify request
            #expect(request.method == .post)
            #expect(request.headers[.contentType] == "application/json")
            #expect(request.headers[.dPoP] != nil)
            #expect(request.request.authority == "us-east-1.signin.aws.amazon.com")

            // Verify request body
            let bodyBuffer = try await request.body.collect(upTo: 1024 * 1024)
            let bodyData = Data(buffer: bodyBuffer)
            struct RequestValues: Decodable {
                let clientId: String
                let refreshToken: String
                let grantType: String
            }
            let request = try JSONDecoder().decode(RequestValues.self, from: bodyData)
            #expect(request.clientId == "client-id-123")
            #expect(request.refreshToken == "refresh-token-123")
            #expect(request.grantType == "refresh_token")

            // Return mock response
            let responseJSON = """
                {
                    "accessToken": {
                        "accessKeyId": "AKIANEW456",
                        "secretAccessKey": "newsecret456",
                        "sessionToken": "newsession456"
                    },
                    "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4",
                    "expiresIn": 3600,
                    "refreshToken": "new-refresh-token-456"
                }
                """

            return .init(response: .init(status: .ok), body: .init(string: responseJSON))
        }

        // Create provider
        let provider = try LoginCredentialProvider.create(
            loginSession: "test-session",
            loginRegion: .useast1,
            cacheDirectoryOverride: tempDirectory.path,
            httpClient: mockHTTPClient
        )

        // Get credentials
        let logger = Logger(label: "test")
        let credential = try await provider.getCredential(logger: logger)

        // Verify credentials
        #expect(credential.accessKeyId == "AKIANEW456")
        #expect(credential.secretAccessKey == "newsecret456")
        #expect(credential.sessionToken == "newsession456")

        // Verify it's an expiring credential
        #expect(credential.expiration < Date.distantFuture)

        // Verify token file was updated
        let updatedTokenData = try Data(contentsOf: tokenPath)
        struct RequestValues: Decodable {
            let accessToken: [String: String]
            let idToken: String
            let refreshToken: String
        }
        let request = try JSONDecoder().decode(RequestValues.self, from: updatedTokenData)
        #expect(request.accessToken["accessKeyId"] == "AKIANEW456")
        #expect(request.idToken == "id-token-123")  // Preserved
        #expect(request.refreshToken == "new-refresh-token-456")
    }

    @available(SotoCore 8.0, *)
    @Test("Get credentials with HTTP error returns proper error")
    func getCredentialsHTTPError() async throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        // Setup token file
        let privateKey = P256.Signing.PrivateKey()
        let pemKey = privateKey.pemRepresentation

        // Properly escape the PEM key for JSON
        let escapedPemKey = pemKey.replacing("\n", with: "\\n")

        let tokenData = """
            {
                "accessToken": {
                    "accessKeyId": "AKIAOLD123",
                    "secretAccessKey": "oldsecret",
                    "sessionToken": "oldsession",
                    "accountId": "123456789012",
                    "expiresAt": "2020-01-01T00:00:00Z"
                },
                "refreshToken": "refresh-token",
                "dpopKey": "\(escapedPemKey)",
                "clientId": "client-id",
                "idToken": "id-token",
                "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4"
            }
            """

        // Calculate SHA256 hash of login session
        let sessionData = Data("test-session".utf8)
        let hash = SHA256.hash(data: sessionData)
        let hashString = hash.hexDigest()

        let tokenPath = tempDirectory.appendingPathComponent("\(hashString).json")
        try tokenData.write(to: tokenPath, atomically: true, encoding: .utf8)

        // Setup mock HTTP client and response
        let mockHTTPClient = MockHTTPClient { request in
            .init(response: .init(status: .badRequest))
        }

        // Create provider
        let provider = try LoginCredentialProvider.create(
            loginSession: "test-session",
            loginRegion: .useast1,
            cacheDirectoryOverride: tempDirectory.path,
            httpClient: mockHTTPClient
        )

        // Expect error - use await with throws expectation
        let logger = Logger(label: "test")
        await #expect(throws: AWSLoginCredentialError.self) {
            try await provider.getCredential(logger: logger)
        }
    }

    @available(SotoCore 8.0, *)
    @Test("Get credentials with invalid response throws decoding error")
    func getCredentialsInvalidResponse() async throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        // Setup token file
        let privateKey = P256.Signing.PrivateKey()
        let pemKey = privateKey.pemRepresentation

        // Properly escape the PEM key for JSON
        let escapedPemKey = pemKey.replacing("\n", with: "\\n")

        let tokenData = """
            {
                "accessToken": {
                    "accessKeyId": "AKIAOLD123",
                    "secretAccessKey": "oldsecret",
                    "sessionToken": "oldsession",
                    "accountId": "123456789012",
                    "expiresAt": "2020-01-01T00:00:00Z"
                },
                "refreshToken": "refresh-token",
                "dpopKey": "\(escapedPemKey)",
                "clientId": "client-id",
                "idToken": "id-token",
                "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4"
            }
            """

        // Calculate SHA256 hash of login session
        let sessionData = Data("test-session".utf8)
        let hash = SHA256.hash(data: sessionData)
        let hashString = hash.hexDigest()

        let tokenPath = tempDirectory.appendingPathComponent("\(hashString).json")
        try tokenData.write(to: tokenPath, atomically: true, encoding: .utf8)

        // Setup mock HTTP client and  mock response with invalid JSON
        let mockHTTPClient = MockHTTPClient { request in
            .init(response: .init(status: .ok), body: .init(string: "invalid json"))
        }

        // Create provider
        let provider = try LoginCredentialProvider.create(
            loginSession: "test-session",
            loginRegion: .useast1,
            cacheDirectoryOverride: tempDirectory.path,
            httpClient: mockHTTPClient
        )

        // Expect decoding error - use await with throws expectation
        let logger = Logger(label: "test")
        await #expect(throws: DecodingError.self) {
            try await provider.getCredential(logger: logger)
        }
    }

    @available(SotoCore 8.0, *)
    @Test("Get credentials with missing token file throws error")
    func getCredentialsTokenFileNotFound() async throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        // Create provider without token file
        let provider = try LoginCredentialProvider.create(
            loginSession: "nonexistent-session",
            loginRegion: .useast1,
            cacheDirectoryOverride: tempDirectory.path,
            httpClient: MockHTTPClient()
        )

        // Should throw tokenLoadFailed error
        let logger = Logger(label: "test")
        do {
            _ = try await provider.getCredential(logger: logger)
            Issue.record("Expected tokenLoadFailed error")
        } catch let error as AWSLoginCredentialError {
            #expect(error.code == "tokenLoadFailed")
            #expect(error.message.contains("Cannot read token file"))
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test("Get credentials returns cached token when not expired")
    func getCredentialsCachedToken() async throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        // Setup token file with future expiration
        let privateKey = P256.Signing.PrivateKey()
        let pemKey = privateKey.pemRepresentation
        let escapedPemKey = pemKey.replacing("\n", with: "\\n")

        // Set expiration to 1 hour in the future
        let futureDate = Date(timeIntervalSinceNow: 3600)
        let expiresAtString = futureDate.formatted(.iso8601)

        let tokenData = """
            {
                "accessToken": {
                    "accessKeyId": "AKIACACHED123",
                    "secretAccessKey": "cachedsecret",
                    "sessionToken": "cachedsession",
                    "accountId": "123456789012",
                    "expiresAt": "\(expiresAtString)"
                },
                "refreshToken": "refresh-token-123",
                "dpopKey": "\(escapedPemKey)",
                "clientId": "client-id-123",
                "idToken": "id-token-123",
                "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4"
            }
            """

        // Calculate SHA256 hash of login session
        let sessionData = Data("test-session".utf8)
        let hash = SHA256.hash(data: sessionData)
        let hashString = hash.hexDigest()

        let tokenPath = tempDirectory.appendingPathComponent("\(hashString).json")
        try tokenData.write(to: tokenPath, atomically: true, encoding: .utf8)

        // Setup mock HTTP client - - should not make any requests
        let mockHTTPClient = MockHTTPClient { _ in
            Issue.record("Should not make HTTP request for valid cached token")
            return .init(response: .init(status: .ok))
        }

        // Create provider
        let provider = try LoginCredentialProvider.create(
            loginSession: "test-session",
            loginRegion: .useast1,
            cacheDirectoryOverride: tempDirectory.path,
            httpClient: mockHTTPClient
        )

        // Get credentials - should return cached without refresh
        let logger = Logger(label: "test")
        let credential = try await provider.getCredential(logger: logger)

        // Verify cached credentials were returned
        #expect(credential.accessKeyId == "AKIACACHED123")
        #expect(credential.secretAccessKey == "cachedsecret")
        #expect(credential.sessionToken == "cachedsession")
    }

    @available(SotoCore 8.0, *)
    @Test("Token validation fails when clientId is missing")
    func tokenValidationMissingClientId() async throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        let privateKey = P256.Signing.PrivateKey()
        let pemKey = privateKey.pemRepresentation
        let escapedPemKey = pemKey.replacing("\n", with: "\\n")

        let tokenData = """
            {
                "accessToken": {
                    "accessKeyId": "AKIATEST123",
                    "secretAccessKey": "secret",
                    "sessionToken": "session",
                    "accountId": "123456789012",
                    "expiresAt": "2020-01-01T00:00:00Z"
                },
                "refreshToken": "refresh-token",
                "dpopKey": "\(escapedPemKey)",
                "clientId": "",
                "idToken": "id-token",
                "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4"
            }
            """

        let sessionData = Data("test-session".utf8)
        let hash = SHA256.hash(data: sessionData)
        let hashString = hash.hexDigest()

        let tokenPath = tempDirectory.appendingPathComponent("\(hashString).json")
        try tokenData.write(to: tokenPath, atomically: true, encoding: .utf8)

        // Setup mock HTTP client
        let provider = try LoginCredentialProvider.create(
            loginSession: "test-session",
            loginRegion: .useast1,
            cacheDirectoryOverride: tempDirectory.path,
            httpClient: MockHTTPClient()
        )

        let logger = Logger(label: "test")
        do {
            _ = try await provider.getCredential(logger: logger)
            Issue.record("Expected tokenLoadFailed error")
        } catch let error as AWSLoginCredentialError {
            #expect(error.code == "tokenLoadFailed")
            #expect(error.message.contains("clientId"))
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test("Token validation fails when refreshToken is missing")
    func tokenValidationMissingRefreshToken() async throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        let privateKey = P256.Signing.PrivateKey()
        let pemKey = privateKey.pemRepresentation
        let escapedPemKey = pemKey.replacing("\n", with: "\\n")

        let tokenData = """
            {
                "accessToken": {
                    "accessKeyId": "AKIATEST123",
                    "secretAccessKey": "secret",
                    "sessionToken": "session",
                    "accountId": "123456789012",
                    "expiresAt": "2020-01-01T00:00:00Z"
                },
                "refreshToken": "",
                "dpopKey": "\(escapedPemKey)",
                "clientId": "client-id",
                "idToken": "id-token",
                "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4"
            }
            """

        let sessionData = Data("test-session".utf8)
        let hash = SHA256.hash(data: sessionData)
        let hashString = hash.hexDigest()

        let tokenPath = tempDirectory.appendingPathComponent("\(hashString).json")
        try tokenData.write(to: tokenPath, atomically: true, encoding: .utf8)

        let provider = try LoginCredentialProvider.create(
            loginSession: "test-session",
            loginRegion: .useast1,
            cacheDirectoryOverride: tempDirectory.path,
            httpClient: MockHTTPClient()
        )

        let logger = Logger(label: "test")
        do {
            _ = try await provider.getCredential(logger: logger)
            Issue.record("Expected tokenLoadFailed error")
        } catch let error as AWSLoginCredentialError {
            #expect(error.code == "tokenLoadFailed")
            #expect(error.message.contains("refreshToken"))
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test("Token validation fails when dpopKey is missing")
    func tokenValidationMissingDpopKey() async throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        let tokenData = """
            {
                "accessToken": {
                    "accessKeyId": "AKIATEST123",
                    "secretAccessKey": "secret",
                    "sessionToken": "session",
                    "accountId": "123456789012",
                    "expiresAt": "2020-01-01T00:00:00Z"
                },
                "refreshToken": "refresh-token",
                "dpopKey": "",
                "clientId": "client-id",
                "idToken": "id-token",
                "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4"
            }
            """

        let sessionData = Data("test-session".utf8)
        let hash = SHA256.hash(data: sessionData)
        let hashString = hash.hexDigest()

        let tokenPath = tempDirectory.appendingPathComponent("\(hashString).json")
        try tokenData.write(to: tokenPath, atomically: true, encoding: .utf8)

        let provider = try LoginCredentialProvider.create(
            loginSession: "test-session",
            loginRegion: .useast1,
            cacheDirectoryOverride: tempDirectory.path,
            httpClient: MockHTTPClient()
        )

        let logger = Logger(label: "test")
        do {
            _ = try await provider.getCredential(logger: logger)
            Issue.record("Expected tokenLoadFailed error")
        } catch let error as AWSLoginCredentialError {
            #expect(error.code == "tokenLoadFailed")
            #expect(error.message.contains("dpopKey"))
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test("Get credentials succeeds when token file write fails (sandbox)")
    func getCredentialsDespiteWriteFailure() async throws {
        let tempDirectory = try createTempDirectory()
        defer {
            // Restore permissions so cleanup can succeed
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempDirectory.path)
            removeTempDirectory(tempDirectory)
        }

        // Setup expired token file
        let privateKey = P256.Signing.PrivateKey()
        let pemKey = privateKey.pemRepresentation
        let escapedPemKey = pemKey.replacing("\n", with: "\\n")

        let tokenData = """
            {
                "accessToken": {
                    "accessKeyId": "AKIAOLD123",
                    "secretAccessKey": "oldsecret",
                    "sessionToken": "oldsession",
                    "accountId": "123456789012",
                    "expiresAt": "2020-01-01T00:00:00Z"
                },
                "refreshToken": "refresh-token-123",
                "dpopKey": "\(escapedPemKey)",
                "clientId": "client-id-123",
                "idToken": "id-token-123",
                "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4"
            }
            """

        let sessionData = Data("test-session".utf8)
        let hash = SHA256.hash(data: sessionData)
        let hashString = hash.hexDigest()

        let tokenPath = tempDirectory.appendingPathComponent("\(hashString).json")
        try tokenData.write(to: tokenPath, atomically: true, encoding: .utf8)

        // Make directory read-only AFTER writing the token file (simulates SwiftPM sandbox
        // where reads are allowed but writes outside the package directory are blocked)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: tempDirectory.path)

        // Mock HTTP client returns fresh credentials
        let mockHTTPClient = MockHTTPClient { _ in
            let responseJSON = """
                {
                    "accessToken": {
                        "accessKeyId": "AKIANEW456",
                        "secretAccessKey": "newsecret456",
                        "sessionToken": "newsession456"
                    },
                    "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4",
                    "expiresIn": 3600,
                    "refreshToken": "new-refresh-token-456"
                }
                """
            return .init(response: .init(status: .ok), body: .init(string: responseJSON))
        }

        let provider = try LoginCredentialProvider.create(
            loginSession: "test-session",
            loginRegion: .useast1,
            cacheDirectoryOverride: tempDirectory.path,
            httpClient: mockHTTPClient
        )

        // Even though saveToken will fail (read-only directory), the refresh succeeded
        // and we should still get the fresh credentials back from the server.
        let logger = Logger(label: "test")
        let credential = try await provider.getCredential(logger: logger)

        #expect(credential.accessKeyId == "AKIANEW456")
        #expect(credential.secretAccessKey == "newsecret456")
        #expect(credential.sessionToken == "newsession456")
    }

    @available(SotoCore 8.0, *)
    @Test("Provider is immutable")
    func providerIsImmutable() throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        let provider = try LoginCredentialProvider.create(
            loginSession: "test-session",
            loginRegion: .useast1,
            cacheDirectoryOverride: tempDirectory.path,
            httpClient: MockHTTPClient()
        )

        // Provider should be immutable - no var properties, no mutating methods
        // This test just verifies the provider can be created and used without mutation
        #expect(provider.description.contains("LoginCredentialProvider"))
    }
}

// MARK: - Test Helpers

@available(SotoCore 8.0, *)
@available(macOS 13.0, iOS 14.0, tvOS 14.0, watchOS 7.0, *)
extension LoginCredentialProvider {
    /// Create a LoginCredentialsProvider with explicit configuration (for testing)
    /// - Parameters:
    ///   - loginSession: The login session ARN
    ///   - loginRegion: The AWS region
    ///   - cacheDirectoryOverride: Optional override for token cache directory
    ///   - httpClient: HTTP client for making requests
    /// - Returns: LoginCredentialsProvider instance
    static func create(
        loginSession: String,
        loginRegion: Region,
        cacheDirectoryOverride: String? = nil,
        httpClient: any AWSHTTPClient
    ) throws -> LoginCredentialProvider {
        let endpoint = "\(loginRegion.rawValue).\(LoginConfiguration.loginServiceHostPrefix).aws.amazon.com"
        let configuration = LoginConfiguration(
            endpoint: endpoint,
            loginSession: loginSession,
            region: loginRegion,
            cacheDirectory: cacheDirectoryOverride
        )

        return LoginCredentialProvider(
            configuration: configuration,
            httpClient: httpClient
        )
    }
}
