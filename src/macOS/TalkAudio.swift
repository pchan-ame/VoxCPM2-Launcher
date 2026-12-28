import AVFoundation

// Pipe I/O is serialized on queue; cancellation only signals the child process.
final class TalkSpeaker: @unchecked Sendable {
    private let process = Process(), input = Pipe(), output = Pipe()
    private let queue = DispatchQueue(label:"studio.speech",qos:.userInitiated)
    init(options:TalkOptions, voice:Voice?) throws {
        process.executableURL = resource.appendingPathComponent("runtime/bin/python")
        process.arguments = ["-IBu",resource.appendingPathComponent("render.py").path,"--conversation"]
        process.environment = ["HOME":NSHomeDirectory(),"PATH":"/usr/bin:/bin","LANG":"en_US.UTF-8","TMPDIR":NSTemporaryDirectory()]
        process.currentDirectoryURL = resource
        process.standardInput = input; process.standardOutput = output; process.standardError = FileHandle.nullDevice
        _ = fcntl(input.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
        try process.run()
        queue.async { [self] in
            let quality = SpeechQuality.presets.first { $0.flag == options.quality } ?? .standard
            var job:[String:Any] = ["steps":quality.steps,"cfg":quality.cfg,"pause":0.25,"style":options.style]
            voice?.apply(to:&job)
            do { try send(job) } catch { stop() }
        }
    }
    private func send(_ value:Any) throws {
        var data = try JSONSerialization.data(withJSONObject:value,options:.fragmentsAllowed)
        data.append(10); try input.fileHandleForWriting.write(contentsOf:data)
    }
    private func read(_ count:Int) throws -> Data {
        var data = Data()
        while data.count < count {
            guard let next = try output.fileHandleForReading.read(upToCount:count-data.count), !next.isEmpty else { throw TalkError("合成进程已退出，请检查可用内存和声线。") }
            data += next
        }
        return data
    }
    func synth(_ text:String) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do {
                    try send(text)
                    let size = try read(8).withUnsafeBytes { $0.loadUnaligned(as:UInt64.self) }
                    guard (45...64000000).contains(size) else { throw TalkError("返回的语音长度异常。") }
                    let data = try read(Int(size))
                    guard data.starts(with:"RIFF".utf8) else { throw TalkError("无效的语音数据。") }
                    continuation.resume(returning:data)
                } catch { continuation.resume(throwing:error) }
            }
        }
    }
    func stop() { if process.isRunning { process.terminate() } }
    deinit { stop() }
    static func join(_ parts:[Data]) -> Data? {
        guard var output = parts.first else { return nil }
        for part in parts.dropFirst() { output.append(part.dropFirst(44)) }
        for (offset,n) in [(4,output.count-8),(40,output.count-44)] {
            var size = UInt32(n).littleEndian
            withUnsafeBytes(of:&size) { output.replaceSubrange(offset..<(offset+4),with:$0) }
        }
        return output
    }
}

// A new capture is created for each listening window. Never record while playing.
final class TalkMic {
    private let engine = AVAudioEngine()
    private var tapped = false
    func start(receive:@escaping ([Float])->Void) throws {
        let node = engine.inputNode
        let format = node.outputFormat(forBus:0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let target = AVAudioFormat(standardFormatWithSampleRate:16000,channels:1),
              let convert = AVAudioConverter(from:format,to:target) else { throw TalkError("找不到可用的麦克风。") }
        node.installTap(onBus:0,bufferSize:1024,format:format) { input,_ in
            let capacity = AVAudioFrameCount(ceil(Double(input.frameLength)*16000/format.sampleRate))+32
            guard let out = AVAudioPCMBuffer(pcmFormat:target,frameCapacity:capacity) else { return }
            var sent = false
            let status = convert.convert(to:out,error:nil) { _,state in
                if sent { state.pointee = .noDataNow; return nil }
                sent = true; state.pointee = .haveData; return input
            }
            if status != .error, let x = out.floatChannelData, out.frameLength > 0 {
                receive(Array(UnsafeBufferPointer(start:x[0],count:Int(out.frameLength))))
            }
        }
        tapped = true
        try engine.start()
    }
    func stop() {
        if tapped { engine.inputNode.removeTap(onBus:0); tapped = false }
        engine.stop()
    }
    deinit { stop() }
}
