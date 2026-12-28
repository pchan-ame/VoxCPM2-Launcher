import Foundation
import AVFoundation
import SystemConfiguration
@main struct DialogueTests {
    @MainActor static func main() async throws {
        var test = TalkProfile()
        let local = (SCDynamicStoreCopyLocalHostName(nil) as String?)!
        test.base = "http://" + local.uppercased() + ".local.:8000/api/v1/chat/completions/"
        precondition(test.endpoint?.absoluteString == "http://127.0.0.1:8000/api/v1/chat/completions")
        for host in ["localhost","127.0.0.1","[::1]"] {
            test.base = "http://" + host + ":8000/v1"
            precondition(test.endpoint != nil)
        }
        for url in ["http://other-" + local + ".local/v1","http://example.org","https://user@host/v1","https://host/v1?key=test"] {
            test.base = url; precondition(test.endpoint == nil)
        }
        test.base = CommandLine.arguments[2] + "/chat/completions"
        let models = try await TalkService.models(test,key:"catalog-test")
        precondition(models.map(\.id) == ["a","b"] && models[0].efforts == ["low","xhigh"] && models[0].preferred == "low" && models[1].efforts == [])
        let legacy = try JSONDecoder().decode(TalkProfile.self,from:JSONEncoder().encode(test))
        precondition(legacy.effort == nil)
        var parser = SpokenText("AI=人工智能")
        precondition(parser.append("<thi").isEmpty)
        precondition(parser.append("nk>不朗读。</think>AI 很好。```py\nprint(1)\n```") == ["人工智能 很好。"])
        precondition(parser.append("**温度**25°C，概率30%。") == ["温度二十五摄氏度，概率百分之三十。"])
        var sample = [Float]()
        let samples = URL(fileURLWithPath:CommandLine.arguments[1])
        precondition(SpeechPack.installed && SpeechPack.folder.path.hasPrefix(Bundle.main.bundlePath + "/Contents/Resources/"))
        let engine = try Listener(SpeechPack.folder,threshold:0.5,gap:2,maximum:120)
        func check(_ audio:[Float], expected:Int) throws {
            engine.reset(); var events = 0, starts = 0
            for i in stride(from:0,to:audio.count,by:512) {
                var segment: [Float]?
                engine.feed(Array(audio[i..<min(i+512,audio.count)])) { event in
                    switch event { case .speech: starts += 1; case .end(let pcm): segment = pcm }
                }
                if let segment {
                    events += 1
                    let text = try engine.text(segment)
                    print("end @",Double(i)/16000,text)
                    precondition(!text.isEmpty)
                }
            }
            precondition(events == expected && starts == expected,"\(events) ends, \(starts) starts")
        }
        let silence = [Float](repeating:0,count:48000)
        try check(Array(repeating:silence,count:7).flatMap{$0},expected:0)
        for lang in ["zh","en","ja","ko","yue"] {
            let file = try AVAudioFile(forReading:samples.appendingPathComponent(lang+".wav"))
            let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(file.length))!
            try file.read(into:buffer)
            precondition(file.processingFormat.sampleRate == 16000)
            let audio = Array(UnsafeBufferPointer(start:buffer.floatChannelData![0],count:Int(buffer.frameLength)))
            if lang == "zh" { sample = silence + audio + silence }
            try check(silence + audio + silence,expected:1)
        }

        let suite = UUID().uuidString, defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let t = Conversation(defaults:defaults)
        var first = t.newProfile()
        first.base = CommandLine.arguments[2]; first.model = "local-test"
        try t.configure(first,options:t.options,key:nil)
        var draft = t.newProfile()
        precondition(t.profiles.count == 1 && t.profile.id == first.id && Conversation(defaults:defaults).profiles.count == 1)
        draft.base = first.base; draft.model = "second"
        try t.configure(draft,options:t.options,key:nil)
        precondition(t.profiles.count == 2 && t.profile.id == draft.id)
        t.select(0); try t.removeProfile(draft.id)
        precondition(t.profile.id == first.id && Conversation(defaults:defaults).profiles.count == 1)
        try t.removeProfile(first.id)
        precondition(t.profiles.isEmpty && !t.profile.valid && Conversation(defaults:defaults).profiles.isEmpty)
        try t.configure(first,options:t.options,key:nil)
        var plain = t.profile
        plain.streaming = false; plain.effort = "xhigh"
        plain.selectModel("different")
        precondition(plain.effort == nil)
        plain.effort = "xhigh"; plain.selectModel("  different ")
        precondition(plain.effort == "xhigh")
        for route in ["bad","abort","limit","plain"] {
            plain.base = t.profile.base.replacingOccurrences(of:"/v1",with:"/"+route)
            var reply = ""
            do {
                try await TalkService.reply(plain,key:"",history:[],question:"test") { reply += $0 }
                precondition(route == "plain" && reply == "plain")
            } catch { precondition(error.localizedDescription.contains(route == "bad" ? "401" : route == "limit" ? "回复上限" : "中断")) }
        }
        t.simulatedInput = sample; t.silentOutput = true
        t.begin(nil)
        let start = Date()
        var previous = "", round = 0
        while Date().timeIntervalSince(start) < 90 {
            if t.phase.rawValue != previous {
                previous = t.phase.rawValue; print(Date(),previous,t.hint); fflush(stdout)
            }
            if t.phase == .paused { break }
            if t.phase == .cue && round == 0 { round = 1; t.simulatedInput = sample }
            try await Task.sleep(for:.milliseconds(25))
        }
        guard t.exchanges.count == 2, t.hint.contains("20 秒"), t.exchanges.allSatisfy({ $0.complete && ($0.audio?.count ?? 0)>44 }) else { throw TalkError("loop failed: \(t.hint)") }
        for item in t.exchanges {
            let player = try AVAudioPlayer(data:item.audio!)
            precondition(player.format.sampleRate == 48000 && player.duration > 0)
            print(item.question,item.reply,player.duration)
        }
        t.simulatedInput = sample; t.begin(nil)
        for _ in 0..<1200 {
            if t.phase == .speaking { t.interrupt(); break }
            try await Task.sleep(for:.milliseconds(25))
        }
        try await Task.sleep(for:.seconds(2))
        precondition(t.phase == .listening && t.exchanges.last?.complete == false)
        t.stop(); try await Task.sleep(for:.seconds(1)); precondition(!t.active)
        t.leave();precondition(t.exchanges.isEmpty)
        let stored = Exchange(question:"Test",reply:"Answer",complete:true,audio:Data("private audio".utf8))
        t.exchanges = [stored]
        var opts = t.options; opts.memory = "本地"
        try t.configure(t.profile,options:opts,key:nil)
        let restored = Conversation(defaults:defaults)
        precondition(restored.exchanges.first?.reply == "Answer" && restored.exchanges.first?.audio == nil)
        restored.clear();precondition(Conversation(defaults:defaults).exchanges.isEmpty)
        print("Conversation tests passed")
    }
}
