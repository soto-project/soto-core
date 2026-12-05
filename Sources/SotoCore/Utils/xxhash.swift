//===----------------------------------------------------------------------===//
//
// This source file is part of the Soto for AWS open source project
//
// Copyright (c) 2026 the Soto project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Soto project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

/// Pure Swift implementation of the xxHash algorithms Amazon S3 accepts as request checksums:
/// XXH64, XXH3 (64 bit) and XXH3 (128 bit), all with seed 0 and the default secret.
///
/// The algorithms are specified at https://github.com/Cyan4973/xxHash/blob/dev/doc/xxhash_spec.md
/// and the output matches the reference implementation (xxHash 0.8.x).
enum XXHash {
    /// A 128 bit hash value
    struct Hash128: Equatable {
        var low64: UInt64
        var high64: UInt64

        /// The hash as 16 bytes in the canonical (big endian) form, high half first.
        var canonicalBytes: [UInt8] {
            XXHash.bigEndianBytes(self.high64) + XXHash.bigEndianBytes(self.low64)
        }
    }

    /// XXH64 hash of `bytes` with seed 0
    static func xxh64(_ input: Span<UInt8>) -> UInt64 {
        let bytes = input.bytes
        let length = bytes.byteCount
        var offset = 0
        var h: UInt64
        if length >= 32 {
            var v1 = prime64_1 &+ prime64_2
            var v2 = prime64_2
            var v3: UInt64 = 0
            var v4 = 0 &- prime64_1
            while offset <= length - 32 {
                v1 = xxh64Round(v1, bytes.readLE64(at: offset))
                v2 = xxh64Round(v2, bytes.readLE64(at: offset + 8))
                v3 = xxh64Round(v3, bytes.readLE64(at: offset + 16))
                v4 = xxh64Round(v4, bytes.readLE64(at: offset + 24))
                offset += 32
            }
            h = rotl(v1, 1) &+ rotl(v2, 7) &+ rotl(v3, 12) &+ rotl(v4, 18)
            h = xxh64MergeRound(h, v1)
            h = xxh64MergeRound(h, v2)
            h = xxh64MergeRound(h, v3)
            h = xxh64MergeRound(h, v4)
        } else {
            h = prime64_5
        }
        h = h &+ UInt64(truncatingIfNeeded: length)
        while offset + 8 <= length {
            h ^= xxh64Round(0, bytes.readLE64(at: offset))
            h = rotl(h, 27) &* prime64_1 &+ prime64_4
            offset += 8
        }
        if offset + 4 <= length {
            h ^= UInt64(bytes.readLE32(at: offset)) &* prime64_1
            h = rotl(h, 23) &* prime64_2 &+ prime64_3
            offset += 4
        }
        while offset < length {
            h ^= UInt64(bytes.readU8(at: offset)) &* prime64_5
            h = rotl(h, 11) &* prime64_1
            offset += 1
        }
        return xxh64Avalanche(h)
    }

    /// XXH3 64 bit hash of `bytes` with seed 0 and the default secret
    static func xxh3(_ input: Span<UInt8>) -> UInt64 {
        let bytes = input.bytes
        let length = bytes.byteCount
        return Self.secret.withUnsafeBytes { secretBuffer in
            let secret = secretBuffer.bytes
            if length <= 16 {
                return xxh3Len0to16(bytes, secret)
            } else if length <= 128 {
                return xxh3Len17to128(bytes, secret)
            } else if length <= 240 {
                return xxh3Len129to240(bytes, secret)
            }
            let acc = xxh3HashLong(bytes, secret)
            return xxh3MergeAccs(acc, secret, offset: 11, start: UInt64(length) &* prime64_1)
        }
    }

