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

// Token File Manager Tests

import Crypto
import NIOCore
import NIOPosix
@_spi(SotoInternal) import SotoSignerV4
import Testing
import _NIOFileSystem

@testable import SotoCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

@Suite("Login Token Manager")
final class LoginTokenManagerTests {
    let manager = LoginTokenManager()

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
    @Test("Construct token path with custom directory")
    func constructTokenPath() throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        let path = try manager.constructTokenPath(
            loginSession: "test-session",
            cacheDirectory: tempDirectory.path
        )

        // Should use SHA256 hash of "test-session"
        let sessionData = Data("test-session".utf8)
        let hash = SHA256.hash(data: sessionData)
        let hashString = hash.hexDigest()

        #expect(path.contains("\(hashString).json"))
        #expect(path.hasPrefix(tempDirectory.path))
    }

    @available(SotoCore 8.0, *)
    @Test("Construct token path with home directory")
    func constructTokenPathWithHomeDirectory() throws {
        let path = try manager.constructTokenPath(
            loginSession: "test-session",
            cacheDirectory: nil
        )

        // Should use SHA256 hash
        let sessionData = Data("test-session".utf8)
        let hash = SHA256.hash(data: sessionData)
        let hashString = hash.hexDigest()

        #expect(path.contains(".aws/login/cache"))
        #expect(path.contains("\(hashString).json"))
    }

    @available(SotoCore 8.0, *)
    @Test("Load and save token preserves all fields including idToken")
    func loadAndSaveToken() async throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        // Create a test token file
        let privateKey = P256.Signing.PrivateKey()
        let pemKey = privateKey.pemRepresentation

        // Properly escape the PEM key for JSON
        let escapedPemKey = pemKey.replacing("\n", with: "\\n")

        let tokenData = """
            {
                "accessToken": {
                    "accessKeyId": "AKIATEST123",
                    "secretAccessKey": "secret123",
                    "sessionToken": "session123",
                    "accountId": "123456789012",
                    "expiresAt": "2026-12-31T23:59:59Z"
                },
                "refreshToken": "refresh123",
                "dpopKey": "\(escapedPemKey)",
                "clientId": "client123",
                "idToken": "idtoken123",
                "tokenType": "urn:aws:params:oauth:token-type:access_token_sigv4"
            }
            """

        let tokenPath = tempDirectory.appendingPathComponent("test-token.json").path
        try tokenData.write(toFile: tokenPath, atomically: true, encoding: .utf8)

        // Load token
        let fileSystem = FileSystem(threadPool: .singleton)
        let token = try await manager.loadToken(from: tokenPath, fileSystem: fileSystem)

        // Verify loaded values
        #expect(token.refreshToken == "refresh123")
        #expect(token.accountId == "123456789012")
        #expect(token.clientId == "client123")
        #expect(token.idToken == "idtoken123")
        #expect(token.accessKeyId == "AKIATEST123")

        // Create updated token with new credentials
        let updatedToken = token.withUpdatedCredentials(
            accessKeyId: "AKIANEW456",
            secretAccessKey: "newsecret456",
            sessionToken: "newsession456",
            expiresAt: Date(timeIntervalSince1970: 1_735_689_599),
            refreshToken: "newrefresh456"
        )

        // Save updated token
        let newTokenPath = tempDirectory.appendingPathComponent("updated-token.json").path
        try await manager.saveToken(updatedToken, to: newTokenPath, fileSystem: fileSystem, threadPool: .singleton)

        // Verify saved file
        let savedData = try Data(contentsOf: URL(fileURLWithPath: newTokenPath))
        struct RequestValues: Decodable {
            let accessToken: [String: String]
            let idToken: String
            let refreshToken: String
        }
        let request = try JSONDecoder().decode(RequestValues.self, from: savedData)
        #expect(request.accessToken["accessKeyId"] == "AKIANEW456")
        #expect(request.accessToken["secretAccessKey"] == "newsecret456")
        #expect(request.accessToken["sessionToken"] == "newsession456")
        #expect(request.idToken == "idtoken123")  // Preserved
        #expect(request.refreshToken == "newrefresh456")
    }

    @available(SotoCore 8.0, *)
    @Test("Load token from nonexistent file throws error")
    func loadTokenFileNotFound() async throws {
        let fileSystem = FileSystem(threadPool: .singleton)
        do {
            _ = try await manager.loadToken(from: "/nonexistent/path/token.json", fileSystem: fileSystem)
            Issue.record("Expected tokenLoadFailed error")
        } catch let error as AWSLoginCredentialError {
            #expect(error.code == "tokenLoadFailed")
            #expect(error.message.contains("Cannot read token file"))
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    @available(SotoCore 8.0, *)
    @Test("Load token with invalid JSON throws error")
    func loadTokenInvalidJSON() async throws {
        let tempDirectory = try createTempDirectory()
        defer { removeTempDirectory(tempDirectory) }

        let invalidJSON = "{ invalid json }"
        let tokenPath = tempDirectory.appendingPathComponent("invalid.json").path
        try invalidJSON.write(toFile: tokenPath, atomically: true, encoding: .utf8)

        let fileSystem = FileSystem(threadPool: .singleton)
        do {
            _ = try await manager.loadToken(from: tokenPath, fileSystem: fileSystem)
            Issue.record("Expected tokenParseFailed error")
        } catch let error as AWSLoginCredentialError {
            #expect(error.code == "tokenParseFailed")
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }
}
