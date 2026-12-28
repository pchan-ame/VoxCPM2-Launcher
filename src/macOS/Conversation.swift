import SwiftUI
import AVFoundation

@MainActor final class Conversation: ObservableObject {
    enum Phase: String {
        case paused = "已暂停", loading = "正在准备", listening = "正在聆听", recording = "正在录音"
        case recognizing = "正在识别", waiting = "正在思考", rendering = "正在合成", speaking = "正在朗读", cue = "朗读结束", replay = "正在回放"
    }
    @Published var phase = Phase.paused
    @Published var hint = ""
    @Published var level = [CGFloat](repeating:0,count:32)
    @Published var exchanges = [Exchange]()
    @Published private(set) var profiles = [TalkProfile]()
    @Published private(set) var selected = 0
    @Published var options = TalkOptions()
    let installed = SpeechPack.installed
    private let placeholder = TalkProfile(name:"未配置")
    var profile: TalkProfile { profiles.indices.contains(selected) ? profiles[selected] : placeholder }
    func newProfile() -> TalkProfile {
        if profiles.isEmpty { return TalkProfile() }
        var number = profiles.count + 1
        while profiles.contains(where:{ $0.name == "助手 \(number)" }) { number += 1 }
        return TalkProfile(name:"助手 \(number)")
    }
    var active: Bool { phase != .paused }
    var canInterrupt: Bool { [.waiting,.rendering,.speaking,.cue].contains(phase) }
    private var listener: Listener?, mic: TalkMic?, speaker: TalkSpeaker?, player: AVAudioPlayer?
    private var voice: Voice?, secret = ""
    private var work: Task<Void,Never>?, synthesis: Task<Void,Never>?, playback: Task<Void,Never>?, timer: Task<Void,Never>?
    private var session = UUID(), window = UUID()
    private var lastMeter = Date.distantPast
    private var watchdog: Task<Void,Never>?
    private var phrases = [String](), clips = [Data](), played = 0, finished = false
    private var spoken = SpokenText("")
    private let defaults: UserDefaults
    private var historyKey: String { "talk.history." + profile.id.uuidString }
    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey:"talk.profiles"), let list = try? JSONDecoder().decode([TalkProfile].self,from:data) {
            let index = defaults.integer(forKey:"talk.selected")
            let previous = list.indices.contains(index) ? list[index].id : nil
            // The preview persisted empty drafts as soon as Add was clicked.
            profiles = list.filter { !$0.base.isEmpty || !$0.model.isEmpty }
            selected = profiles.firstIndex { $0.id == previous } ?? 0
        }
        if let data = defaults.data(forKey:"talk.options"), let o = try? JSONDecoder().decode(TalkOptions.self,from:data) { options = o }
        restore()
    }
    func saveOptions() {
        defaults.set(try? JSONEncoder().encode(profiles),forKey:"talk.profiles")
        defaults.set(selected,forKey:"talk.selected")
        defaults.set(try? JSONEncoder().encode(options),forKey:"talk.options")
    }
    func select(_ i:Int) {
        guard profiles.indices.contains(i), selected != i else { return }
        stop(); selected = i; exchanges = []; restore(); saveOptions()
    }
    func configure(_ p:TalkProfile, options o:TalkOptions, key:String?) throws {
        guard p.valid, !p.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw TalkError("请填写名称、有效地址和模型。") }
        if let key { try p.store(key) }
        if let index = profiles.firstIndex(where:{ $0.id == p.id }) {
            let changed = profiles[index].base != p.base || profiles[index].model != p.model
            profiles[index] = p
            select(index)
            if changed { clear() }
        } else {
            stop(); exchanges = []
            profiles.append(p); selected = profiles.count-1
        }
        if options.memory == "本地" && o.memory != "本地" {
            for item in profiles { defaults.removeObject(forKey:"talk.history."+item.id.uuidString) }
        }
        options = o; saveOptions(); persist(); hint = ""
    }
    func removeProfile(_ id:UUID) throws {
        guard let index = profiles.firstIndex(where:{ $0.id == id }) else { return }
        try profiles[index].store("")
        defaults.removeObject(forKey:"talk.history."+id.uuidString)
        let current = profile.id
        if current == id { stop(); exchanges = [] }
        profiles.remove(at:index)
        selected = profiles.firstIndex { $0.id == current } ?? max(0,min(index,profiles.count-1))
        if current == id && !profiles.isEmpty { restore() }
        saveOptions()
    }
    private func restore() {
        if options.memory == "本地", let d = defaults.data(forKey:historyKey), let items = try? JSONDecoder().decode([Exchange].self,from:d) { exchanges = items }
    }
    private func persist() {
        if options.memory == "本地" { defaults.set(try? JSONEncoder().encode(Array(exchanges.suffix(50))),forKey:historyKey) }
    }
    func clear() { stop(); exchanges = []; defaults.removeObject(forKey:historyKey) }
    func leave() { stop(); if options.memory != "本地" { exchanges = [] } }
    func stop(_ reason:String = "") {
        session = UUID(); closeMic()
        work?.cancel(); synthesis?.cancel(); playback?.cancel()
        work = nil; synthesis = nil; playback = nil
        player?.stop(); player = nil; speaker?.stop(); speaker = nil
        listener = nil; secret = ""; voice = nil
        phrases = []; clips = []; played = 0; finished = false; spoken = SpokenText("")
        phase = .paused; hint = reason
    }
    func interrupt() {
        guard canInterrupt else { return }
        let previous = voice
        stop(); begin(previous)
    }
    #if DIALOGUE_TEST
    var simulatedInput: [Float]?
    var silentOutput = false
    #endif
    func begin(_ selectedVoice:Voice?) {
        guard !active else { return }
        guard installed else { hint = "内置识别模型缺失，请重新安装应用。"; return }
        guard profile.valid else { hint = "请先配置 AI。"; return }
        guard options.voice == nil || selectedVoice != nil else { hint = "所选声线已移除，请重新选择。"; return }
        saveOptions(); hint = ""; phase = .loading; voice = selectedVoice
        let token = session, o = options
        work = Task {
            do {
                guard session == token else { return }
                #if DIALOGUE_TEST
                secret = "integration-test"
                #else
                secret = try profile.key()
                guard await AVCaptureDevice.requestAccess(for:.audio) else { throw TalkError("请在系统设置 › 隐私与安全性 › 麦克风中允许 VoxCPM2。") }
                guard session == token else { return }
                #endif
                speaker = try TalkSpeaker(options:o,voice:selectedVoice)
                let model = try await Task.detached(priority:.userInitiated) { try Listener(SpeechPack.folder,threshold:o.threshold,gap:o.gap,maximum:o.maximum) }.value
                guard session == token else { return }
                listener = model; listen()
            } catch { if session == token { stop(error.localizedDescription) } }
        }
    }
    private func closeMic() {
        window = UUID(); timer?.cancel(); timer = nil
        watchdog?.cancel(); watchdog = nil
        mic?.stop(); mic = nil; level = Array(repeating:0,count:32)
    }
    private func listen() {
        closeMic(); listener?.reset()
        let id = window
        phase = .listening
        do {
            #if DIALOGUE_TEST
            if let input = simulatedInput {
                simulatedInput = []
                armTimer(options.idle,"\(options.idle) 秒未听到人声，已暂停。")
                for i in stride(from:0,to:input.count,by:512) where id == window {
                    feed(Array(input[i..<min(i+512,input.count)]))
                }
                return
            }
            #endif
            let input = TalkMic(); mic = input
            try input.start { [weak self] samples in
                DispatchQueue.main.async {
                    guard let self, self.window == id else { return }
                    self.feed(samples)
                }
            }
            lastMeter = Date()
            watchdog = Task {
                while !Task.isCancelled {
                    do { try await Task.sleep(for:.seconds(1)) } catch { return }
                    if Date().timeIntervalSince(lastMeter) > 3 { stop("麦克风输入中断，请检查设备。") ; return }
                }
            }
            armTimer(options.idle,"\(options.idle) 秒未听到人声，已暂停。")
        } catch { stop(error.localizedDescription) }
    }
    private func armTimer(_ seconds:Int, _ reason:String) {
        timer?.cancel()
        timer = Task {
            do { try await Task.sleep(for:.seconds(seconds)); stop(reason) } catch {}
        }
    }
    private func feed(_ samples:[Float]) {
        guard let listener else { return }
        if Date().timeIntervalSince(lastMeter) > 0.045 {
            lastMeter = Date(); level.removeFirst()
            level.append(min(1,CGFloat(samples.reduce(Float.zero) { max($0,abs($1)) })*5))
        }
        listener.feed(samples) { event in
            switch event {
            case .speech:
                phase = .recording; hint = ""; armTimer(options.maximum+3,"麦克风输入中断，请重新开始。")
            case .end(let samples):
                closeMic(); phase = .recognizing
                let token = session
                work = Task {
                    do {
                        let text = try await Task.detached(priority:.userInitiated) { try listener.text(samples) }.value
                        guard session == token else { return }
                        if text.isEmpty { hint = "没听清，请再说一次。"; listen(); return }
                        try await ask(text,token:token)
                    } catch { if session == token { stop(error.localizedDescription) } }
                }
            }
        }
    }
    private func ask(_ text:String, token:UUID) async throws {
        phase = .waiting; spoken = SpokenText(options.substitutions)
        let history = options.memory == "关闭" ? [] : exchanges
        exchanges.append(Exchange(question:text))
        if exchanges.count > 50 { exchanges.removeFirst() }
        let index = exchanges.count-1
        try await TalkService.reply(profile,key:secret,history:history,question:text) { [self] piece in
            guard session == token else { throw CancellationError() }
            exchanges[index].reply += piece
            phrases += spoken.append(piece)
            pump()
        }
        guard session == token else { return }
        phrases += spoken.append("",final:true); finished = true; pump()
    }
    // Allow one clip ahead of playback, independent of incoming network chunks.
    private func pump() {
        let token = session
        if synthesis == nil, !phrases.isEmpty, clips.count-played < 2, let speaker {
            let text = phrases.removeFirst()
            if playback == nil { phase = .rendering }
            synthesis = Task {
                do {
                    try Task.checkCancellation()
                    let audio = try await speaker.synth(text)
                    guard token == session else { return }
                    synthesis = nil; clips.append(audio); pump()
                } catch { if token == session { stop(error.localizedDescription) } }
            }
        }
        guard playback == nil else { return }
        if played < clips.count {
            let clip = clips[played]
            phase = .speaking
            playback = Task {
                do {
                    try await play(clip); guard token == session else { return }
                    playback = nil; played += 1; pump()
                } catch { if token == session { stop(error.localizedDescription) } }
            }
        } else if finished && synthesis == nil && phrases.isEmpty {
            let index = exchanges.count-1
            exchanges[index].complete = true
            exchanges[index].audio = TalkSpeaker.join(clips)
            // Keep recent playback in memory, never encode it in chat history.
            var bytes = 0
            for i in exchanges.indices.reversed() {
                bytes += exchanges[i].audio?.count ?? 0
                if bytes > 96000000 && i != index { exchanges[i].audio = nil }
            }
            persist(); played = 0; finished = false; clips = []; phase = .cue
            playback = Task {
                do {
                    if options.chime {
                        let tone = (0..<4800).map { i -> Float in
                            let t = Double(i)/48000
                            return Float(0.09*sin(2*Double.pi*740*t)*sin(Double.pi*10*t))
                        }
                        try await play(Clip(rate:48000,samples:tone).wav())
                    }
                    try await Task.sleep(for:.milliseconds(180))
                    guard token == session else { return }
                    playback = nil
                    if options.continuous { listen() } else { stop("本轮已结束。") }
                } catch { if token == session { stop(error.localizedDescription) } }
            }
        } else { phase = synthesis == nil ? .waiting : .rendering }
    }
    private func play(_ data:Data) async throws {
        try Task.checkCancellation()
        let p = try AVAudioPlayer(data:data)
        player = p; p.volume = Float(options.volume)
        #if DIALOGUE_TEST
        if silentOutput { p.volume = 0 }
        #endif
        guard p.play() else { throw TalkError("请检查音频输出设备。") }
        while p.isPlaying { try await Task.sleep(for:.milliseconds(35)) }
        try Task.checkCancellation(); player = nil
    }
    func replay(_ audio:Data) {
        stop(); phase = .replay
        let token = session
        playback = Task {
            do { try await play(audio); if session == token { stop() } }
            catch { if session == token { stop(error.localizedDescription) } }
        }
    }
    func save(_ audio:Data) {
        stop()
        let panel = NSSavePanel(); panel.nameFieldStringValue = "语音回复.wav"; panel.allowedContentTypes = [.wav]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try audio.write(to:url,options:.atomic); hint = "已保存到 \(url.lastPathComponent)" }
        catch { hint = error.localizedDescription }
    }
}
