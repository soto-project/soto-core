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

struct EnvironmentTests {
    @available(SotoCore 8.0, *)
    @Test
    func testGetPathFromEnvironment() {
        let path = Environment["PATH"]
        #expect(path != nil)
        #expect(path != "")
    }
}