    /// XXH3 128 bit hash of `bytes` with seed 0 and the default secret
    static func xxh128(_ input: Span<UInt8>) -> Hash128 {
        let bytes = input.bytes
        let length = bytes.byteCount
        return Self.secret.withUnsafeBytes { secretBuffer in
            let secret = secretBuffer.bytes
            if length <= 16 {
                return xxh128Len0to16(bytes, secret)
            } else if length <= 128 {
                return xxh128Len17to128(bytes, secret)
            } else if length <= 240 {
                return xxh128Len129to240(bytes, secret)
            }
            let acc = xxh3HashLong(bytes, secret)
            return Hash128(
                low64: xxh3MergeAccs(acc, secret, offset: 11, start: UInt64(length) &* prime64_1),
                high64: xxh3MergeAccs(
                    acc,
                    secret,
                    offset: secret.byteCount - stripeLength - 11,
                    start: ~(UInt64(length) &* prime64_2)
                )
            )
        }
    }

    static func bigEndianBytes(_ value: UInt64) -> [UInt8] {
        withUnsafeBytes(of: value.bigEndian) { Array($0) }
    }

    // MARK: Constants

    private static let prime32_1: UInt64 = 0x9E37_79B1
    private static let prime32_2: UInt64 = 0x85EB_CA77
    private static let prime32_3: UInt64 = 0xC2B2_AE3D
    private static let prime64_1: UInt64 = 0x9E37_79B1_85EB_CA87
    private static let prime64_2: UInt64 = 0xC2B2_AE3D_27D4_EB4F
    private static let prime64_3: UInt64 = 0x1656_67B1_9E37_79F9
    private static let prime64_4: UInt64 = 0x85EB_CA77_C2B2_AE63
    private static let prime64_5: UInt64 = 0x27D4_EB2F_1656_67C5
    private static let primeMx1: UInt64 = 0x1656_6791_9E37_79F9
    private static let primeMx2: UInt64 = 0x9FB2_1C65_1E98_DF25

    private static let stripeLength = 64
    private static let midSizeStartOffset = 3
    private static let midSizeLastOffset = 17

    /// XXH3 default secret, 192 bytes
    private static let secret: [UInt8] = [
        0xb8, 0xfe, 0x6c, 0x39, 0x23, 0xa4, 0x4b, 0xbe, 0x7c, 0x01, 0x81, 0x2c, 0xf7, 0x21, 0xad, 0x1c,
        0xde, 0xd4, 0x6d, 0xe9, 0x83, 0x90, 0x97, 0xdb, 0x72, 0x40, 0xa4, 0xa4, 0xb7, 0xb3, 0x67, 0x1f,
        0xcb, 0x79, 0xe6, 0x4e, 0xcc, 0xc0, 0xe5, 0x78, 0x82, 0x5a, 0xd0, 0x7d, 0xcc, 0xff, 0x72, 0x21,
        0xb8, 0x08, 0x46, 0x74, 0xf7, 0x43, 0x24, 0x8e, 0xe0, 0x35, 0x90, 0xe6, 0x81, 0x3a, 0x26, 0x4c,
        0x3c, 0x28, 0x52, 0xbb, 0x91, 0xc3, 0x00, 0xcb, 0x88, 0xd0, 0x65, 0x8b, 0x1b, 0x53, 0x2e, 0xa3,
        0x71, 0x64, 0x48, 0x97, 0xa2, 0x0d, 0xf9, 0x4e, 0x38, 0x19, 0xef, 0x46, 0xa9, 0xde, 0xac, 0xd8,
        0xa8, 0xfa, 0x76, 0x3f, 0xe3, 0x9c, 0x34, 0x3f, 0xf9, 0xdc, 0xbb, 0xc7, 0xc7, 0x0b, 0x4f, 0x1d,
        0x8a, 0x51, 0xe0, 0x4b, 0xcd, 0xb4, 0x59, 0x31, 0xc8, 0x9f, 0x7e, 0xc9, 0xd9, 0x78, 0x73, 0x64,
        0xea, 0xc5, 0xac, 0x83, 0x34, 0xd3, 0xeb, 0xc3, 0xc5, 0x81, 0xa0, 0xff, 0xfa, 0x13, 0x63, 0xeb,
        0x17, 0x0d, 0xdd, 0x51, 0xb7, 0xf0, 0xda, 0x49, 0xd3, 0x16, 0x55, 0x26, 0x29, 0xd4, 0x68, 0x9e,
        0x2b, 0x16, 0xbe, 0x58, 0x7d, 0x47, 0xa1, 0xfc, 0x8f, 0xf8, 0xb8, 0xd1, 0x7a, 0xd0, 0x31, 0xce,
        0x45, 0xcb, 0x3a, 0x8f, 0x95, 0x16, 0x04, 0x28, 0xaf, 0xd7, 0xfb, 0xca, 0xbb, 0x4b, 0x40, 0x7e,
    ]

