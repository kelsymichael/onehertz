import AVFoundation
import CoreMedia

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let asset = AVURLAsset(url: url)
let track = try await asset.loadTracks(withMediaType: .video).first!
let reader = try AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
let provider = reader.outputProvider(for: output)
try reader.start()
var index = 0
let scale: CMTimeScale = 15360
while let sample = try await provider.next(), index < 2 {
    guard sample.sampleCount == 1, let data = CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>(sample) else { continue }
    var props = data.sampleProperties
    let kept = props[0].attachments
    props.timings = .sequential(presentationTimeOfFirstSample: CMTime(value: Int64(index) * 256, timescale: scale),
                                uniformDuration: CMTime(value: 256, timescale: scale))
    // A: set the collection's attachments after init
    var a = CMReadySampleBuffer(dataBuffer: data.content, formatDescription: data.formatDescription, sampleProperties: props)
    a.sampleProperties.attachments = [kept]
    print(index, "A collection set  :", a.sampleProperties[0].attachments.dictionaryRepresentation.keys.sorted())
    // B: single-sample accessor
    var b = CMReadySampleBuffer(dataBuffer: data.content, formatDescription: data.formatDescription, sampleProperties: props)
    b.sampleProperties[0].attachments = kept
    print(index, "B element set     :", b.sampleProperties[0].attachments.dictionaryRepresentation.keys.sorted())
    // C: explicit collection init with attachments
    let c = CMReadySampleBuffer(dataBuffer: data.content, formatDescription: data.formatDescription,
        sampleProperties: .init(sampleCount: 1, sizes: props.sizes, timings: props.timings, attachments: [kept]))
    print(index, "C init attachments:", c.sampleProperties[0].attachments.dictionaryRepresentation.keys.sorted())
    // D: array literal of SampleProperties
    let d = CMReadySampleBuffer(dataBuffer: data.content, formatDescription: data.formatDescription,
        sampleProperties: [.init(size: props[0].size, timing: props[0].timing, attachments: kept)])
    print(index, "D literal         :", d.sampleProperties[0].attachments.dictionaryRepresentation.keys.sorted(), d.presentationTimeStamp.value, d.duration.value)
    let dynamic = CMReadySampleBuffer<CMSampleBuffer.DynamicContent>(a)
    dynamic.withUnsafeSampleBuffer { raw in
        print(index, "A raw:", CMSampleBufferGetSampleAttachmentsArray(raw, createIfNecessary: false) as Any)
    }
    index += 1
}
