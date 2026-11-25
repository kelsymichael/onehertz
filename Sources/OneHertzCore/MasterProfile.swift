import CoreMedia
import CoreVideo
import VideoToolbox

/// The HEVC flavour of the master movie, best first.
///
/// 4:4:4 keeps coloured thin detail (small coloured text, 1 px lines) that 4:2:2 and 4:2:0
/// blur whatever the quality setting. See research/2026-11-18/design-lab/critic-fidelity.json
/// (a record that is not in the public copy).
public enum MasterProfile: String, CaseIterable, Sendable, Codable {
    case main444Ten = "HEVC_Main44410_AutoLevel"
    case main422Ten = "HEVC_Main42210_AutoLevel"
    case main = "HEVC_Main_AutoLevel"

    /// The pixel format to request from the capture stream for this profile.
    public var pixelFormat: OSType {
        switch self {
        case .main444Ten, .main422Ten: kCVPixelFormatType_444YpCbCr10BiPlanarFullRange
        case .main: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }
    }

    /// Colour tags for buffers that arrive untagged, or nil when the capture stream tags them itself.
    public var colourTags: ColourTags? {
        switch self {
        case .main444Ten, .main422Ten: .screenCaptureTenBit
        case .main: nil
        }
    }

    /// The profiles the hardware HEVC encoder accepts at this size, best first.
    public static func supported(width: Int, height: Int) -> [MasterProfile] {
        var properties: CFDictionary?
        let specification = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary
        let status = VTCopySupportedPropertyDictionaryForEncoder(
            width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: specification, encoderIDOut: nil, supportedPropertiesOut: &properties)
        guard status == noErr,
              let all = properties as? [String: Any],
              let entry = all[kVTCompressionPropertyKey_ProfileLevel as String] as? [String: Any]
        else { return [] }
        let names = Set(entry.values.compactMap { $0 as? [String] }.joined())
        return allCases.filter { names.contains($0.rawValue) }
    }

    /// The best profile the hardware encoder accepts, or plain Main when it reports nothing.
    public static func best(width: Int, height: Int) -> MasterProfile {
        best(among: supported(width: width, height: height))
    }

    static func best(among supported: [MasterProfile]) -> MasterProfile {
        allCases.first(where: supported.contains) ?? .main
    }
}

/// Colour description written onto pixel buffers and into the movie.
public struct ColourTags: Sendable, Equatable {
    public let primaries: String
    public let transfer: String
    public let matrix: String

    /// What ScreenCaptureKit's 10-bit 4:4:4 buffers contain when the stream's colour space is
    /// Display P3: P3 primaries, the sRGB curve, and the BT.601 matrix at full range. The
    /// buffers carry no tags of their own, and the matrix was measured, not assumed: read as
    /// BT.709 the same pixels are off by 7 levels. See research/2026-11-18/live-spike/Spike3-results.txt.
    public static let screenCaptureTenBit = ColourTags(
        primaries: kCVImageBufferColorPrimaries_P3_D65 as String,
        transfer: kCVImageBufferTransferFunction_sRGB as String,
        matrix: kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String)

    func apply(to buffer: CVPixelBuffer) {
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, primaries as CFString, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, transfer as CFString, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, matrix as CFString, .shouldPropagate)
    }
}