    // MARK: Helpers

    private static func rotl(_ value: UInt64, _ count: UInt64) -> UInt64 {
        (value << count) | (value >> (64 - count))
    }

    private static func xorshift(_ value: UInt64, _ shift: UInt64) -> UInt64 {
        value ^ (value >> shift)
    }

    /// Multiply two 64 bit values to 128 bits and xor the two halves
    private static func mul128Fold64(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        let product = lhs.multipliedFullWidth(by: rhs)
        return product.low ^ product.high
    }

    // MARK: XXH64

    private static func xxh64Round(_ acc: UInt64, _ input: UInt64) -> UInt64 {
        rotl(acc &+ input &* prime64_2, 31) &* prime64_1
    }

    private static func xxh64MergeRound(_ acc: UInt64, _ value: UInt64) -> UInt64 {
        (acc ^ xxh64Round(0, value)) &* prime64_1 &+ prime64_4
    }

    private static func xxh64Avalanche(_ hash: UInt64) -> UInt64 {
        var h = hash
        h ^= h >> 33
        h = h &* prime64_2
        h ^= h >> 29
        h = h &* prime64_3
        h ^= h >> 32
        return h
    }

    // MARK: XXH3 64 bit

    private static func xxh3Avalanche(_ hash: UInt64) -> UInt64 {
        var h = xorshift(hash, 37)
        h = h &* primeMx1
        return xorshift(h, 32)
    }

    private static func xxh3Rrmxmx(_ hash: UInt64, length: UInt64) -> UInt64 {
        var h = hash
        h ^= rotl(h, 49) ^ rotl(h, 24)
        h = h &* primeMx2
        h ^= (h >> 35) &+ length
        h = h &* primeMx2
        return xorshift(h, 28)
    }

    private static func xxh3Len0to16(_ input: RawSpan, _ secret: RawSpan) -> UInt64 {
        let length = input.byteCount
        if length > 8 {
            let bitflip1 = secret.readLE64(at: 24) ^ secret.readLE64(at: 32)
            let bitflip2 = secret.readLE64(at: 40) ^ secret.readLE64(at: 48)
            let inputLow = input.readLE64(at: 0) ^ bitflip1
            let inputHigh = input.readLE64(at: length - 8) ^ bitflip2
            let acc =
                UInt64(length) &+ inputLow.byteSwapped &+ inputHigh &+ mul128Fold64(inputLow, inputHigh)
            return xxh3Avalanche(acc)
        } else if length >= 4 {
            let input1 = UInt64(input.readLE32(at: 0))
            let input2 = UInt64(input.readLE32(at: length - 4))
            let bitflip = secret.readLE64(at: 8) ^ secret.readLE64(at: 16)
            let input64 = input2 &+ (input1 << 32)
            return xxh3Rrmxmx(input64 ^ bitflip, length: UInt64(length))
        } else if length > 0 {
            let combined =
                UInt32(input.readU8(at: 0)) << 16 | UInt32(input.readU8(at: length >> 1)) << 24 | UInt32(input.readU8(at: length - 1))
                | UInt32(length) << 8
            let bitflip = UInt64(secret.readLE32(at: 0) ^ secret.readLE32(at: 4))
            return xxh64Avalanche(UInt64(combined) ^ bitflip)
        }
        return xxh64Avalanche(secret.readLE64(at: 56) ^ secret.readLE64(at: 64))
    }

