//
//  SIMDScanner.swift
//  CSVCoder
//
//  SIMD-accelerated byte scanning for CSV parsing.
//  Uses 64-byte vectors for ~8x speedup over scalar scanning.
//  Includes SWAR (SIMD Within A Register) for 8-byte operations on smaller fields.
//

import AemiKernel
import AemiKernels
import Foundation

// MARK: - SWARUtils

/// SWAR (SIMD Within A Register) utilities for 8-byte parallel operations.
///
/// Processes 8 bytes at a time using UInt64 bit manipulation.
/// Used as fallback for fields smaller than 64 bytes.
enum SWARUtils: Sendable {
    /// Broadcasts a single byte to all 8 positions of a UInt64.
    @inline(__always)
    static func broadcast(_ byte: UInt8) -> UInt64 {
        UInt64(byte) &* 0x0101_0101_0101_0101
    }

    /// Returns a mask whose lowest set byte is the first byte equal to the target: aemi's `SWAR.equals`.
    ///
    /// Exact for "is there a match" and for the lowest match, and nothing else: the borrow out of a zero byte also flags the
    /// byte above it when that byte is 0x01, so do not count its set bits. Use ``exactMatchMask(_:target:)`` to count.
    @inline(__always)
    static func findByte(_ word: UInt64, target: UInt8) -> UInt64 {
        SWAR.equals(word, target)
    }

    /// Returns a mask with the high bit set in exactly the bytes equal to the target: aemi's `SWAR.equalLanes` (no byte
    /// influences its neighbour; one operation dearer than ``findByte(_:target:)``).
    @inline(__always)
    static func exactMatchMask(_ word: UInt64, target: UInt8) -> UInt64 {
        SWAR.equalLanes(word, target)
    }

    /// Checks if any byte in the word matches any of the four targets.
    @inline(__always)
    static func hasAnyByte(_ word: UInt64, _ t1: UInt8, _ t2: UInt8, _ t3: UInt8, _ t4: UInt8) -> Bool {
        findByte(word, target: t1) != 0 || findByte(word, target: t2) != 0 || findByte(word, target: t3) != 0
            || findByte(word, target: t4) != 0
    }

    /// Finds the byte index (0-7) of the first match, or nil if none.
    @inline(__always)
    static func firstMatchIndex(_ mask: UInt64) -> Int? {
        guard mask != 0 else { return nil }
        // Each match sets the high bit of its byte (0x80 pattern)
        // Divide by 8 to convert bit position to byte position
        return mask.trailingZeroBitCount / 8
    }

    /// Loads 8 bytes from buffer as a UInt64 (little-endian).
    ///
    /// Uses unaligned load to avoid alignment requirements.
    @inline(__always)
    static func load(_ buffer: UnsafePointer<UInt8>) -> UInt64 {
        unsafe UnsafeRawPointer(buffer).loadUnaligned(as: UInt64.self)
    }
}

// MARK: - SIMD Loading

/// Loads 64 bytes from a buffer into a SIMD64 vector.
///
/// Package-internal for use by SIMDScanner and its extensions.
@inline(__always)
func loadSIMD64(from buffer: UnsafePointer<UInt8>) -> SIMD64<UInt8> {
    unsafe UnsafeRawPointer(buffer).loadUnaligned(as: SIMD64<UInt8>.self)
}

// MARK: - SIMDScanner

/// SIMD-accelerated scanner for finding CSV structural characters.
///
/// Uses 64-byte SIMD vectors to scan for quotes, delimiters, and newlines.
/// Falls back to SWAR (8-byte) for smaller data, then scalar for remainder.
struct SIMDScanner: Sendable {
    // MARK: Internal

    /// Represents a structural index entry.
    struct StructuralPosition: Sendable {
        let offset: Int
        let byte: UInt8

        var isQuote: Bool { byte == SIMDScanner.quote }
        var isComma: Bool { byte == SIMDScanner.comma }
        var isNewline: Bool { byte == SIMDScanner.cr || byte == SIMDScanner.lf }
    }

    /// Result of scanning a buffer for row boundaries.
    struct RowBoundaries: Sendable {
        /// Start offsets of each row in the buffer.
        let rowStarts: [Int]
        /// Whether the buffer ends mid-quote (incomplete row).
        let endsInQuote: Bool
        /// Offset where the last complete row ends.
        let lastCompleteRowEnd: Int
    }

