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

@testable import INIParser

struct INIParserTests {
    @Test func testWindowsLineEndings() throws {
        let raw = "[default]\r\naws_access_key_id = AKIDEXAMPLE\r\naws_secret_access_key = SECRET\r\n\r\n[other]\r\nregion = eu-west-1\r\n"

        let ini = try INIParser(raw)

        #expect(ini.sections["default"]?["aws_access_key_id"] == "AKIDEXAMPLE")
        #expect(ini.sections["default"]?["aws_secret_access_key"] == "SECRET")
        #expect(ini.sections["other"]?["region"] == "eu-west-1")
    }

    @Test func testExample() {
        let raw = """
            ; last modified 1 April 2017 by Rockford Wei
            ## This is another comment
              freeVar1 = 1
              freeVar2 = 2;
              url = http://example.com/results?limit=10
              [owner]
              name =  Rocky
              organization = PerfectlySoft
              ;
              [database]
                  server = 192.0.2.42 ; use IP address in case network name resolution is not working
                  port = 143
                  file = \"中文.dat  ' ' \"
              [汉化]
              变量1 = 🇨🇳 ;使用utf8
              变量2 = 加拿大。
              [ 乱死了 ]
                foo = bar
            """

        var ini: INIParser?
        #expect(throws: Never.self) { ini = try INIParser(raw) }

        #expect(ini?.anonymousSection["freeVar1"] ?? "" == "1")
        #expect(ini?.anonymousSection["freeVar2"] ?? "" == "2")
        #expect(ini?.anonymousSection["url"] ?? "" == "http://example.com/results?limit=10")
        #expect(ini?.sections["owner"]?["name"] ?? "" == "Rocky")
        #expect(ini?.sections["owner"]?["organization"] ?? "" == "PerfectlySoft")
        #expect(ini?.sections["database"]?["server"] ?? "" == "192.0.2.42")
        #expect(ini?.sections["database"]?["port"] ?? "" == "143")
        #expect(ini?.sections["database"]?["file"] ?? "" == "\"中文.dat  \' \' \"")
        #expect(ini?.sections["汉化"]?["变量1"] ?? "" == "🇨🇳")
        #expect(ini?.sections["汉化"]?["变量2"] ?? "" == "加拿大。")
        #expect(ini?.sections[" 乱死了 "] != nil)
    }

    @Test func testValueKeepsInnerWhitespace() throws {
        let raw = """
            [profile]
            credential_process = /opt/bin/awscreds-custom --username helen
            role_session_name =  my session\t
            region = us-east-1 ; a comment
            """

        let ini = try INIParser(raw)

        #expect(ini.sections["profile"]?["credential_process"] == "/opt/bin/awscreds-custom --username helen")
        #expect(ini.sections["profile"]?["role_session_name"] == "my session")
        #expect(ini.sections["profile"]?["region"] == "us-east-1")
    }

    @Test func testValueKeepsHashThatIsNotAComment() throws {
        let raw = """
            [profile dev]
            sso_start_url = https://my-sso-portal.awsapps.com/start#/
            credential_process = /opt/bin/awscreds --account "team#prod" # a comment
            region = us-east-1\t# another comment
            output =# no value
            """

        let ini = try INIParser(raw)

        #expect(ini.sections["profile dev"]?["sso_start_url"] == "https://my-sso-portal.awsapps.com/start#/")
        #expect(ini.sections["profile dev"]?["credential_process"] == "/opt/bin/awscreds --account \"team#prod\"")
        #expect(ini.sections["profile dev"]?["region"] == "us-east-1")
        #expect(ini.sections["profile dev"]?["output"] == "")
    }
}
