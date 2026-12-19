import Foundation
import ImageIO
import Photos
import Compression
import LuminaEditShared

/// Diagnostic reader for Apple Photographic Style metadata (`{MakerApple}` keys `"64"` / `"84"` and
/// `PHAsset` `adjustmentData` `"SemanticStyle"` payloads).
/// Never modifies Apple's private `styledeltamap` — purely surfaces diagnostic capture provenance.
public enum AppleStyleMetadataReader {

    /// Reads `{MakerApple}` (`"84"` Gen 2–3 / `"64"` Gen 1) from raw HEIC/JPEG/DNG image data.
    public static func readCapturedStyle(from data: Data) -> AppleCapturedStyleInfo? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let makerApple = props[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any] else {
            return nil
        }
        return AppleStyleMetadataParser.parseMakerAppleDictionary(makerApple)
    }

    /// Reads `{MakerApple}` from an on-disk original image URL without decoding pixels.
    public static func readCapturedStyle(from url: URL) -> AppleCapturedStyleInfo? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let makerApple = props[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any] else {
            return nil
        }
        return AppleStyleMetadataParser.parseMakerAppleDictionary(makerApple)
    }

    /// Inspects a `PHAsset`'s `adjustmentData` (decompressing Apple's zlib-compressed `SemanticStyle` plist/JSON)
    /// and falls back to `{MakerApple}` from the asset's original image data.
    public static func readCapturedStyle(for asset: PHAsset, fallbackImageData: Data? = nil) async -> AppleCapturedStyleInfo? {
        if let fromAdjustments = await readFromAdjustmentData(for: asset) {
            return fromAdjustments
        }
        if let fallbackImageData,
           let fromMaker = readCapturedStyle(from: fallbackImageData) {
            return fromMaker
        }
        return nil
    }

    private static func readFromAdjustmentData(for asset: PHAsset) async -> AppleCapturedStyleInfo? {
        await withCheckedContinuation { continuation in
            let options = PHContentEditingInputRequestOptions()
            options.isNetworkAccessAllowed = true
            options.canHandleAdjustmentData = { _ in true }

            asset.requestContentEditingInput(with: options) { input, _ in
                guard let adjData = input?.adjustmentData?.data, !adjData.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }
                let parsed = decodeAdjustmentBlob(adjData)
                continuation.resume(returning: parsed)
            }
        }
    }

    /// Decodes an Apple Photos `adjustmentData.data` blob (raw plist/JSON or zlib-compressed plist/JSON).
    public static func decodeAdjustmentBlob(_ data: Data) -> AppleCapturedStyleInfo? {
        if let direct = parsePlistOrJSON(data) {
            return direct
        }
        if let decompressed = decompressZlib(data),
           let parsed = parsePlistOrJSON(decompressed) {
            return parsed
        }
        // Some Apple adjustment blobs prepend a 2-byte RFC 1950 zlib header (`0x78 ...`) before raw deflate.
        if data.count > 2,
           let decompressed = decompressZlib(data.subdata(in: 2..<data.count)),
           let parsed = parsePlistOrJSON(decompressed) {
            return parsed
        }
        return nil
    }

    private static func parsePlistOrJSON(_ data: Data) -> AppleCapturedStyleInfo? {
        if let plistObj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let parsed = AppleStyleMetadataParser.parseAdjustmentPayload(plistObj) {
            return parsed
        }
        if let jsonObj = try? JSONSerialization.jsonObject(with: data, options: []),
           let parsed = AppleStyleMetadataParser.parseAdjustmentPayload(jsonObj) {
            return parsed
        }
        return nil
    }

    private static func decompressZlib(_ compressed: Data) -> Data? {
        guard !compressed.isEmpty else { return nil }
        let maxOutputBytes = min(max(compressed.count * 12, 65_536), 4 * 1024 * 1024)
        var dstBuffer = [UInt8](repeating: 0, count: maxOutputBytes)

        let decodedSize = compressed.withUnsafeBytes { srcRaw -> Int in
            guard let srcBase = srcRaw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(
                &dstBuffer,
                maxOutputBytes,
                srcBase,
                compressed.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        guard decodedSize > 0 else { return nil }
        return Data(dstBuffer.prefix(decodedSize))
    }
}
