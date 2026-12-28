import AVFoundation
import CryptoKit

struct TalkError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// All native inference runs on the session's serial input queue.
final class Listener {
    let recognizer: OpaquePointer
    let detector: OpaquePointer
    let silence: Int, limit: Int
    private var samples = [Float]()
    private var pending = [Float]()
    private var started = false
    enum Event { case speech, end([Float]) }

    init(_ directory: URL, threshold: Double, gap: Double, maximum: Int) throws {
        try SpeechPack.verify(directory)
        silence = Int(gap * 16000)
        limit = maximum * 16000
        var config = SherpaOnnxOfflineRecognizerConfig()
        config.feat_config.sample_rate = 16000
        config.feat_config.feature_dim = 80
        config.model_config.num_threads = 4
        config.model_config.sense_voice.use_itn = 1
        let model = directory.appendingPathComponent("model.int8.onnx").path
        let tokens = directory.appendingPathComponent("tokens.txt").path
        let r = model.withCString { m in tokens.withCString { t in "auto".withCString { lang in
            config.model_config.tokens = t
            config.model_config.sense_voice.model = m
            config.model_config.sense_voice.language = lang
            return SherpaOnnxCreateOfflineRecognizer(&config)
        } } }
        guard let r else { throw TalkError("SenseVoiceSmall 加载失败，请重新安装应用。") }
        recognizer = r
        var v = SherpaOnnxVadModelConfig()
        v.sample_rate = 16000
        v.num_threads = 1
        v.silero_vad.window_size = 512
        v.silero_vad.threshold = Float(threshold)
        v.silero_vad.min_speech_duration = 0.16
        v.silero_vad.min_silence_duration = Float(gap)
        v.silero_vad.max_speech_duration = Float(maximum + 2)
        let d = resource.appendingPathComponent("silero_vad.onnx").path.withCString { path in
            v.silero_vad.model = path
            return SherpaOnnxCreateVoiceActivityDetector(&v, Float(maximum + 5))
        }
        guard let d else { SherpaOnnxDestroyOfflineRecognizer(r); throw TalkError("人声检测器加载失败。") }
        detector = d
    }
    deinit {
        SherpaOnnxDestroyOfflineRecognizer(recognizer)
        SherpaOnnxDestroyVoiceActivityDetector(detector)
    }
    func reset() {
        SherpaOnnxVoiceActivityDetectorReset(detector)
        samples.removeAll(); pending.removeAll(); started = false
    }
    func feed(_ input: [Float], emit: (Event) -> Void) {
        pending += input
        var offset = 0
        while offset + 512 <= pending.count {
            let frame = pending[offset..<(offset+512)]
            frame.withUnsafeBufferPointer { SherpaOnnxVoiceActivityDetectorAcceptWaveform(detector, $0.baseAddress, 512) }
            offset += 512
            samples += frame
            if !started {
                // Half a second before speech, plus the detector's onset delay.
                if samples.count > 11264 { samples.removeFirst(samples.count - 11264) }
                if SherpaOnnxVoiceActivityDetectorDetected(detector) != 0 {
                    started = true; emit(.speech)
                }
            }
            let finished = SherpaOnnxVoiceActivityDetectorEmpty(detector) == 0
            if finished || (started && samples.count >= limit) {
                let tail = finished ? max(0, silence - 4800) : 0
                let result = Array(samples.dropLast(min(tail, max(0,samples.count-4800))))
                reset(); emit(.end(result)); return
            }
        }
        pending.removeFirst(offset)
    }
    func text(_ audio: [Float]) throws -> String {
        var result = [String](), start = 0
        while start < audio.count {
            var end = min(audio.count,start+16000*28)
            if end < audio.count {
                // Prefer a low energy boundary for long utterances.
                var best = Float.infinity
                for i in stride(from:end-64000,to:end,by:320) {
                    let power = audio[i..<(i+320)].reduce(Float.zero) { $0 + $1*$1 }
                    if power < best { best = power; end = i+160 }
                }
            }
            guard let stream = SherpaOnnxCreateOfflineStream(recognizer) else { throw TalkError("无法启动识别。") }
            defer { SherpaOnnxDestroyOfflineStream(stream) }
            audio[start..<end].withUnsafeBufferPointer { SherpaOnnxAcceptWaveformOffline(stream,16000,$0.baseAddress,Int32($0.count)) }
            SherpaOnnxDecodeOfflineStream(recognizer,stream)
            guard let output = SherpaOnnxGetOfflineStreamResult(stream) else { throw TalkError("语音转写失败。") }
            defer { SherpaOnnxDestroyOfflineRecognizerResult(output) }
            if let t = output.pointee.text { result.append(String(cString:t)) }
            start = end
        }
        return result.joined(separator:" ").trimmingCharacters(in:.whitespacesAndNewlines)
    }
}

enum SpeechPack {
    static let folder = resource.appendingPathComponent("SenseVoiceSmall")
    static let checks = ["model.int8.onnx":"c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51", "tokens.txt":"f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc"]
    static var installed: Bool { checks.keys.allSatisfy { FileManager.default.fileExists(atPath:folder.appendingPathComponent($0).path) } }
    static func check(_ url: URL, _ digest: String) throws {
        let data = try Data(contentsOf:url,options:.mappedIfSafe)
        guard SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined() == digest else {
            throw TalkError("内置识别模型校验未通过，请重新安装应用。")
        }
    }
    static func verify(_ dir: URL) throws {
        for (file,digest) in checks { try check(dir.appendingPathComponent(file),digest) }
    }
}
