import Foundation
import AVFoundation
import Darwin

let help = """
用法：voxcpm2 文本 [语气] [质量] [--voice 声线] [--save 输出.wav]
      voxcpm2 --file 稿件.txt [语气] [质量] [--voice 声线] [--save 输出.wav]
      voxcpm2 --list-voices

默认自动识别语言，合成后在内存中播放。--save 只导出 WAV，不覆盖已有文件。
语气：默认自然语气，可直接写在正文后，也可用 --style "温柔"。
质量：--fast 快速、--standard 标准（默认）、--high 或 -high 高质量、
      --extreme 极致、--long 长文本。每次只能选一个档位。
--pause 设置换行停顿秒数（0–2，默认 0.4）。
--file 读取 UTF-8 文本，传入 - 可从标准输入读取。
--voice 可指定已保存的声线名称或 UUID。不指定时使用自然声线。
"""
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("voxcpm2: \(message)\n".utf8))
    exit(1)
}
let fm = FileManager.default
func run() throws {
    var args = CommandLine.arguments.dropFirst().makeIterator()
    var options = [String:String](), words = [String]()
    var quality: SpeechQuality?
    func choose(_ preset: SpeechQuality) {
        guard quality == nil else { fail("每次只能选择一个质量档位") }
        quality = preset
    }
    let flags = SpeechQuality.presets.flatMap { preset in
        let names = preset.flag == "--high" ? [preset.flag, "-high"] : [preset.flag]
        return names.map { ($0, preset) }
    }
    var list = false, literal = false
    while let arg = args.next() {
        if !literal && arg == "--" { literal = true; continue }
        if !literal && arg.hasPrefix("-") {
            if let flag = flags.first(where: { $0.0 == arg }) {
                choose(flag.1)
                continue
            }
            switch arg {
            case "-h", "--help": print(help); return
            case "--list-voices": list = true
            case "--voice", "--save", "--file", "--style", "--pause":
                guard options[arg] == nil, let value = args.next(), !value.isEmpty,
                      !value.hasPrefix("--"), value != "-high" else { fail("\(arg) 需要一个参数，且只能指定一次") }
                options[arg] = value
            default: fail("未知选项 \(arg)，请查看 --help")
            }
        } else {
            words.append(arg)
        }
    }
    if list {
        guard words.isEmpty, options.isEmpty, quality == nil else { fail("请单独使用 --list-voices") }
        let voices = Voice.load()
        if voices.isEmpty { print("暂无已保存的声线，请在应用中学习并保存声音。") }
        for v in voices { print("\(v.name)\t\(v.id.uuidString)") }
        return
    }
    let inputFile = options["--file"]
    var text: String? = inputFile == nil && !words.isEmpty ? words.removeFirst() : nil
    guard words.count <= 1, words.isEmpty || options["--style"] == nil else {
        fail("请给正文加引号，语气只需指定一次")
    }
    var style = words.first ?? options["--style"] ?? ""
    // Shells concatenate a quoted style and an adjacent flag: "温柔"--standard.
    if !literal, let flag = flags.first(where: { style.hasSuffix($0.0) }) {
        choose(flag.1)
        style.removeLast(flag.0.count)
    }
    let preset = quality ?? .standard
    guard let pause = Double(options["--pause"] ?? "0.4"), (0.0...2.0).contains(pause) else {
        fail("--pause 需要 0 到 2 之间的秒数")
    }
    if let file = inputFile {
        let data = file == "-" ? FileHandle.standardInput.readDataToEndOfFile() : try Data(contentsOf: URL(fileURLWithPath: file))
        guard let value = String(data: data, encoding: .utf8) else { fail("请使用 UTF-8 文本文件") }
        text = value
    }
    guard let input = text?.trimmingCharacters(in: .whitespacesAndNewlines), !input.isEmpty else { fail(help) }
    let output = options["--save"].map { URL(fileURLWithPath: $0) }
    if let url = output {
        guard url.pathExtension.lowercased() == "wav" else { fail("请指定 .wav 文件名") }
        guard !fm.fileExists(atPath: url.path) else { fail("文件已存在：\(url.path)") }
        guard fm.isWritableFile(atPath: url.deletingLastPathComponent().path) else { fail("输出目录不存在或不可写") }
    }
    var job: [String:Any] = ["text": input, "pause": pause, "style": style,
                             "steps": preset.steps, "cfg": preset.cfg]
    if let name = options["--voice"] {
        let matches = Voice.load().filter { $0.name == name || $0.id == UUID(uuidString: name) }
        guard let voice = matches.first else { fail("找不到该声线，请用 --list-voices 查看已保存的声线") }
        guard matches.count == 1 else { fail("声线重名，请用 --list-voices 查看 UUID 后指定") }
        voice.apply(to: &job)
    }
    let bundled = Bundle.main.executableURL!.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    let res = fm.fileExists(atPath: bundled.appendingPathComponent("render.py").path) && bundled.deletingLastPathComponent().lastPathComponent == "Contents" ? bundled : URL(fileURLWithPath: "/Applications/VoxCPM2.app/Contents/Resources")
    let process = Process(), stdinPipe = Pipe(), audio = Pipe()
    process.executableURL = res.appendingPathComponent("runtime/bin/python")
    guard fm.isExecutableFile(atPath: process.executableURL!.path) else { fail("请先将 VoxCPM2.app 安装到应用程序目录") }
    process.arguments = ["-IBu", res.appendingPathComponent("render.py").path]
    process.standardInput = stdinPipe
    process.standardOutput = audio
    let payload = try JSONSerialization.data(withJSONObject: job)
    try process.run()
    let writer = stdinPipe.fileHandleForWriting
    _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
    do { try writer.write(contentsOf: payload); try writer.close() }
    catch { try? writer.close(); process.waitUntilExit(); throw error }
    let wav = audio.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0, wav.count > 44, wav.starts(with: "RIFF".utf8) else { fail("语音合成失败") }
    if let url = output {
        try wav.write(to: url, options: .withoutOverwriting)
        print(url.path)
    } else {
        let player = try AVAudioPlayer(data: wav)
        guard player.play() else { fail("无法播放，请检查音频输出设备") }
        while player.isPlaying { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05)) }
    }
}
do { try run() } catch { fail(error.localizedDescription) }