    private static func xxh3Mix16B(
        _ input: RawSpan,
        at inputOffset: Int,
        _ secret: RawSpan,
        at secretOffset: Int
    ) -> UInt64 {
        mul128Fold64(
            input.readLE64(at: inputOffset) ^ secret.readLE64(at: secretOffset),
            input.readLE64(at: inputOffset + 8) ^ secret.readLE64(at: secretOffset + 8)
        )
    }

    private static func xxh3Len17to128(_ input: RawSpan, _ secret: RawSpan) -> UInt64 {
        let length = input.byteCount
        var acc = UInt64(length) &* prime64_1
        if length > 32 {
            if length > 64 {
                if length > 96 {
                    acc = acc &+ xxh3Mix16B(input, at: 48, secret, at: 96)
                    acc = acc &+ xxh3Mix16B(input, at: length - 64, secret, at: 112)
                }
                acc = acc &+ xxh3Mix16B(input, at: 32, secret, at: 64)
                acc = acc &+ xxh3Mix16B(input, at: length - 48, secret, at: 80)
            }
            acc = acc &+ xxh3Mix16B(input, at: 16, secret, at: 32)
            acc = acc &+ xxh3Mix16B(input, at: length - 32, secret, at: 48)
        }
        acc = acc &+ xxh3Mix16B(input, at: 0, secret, at: 0)
        acc = acc &+ xxh3Mix16B(input, at: length - 16, secret, at: 16)
        return xxh3Avalanche(acc)
    }

    private static func xxh3Len129to240(_ input: RawSpan, _ secret: RawSpan) -> UInt64 {
        let length = input.byteCount
        var acc = UInt64(length) &* prime64_1
        let rounds = length / 16
        for i in 0..<8 {
            acc = acc &+ xxh3Mix16B(input, at: 16 * i, secret, at: 16 * i)
        }
        var accEnd = xxh3Mix16B(input, at: length - 16, secret, at: 136 - midSizeLastOffset)
        acc = xxh3Avalanche(acc)
        for i in 8..<rounds {
            accEnd = accEnd &+ xxh3Mix16B(input, at: 16 * i, secret, at: 16 * (i - 8) + midSizeStartOffset)
        }
        return xxh3Avalanche(acc &+ accEnd)
    }

    /// Process inputs larger than 240 bytes, returns the 8 accumulators
    private static func xxh3HashLong(_ input: RawSpan, _ secret: RawSpan) -> [UInt64] {
        let length = input.byteCount
        var acc: [UInt64] = [
            prime32_3, prime64_1, prime64_2, prime64_3,
            prime64_4, prime32_2, prime64_5, prime32_1,
        ]
        let stripesPerBlock = (secret.byteCount - stripeLength) / 8
        let blockLength = stripeLength * stripesPerBlock
        let blockCount = (length - 1) / blockLength
        for block in 0..<blockCount {
            for stripe in 0..<stripesPerBlock {
                accumulate512(&acc, input, at: block * blockLength + stripe * stripeLength, secret, at: stripe * 8)
            }
            scramble(&acc, secret, at: secret.byteCount - stripeLength)
        }
        let stripeCount = ((length - 1) - blockLength * blockCount) / stripeLength
        for stripe in 0..<stripeCount {
            accumulate512(&acc, input, at: blockCount * blockLength + stripe * stripeLength, secret, at: stripe * 8)
        }
        accumulate512(&acc, input, at: length - stripeLength, secret, at: secret.byteCount - stripeLength - 7)
        return acc
    }