    /// Scans a buffer for structural CSV characters using SIMD.
    ///
    /// Returns positions of all quotes, delimiters, and newlines.
    ///
    /// - Parameters:
    ///   - buffer: Pointer to UTF-8 bytes.
    ///   - count: Number of bytes to scan.
    ///   - delimiter: The field delimiter byte (default comma).
    /// - Returns: Array of structural positions sorted by offset.
    @inline(__always)
    static func scanStructural(
        buffer: UnsafePointer<UInt8>,
        count: Int,
        delimiter: UInt8 = comma,
    ) -> [StructuralPosition] {
        guard count > 0 else { return [] }
        var positions: [StructuralPosition] = []
        positions.reserveCapacity(count / 32)

        // Delegate to `CAemiKernels/adf_csv_stage1` (64B NEON / AVX2 / SSE2 bitmask extraction,
        // ~7.7 GB/s on Apple Silicon — eliminates the 64-iteration Swift `SIMDMask` loop).
        var scratch = [UInt32](repeating: 0, count: 4096)
        var inQuote: UInt8 = 0
        var offset = 0
        while offset < count {
            let (written, consumed) = scratch.withUnsafeMutableBufferPointer { outBuf in
                guard let outBase = outBuf.baseAddress else { return (0, 0) }
                return unsafe AemiKernels.csvStage1(
                    base: buffer.advanced(by: offset),
                    count: count - offset,
                    delimiter: delimiter,
                    quote: quote,
                    mode: .allStructural,
                    offsetBase: 0,
                    into: outBase,
                    capacity: outBuf.count,
                    inQuote: &inQuote
                )
            }
            for k in 0..<written {
                let pos = offset + Int(scratch[k])
                unsafe positions.append(StructuralPosition(offset: pos, byte: buffer[pos]))
            }
            guard consumed > 0 else { break }
            offset += consumed
        }
        return positions
    }

    /// Finds row boundaries in a buffer, accounting for quoted fields via 64-bit SIMD prefix-XOR (`csvStage1`).
    static func findRowBoundaries(
        buffer: UnsafePointer<UInt8>,
        count: Int,
        delimiter: UInt8 = comma,
        startOffset: Int = 0,
    ) -> RowBoundaries {
        guard count > 0 else {
            return RowBoundaries(rowStarts: [startOffset], endsInQuote: false, lastCompleteRowEnd: startOffset)
        }
        var rowStarts: [Int] = [startOffset]
        var lastNewlineEnd = 0
        var scratch = [UInt32](repeating: 0, count: 4096)
        var inQuote: UInt8 = 0
        var offset = 0

        while offset < count {
            let (written, consumed) = scratch.withUnsafeMutableBufferPointer { outBuf in
                guard let outBase = outBuf.baseAddress else { return (0, 0) }
                return unsafe AemiKernels.csvStage1(
                    base: buffer.advanced(by: offset),
                    count: count - offset,
                    delimiter: delimiter,
                    quote: quote,
                    mode: .unquotedOnly,
                    offsetBase: 0,
                    into: outBase,
                    capacity: outBuf.count,
                    inQuote: &inQuote
                )
            }
            for k in 0..<written {
                let pos = offset + Int(scratch[k])
                let byte = unsafe buffer[pos]
                guard byte == cr || byte == lf else { continue }
                var endOffset = pos
                if byte == cr, pos + 1 < count, unsafe buffer[pos + 1] == lf {
                    endOffset = pos + 1
                }
                if byte == lf, pos > 0, unsafe buffer[pos - 1] == cr {
                    continue
                }
                lastNewlineEnd = endOffset + 1
                if lastNewlineEnd < count {
                    rowStarts.append(startOffset + lastNewlineEnd)
                }
            }
            guard consumed > 0 else { break }
            offset += consumed
        }

        return RowBoundaries(
            rowStarts: rowStarts,
            endsInQuote: inQuote != 0,
            lastCompleteRowEnd: startOffset + lastNewlineEnd,
        )
    }

    /// Counts approximate row count in buffer using SIMD `AemiKernels.firstIndexOfByte` (`memchr`).
    @inline(__always)
    static func countNewlinesApprox(
        buffer: UnsafePointer<UInt8>,
        count: Int,
    ) -> Int {
        guard count > 0 else { return 0 }
        var total = 0
        var offset = 0
        while offset < count {
            let step = unsafe AemiKernels.firstIndexOfByte(base: buffer + offset, count: count - offset, needle: lf)
            guard step < count - offset else { break }
            total += 1
            offset += step + 1
        }
        return total
    }

    // MARK: Private

    // CSV structural bytes (ASCII)
    private static let quote: UInt8 = 0x22  // "
    private static let comma: UInt8 = 0x2C  // ,
    private static let cr: UInt8 = 0x0D  // \r
    private static let lf: UInt8 = 0x0A  // \n
}