    private static func accumulate512(
        _ acc: inout [UInt64],
        _ input: RawSpan,
        at inputOffset: Int,
        _ secret: RawSpan,
        at secretOffset: Int
    ) {
        // Slicing once makes every load below a constant offset inside a 64 byte span.
        let stripe = input.extracting(inputOffset..<inputOffset + stripeLength)
        let key = secret.extracting(secretOffset..<secretOffset + stripeLength)
        for lane in 0..<8 {
            let dataValue = stripe.readLE64(at: lane * 8)
            let dataKey = dataValue ^ key.readLE64(at: lane * 8)
            acc[lane ^ 1] = acc[lane ^ 1] &+ dataValue
            acc[lane] = acc[lane] &+ (dataKey & 0xFFFF_FFFF) &* (dataKey >> 32)
        }
    }

    private static func scramble(_ acc: inout [UInt64], _ secret: RawSpan, at secretOffset: Int) {
        for lane in 0..<8 {
            var value = xorshift(acc[lane], 47)
            value ^= secret.readLE64(at: secretOffset + lane * 8)
            acc[lane] = value &* prime32_1
        }
    }

    private static func xxh3MergeAccs(
        _ acc: [UInt64],
        _ secret: RawSpan,
        offset: Int,
        start: UInt64
    ) -> UInt64 {
        var result = start
        for i in 0..<4 {
            result =
                result
                &+ mul128Fold64(
                    acc[2 * i] ^ secret.readLE64(at: offset + 16 * i),
                    acc[2 * i + 1] ^ secret.readLE64(at: offset + 16 * i + 8)
                )
        }
        return xxh3Avalanche(result)
    }

    // MARK: XXH3 128 bit

    private static func xxh128Len0to16(_ input: RawSpan, _ secret: RawSpan) -> Hash128 {
        let length = input.byteCount
        if length > 8 {
            let bitflipLow = secret.readLE64(at: 32) ^ secret.readLE64(at: 40)
            let bitflipHigh = secret.readLE64(at: 48) ^ secret.readLE64(at: 56)
            let inputLow = input.readLE64(at: 0)
            var inputHigh = input.readLE64(at: length - 8)
            let product = (inputLow ^ inputHigh ^ bitflipLow).multipliedFullWidth(by: prime64_1)
            var mLow = product.low &+ (UInt64(length - 1) << 54)
            var mHigh = product.high
            inputHigh ^= bitflipHigh
            mHigh = mHigh &+ inputHigh &+ (inputHigh & 0xFFFF_FFFF) &* (prime32_2 &- 1)
            mLow ^= mHigh.byteSwapped
            let h = mLow.multipliedFullWidth(by: prime64_2)
            let high = h.high &+ mHigh &* prime64_2
            return Hash128(low64: xxh3Avalanche(h.low), high64: xxh3Avalanche(high))
        } else if length >= 4 {
            let inputLow = UInt64(input.readLE32(at: 0))
            let inputHigh = UInt64(input.readLE32(at: length - 4))
            let input64 = inputLow &+ (inputHigh << 32)
            let bitflip = secret.readLE64(at: 16) ^ secret.readLE64(at: 24)
            let keyed = input64 ^ bitflip
            let product = keyed.multipliedFullWidth(by: prime64_1 &+ UInt64(length) << 2)
            var mHigh = product.high &+ (product.low << 1)
            var mLow = product.low ^ (mHigh >> 3)
            mLow = xorshift(mLow, 35)
            mLow = mLow &* primeMx2
            mLow = xorshift(mLow, 28)
            mHigh = xxh3Avalanche(mHigh)
            return Hash128(low64: mLow, high64: mHigh)
        } else if length > 0 {
            let combinedLow =
                UInt32(input.readU8(at: 0)) << 16 | UInt32(input.readU8(at: length >> 1)) << 24 | UInt32(input.readU8(at: length - 1))
                | UInt32(length) << 8
            let swapped = combinedLow.byteSwapped
            let combinedHigh = (swapped << 13) | (swapped >> 19)
            let bitflipLow = UInt64(secret.readLE32(at: 0) ^ secret.readLE32(at: 4))
            let bitflipHigh = UInt64(secret.readLE32(at: 8) ^ secret.readLE32(at: 12))
            return Hash128(
                low64: xxh64Avalanche(UInt64(combinedLow) ^ bitflipLow),
                high64: xxh64Avalanche(UInt64(combinedHigh) ^ bitflipHigh)
            )
        }
        let bitflipLow = secret.readLE64(at: 64) ^ secret.readLE64(at: 72)
        let bitflipHigh = secret.readLE64(at: 80) ^ secret.readLE64(at: 88)
        return Hash128(low64: xxh64Avalanche(bitflipLow), high64: xxh64Avalanche(bitflipHigh))
    }

    private static func xxh128Mix32B(
        _ acc: Hash128,
        _ input: RawSpan,
        at offset1: Int,
        at offset2: Int,
        _ secret: RawSpan,
        at secretOffset: Int
    ) -> Hash128 {
        var acc = acc
        acc.low64 = acc.low64 &+ xxh3Mix16B(input, at: offset1, secret, at: secretOffset)
        acc.low64 ^= input.readLE64(at: offset2) &+ input.readLE64(at: offset2 + 8)
        acc.high64 = acc.high64 &+ xxh3Mix16B(input, at: offset2, secret, at: secretOffset + 16)
        acc.high64 ^= input.readLE64(at: offset1) &+ input.readLE64(at: offset1 + 8)
        return acc
    }

    private static func xxh128Finalize(_ acc: Hash128, length: Int) -> Hash128 {
        let low = acc.low64 &+ acc.high64
        let high = acc.low64 &* prime64_1 &+ acc.high64 &* prime64_4 &+ UInt64(length) &* prime64_2
        return Hash128(low64: xxh3Avalanche(low), high64: 0 &- xxh3Avalanche(high))
    }

    private static func xxh128Len17to128(_ input: RawSpan, _ secret: RawSpan) -> Hash128 {
        let length = input.byteCount
        var acc = Hash128(low64: UInt64(length) &* prime64_1, high64: 0)
        if length > 32 {
            if length > 64 {
                if length > 96 {
                    acc = xxh128Mix32B(acc, input, at: 48, at: length - 64, secret, at: 96)
                }
                acc = xxh128Mix32B(acc, input, at: 32, at: length - 48, secret, at: 64)
            }
            acc = xxh128Mix32B(acc, input, at: 16, at: length - 32, secret, at: 32)
        }
        acc = xxh128Mix32B(acc, input, at: 0, at: length - 16, secret, at: 0)
        return xxh128Finalize(acc, length: length)
    }

    private static func xxh128Len129to240(_ input: RawSpan, _ secret: RawSpan) -> Hash128 {
        let length = input.byteCount
        var acc = Hash128(low64: UInt64(length) &* prime64_1, high64: 0)
        var i = 32
        while i < 160 {
            acc = xxh128Mix32B(acc, input, at: i - 32, at: i - 16, secret, at: i - 32)
            i += 32
        }
        acc.low64 = xxh3Avalanche(acc.low64)
        acc.high64 = xxh3Avalanche(acc.high64)
        i = 160
        while i <= length {
            acc = xxh128Mix32B(acc, input, at: i - 32, at: i - 16, secret, at: midSizeStartOffset + i - 160)
            i += 32
        }
        // the last 32 bytes are mixed with the seed negated, which is a no-op for seed 0
        acc = xxh128Mix32B(
            acc,
            input,
            at: length - 16,
            at: length - 32,
            secret,
            at: 136 - midSizeLastOffset - 16
        )
        return xxh128Finalize(acc, length: length)
    }
}

extension RawSpan {

    fileprivate func readU8(at offset: Int) -> UInt8 {
        self.unsafeLoad(fromByteOffset: offset, as: UInt8.self)
    }

    fileprivate func readLE64(at offset: Int) -> UInt64 {
        UInt64(littleEndian: self.unsafeLoadUnaligned(fromByteOffset: offset, as: UInt64.self))
    }

    fileprivate func readLE32(at offset: Int) -> UInt32 {
        UInt32(littleEndian: self.unsafeLoadUnaligned(fromByteOffset: offset, as: UInt32.self))
    }
}
