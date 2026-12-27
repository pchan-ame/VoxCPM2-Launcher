import SwiftUI
import AVFoundation

let sampleText = "清晨，第一缕阳光落在窗台上。\n今天，也从一个好故事开始吧。"
let resource = Bundle.main.resourceURL!
let modelID = "VoxCPM2-bf16"
let summary = "VoxCPM2 · BF16 · 48 kHz · MLX\n"
let prefs = UserDefaults.standard
let fm = FileManager.default
let defaultFolder = fm.homeDirectoryForCurrentUser.appendingPathComponent("Music")
let example = resource.appendingPathComponent("Sample.wav")

func clockText(_ time:Double) -> String { String(format:"%02d:%02d",Int(time)/60,Int(time)%60) }
struct Recording: Codable, Identifiable {
    let id = UUID()
    let file:URL?, voice:String, lang:String, excerpt:String?
    var audioData:Data? = nil
    var group:UUID?
    var version:Int?
    // Keep the v1 on-disk schema. Audio bytes never belong in preferences.
    enum CodingKeys:String,CodingKey { case file, voice, lang, excerpt, group, version }
    var isSample:Bool { file == example }
    var title:String { if let v=version {return "版本 \(v) · "+(excerpt ?? voice)};return isSample ? "清晨 · 示例音频" : (excerpt ?? file?.deletingPathExtension().lastPathComponent ?? voice) }
    static let sample = Recording(file:example,voice:"自然声线",lang:"中文",excerpt:nil)
    func bytes() throws -> Data {
        if let data=audioData {return data}
        guard let url=file else {throw CocoaError(.fileReadNoSuchFile)}
        return try Data(contentsOf:url,options:.mappedIfSafe)
    }
}

// The worker emits one mono PCM chunk after the 44-byte WAV header.
func envelope(_ data:Data) -> [Double] {
    guard data.count > 44 else { return [] }
    return data.withUnsafeBytes { bytes in
        let samples=bytes.bindMemory(to:Int16.self).dropFirst(22)
        let step=max(1,samples.count/360)
        var peaks=[Double]()
        for start in stride(from:samples.startIndex,to:samples.endIndex,by:step) {
            var peak=0
            for k in start..<min(start+step,samples.endIndex) {peak=max(peak,abs(Int(samples[k])))}
            peaks.append(Double(peak))
        }
        let top=max(1,peaks.max() ?? 1)
        return peaks.map { pow($0/top,0.60) }
    }
}

final class Studio: ObservableObject {
    @Published var text = ""
    @Published var voices=Voice.load()
    @Published var current:Voice?
    @Published var style=""
    @Published var steps=10
    @Published var cfg=2.0
    @Published var count=1
    @Published var strength=1.0
    var variants:[Recording] {
        guard let group=track.group else {return []}
        return tracks.filter {$0.group==group}.sorted {($0.version ?? 0)<($1.version ?? 0)}
    }
    @Published var creating=false
    @Published var learnError=""
    private var workerError=""
    @Published var pause = prefs.object(forKey:"pause") as? Double ?? 0.4
    @Published var folder = prefs.url(forKey:"folder") ?? defaultFolder
    @Published var log = "VoxCPM2 · BF16 · 48 kHz\nMLX · 本地运行\n"
    @Published var message = ""
    @Published var busy = false
    @Published var cancelling = false
    @Published var started = Date()
    @Published var error = ""
    @Published var tracks: [Recording] = []
    @Published var track = Recording.sample
    @Published var peaks: [Double] = []
    @Published var playing = false
    @Published var elapsed:Double = 0
    @Published var duration:Double = 0
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var worker: Process?
    let python=resource.appendingPathComponent("runtime/bin/python")
    lazy var ready:Bool = {
        let tts=["model-00001.safetensors","model-00002.safetensors","tokenizer.json","config.json"].map {modelID+"/"+$0}
        let speech=["Qwen3-ASR-0.6B-bf16","Qwen3-ForcedAligner-0.6B-bf16"].flatMap {folder in
            ["model.safetensors","config.json","vocab.json"].map {folder+"/"+$0}
        }
        return fm.isExecutableFile(atPath:python.path) && (tts+speech+["processing.py","render.py","adapter.py"]).allSatisfy {fm.fileExists(atPath:resource.appendingPathComponent($0).path)}
    }()
    init() {
        if let data=prefs.data(forKey:"tracks"),let decoded=try? JSONDecoder().decode([Recording].self,from:data) {
            tracks=decoded.filter { $0.file.map { fm.fileExists(atPath:$0.path) } ?? false }
        }
        select(tracks.first ?? .sample)
    }
    @discardableResult func select(_ recording:Recording) -> Bool {
        do {
            let data=try recording.bytes()
            let audio=try AVAudioPlayer(data:data)
            guard audio.duration>0 else {throw CocoaError(.fileReadCorruptFile)}
            stop(); player=audio; track=recording; elapsed=0; duration=audio.duration
            peaks=envelope(data)
            return true
        } catch { self.error="无法打开音频："+error.localizedDescription; return false }
    }
    func stop() { timer?.invalidate(); player?.pause(); playing=false }
    func toggle() {
        guard let p=player else {return}
        if playing { stop(); return }
        if elapsed>=duration { elapsed=0 }
        p.currentTime=elapsed
        guard p.play() else {error="无法开始播放，请检查音频输出设备。"; return}
        playing=true
        timer=Timer.scheduledTimer(withTimeInterval:0.05,repeats:true) { [weak self] t in
            guard let s=self,let a=s.player else {t.invalidate();return}
            s.elapsed=a.isPlaying ? a.currentTime : s.duration
            if !a.isPlaying {s.stop()}
        }
    }
    func seek(_ fraction:Double) {
        elapsed = min(1,max(0,fraction))*duration
        player?.currentTime=elapsed
    }
    func generate() {
        let input=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !input.isEmpty else {return}
        prefs.set(pause,forKey:"pause")
        let name=current?.name ?? "自然声线"
        let excerpt=String(input.prefix(36)).components(separatedBy:.newlines).joined(separator:" ")
        let total=count,group=UUID(),voice=current
        let settings:[String:Any]=["text":input,"pause":pause,"style":style,"steps":steps,"cfg":cfg,"variants":total,"strength":strength]
        launch({
            var job=settings
            if let v=voice {
                job["features"]=v.features.base64EncodedString();job["transcript"]=v.transcript
                job["prompt"]=v.prompt?.base64EncodedString();job["adapter"]=v.adapter?.base64EncodedString()
            }
            return job
        }) { data in
            var pos=0,items=[Recording]()
            for i in 1...total {
                guard data.count-pos>=8 else {self.fail("版本数据不完整");return}
                let n=UInt64(littleEndian:data.withUnsafeBytes {$0.loadUnaligned(fromByteOffset:pos,as:UInt64.self)})
                pos+=8
                guard n>44,n<=UInt64(data.count-pos),data[pos..<pos+4].elementsEqual("RIFF".utf8) else {self.fail("音频数据不完整");return}
                let wav=data.subdata(in:pos..<pos+Int(n));pos+=Int(n)
                items.append(Recording(file:nil,voice:name,lang:"自动识别",excerpt:excerpt,audioData:wav,group:group,version:total>1 ? i:nil))
            }
            guard pos==data.count,let first=items.first,self.select(first) else {self.fail("音频解析失败");return}
            self.tracks.insert(contentsOf:items,at:0);self.add("已生成 · 仅在内存中，退出后清除")
        }
    }
    func analyze(_ takes:[Take],denoise:Bool,done:@escaping([Analysis])->Void) {
        launch({["task":"analyze","clips":takes.map(\.job),"denoise":denoise]}) { data in
            guard let results=try? JSONDecoder().decode([Analysis].self,from:data),results.count==takes.count else {self.fail("转录结果不完整");return}
            done(results)
        }
    }
    func learn(_ takes:[Take],name:String,method:Method,denoise:Bool,rounds:Int,persist:Bool) {
        let title=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty else {learnError="请填写声线名称";return}
        if voices.contains(where:{$0.name==title}) {learnError="这个名称已存在，请换个名称。";return}
        guard !takes.isEmpty else {learnError="请先选择录音";return}
        launch({["task":"profile","clips":takes.map(\.job),"mode":method.key,"denoise":denoise,"rounds":rounds]}) {data in
            guard let r=try? JSONDecoder().decode(Learned.self,from:data),!r.features.isEmpty,r.features.count%1024==0,method != .deep || r.adapter != nil else {self.fail("未能提取有效声线。");return}
            var voice=Voice(id:UUID(),name:title,transcript:r.transcript,features:r.features,seconds:takes.reduce(0){$0+$1.clip.seconds},persistent:false,prompt:r.prompt,adapter:r.adapter,used:r.used,method:method.rawValue)
            do {
                if persist {voice=try voice.stored()}
                self.voices.insert(voice,at:0);self.current=voice;self.strength=1;self.creating=false
            } catch {self.learnError="档案保存失败："+error.localizedDescription}
        }
    }
    func keep(_ voice:Voice) {
        do {
            let v=try voice.stored()
            voices=voices.map {$0.id==v.id ? v:$0}
            if current?.id==v.id {current=v}
        } catch {self.error=error.localizedDescription}
    }
    func remove(_ voice:Voice) {
        do {
            if voice.persistent {try fm.removeItem(at:voice.url)}
            voices.removeAll {$0.id==voice.id}
            if current?.id==voice.id {current=nil}
        } catch {self.error=error.localizedDescription}
    }
    func fail(_ message:String) {
        if creating {learnError=message} else {error=message}
        add(message)
    }
    private func launch(_ makeJob:@escaping()->[String:Any],done:@escaping(Data)->Void) {
        guard !busy else {return}
        guard ready else {fail("应用内的模型或运行环境不完整。");return}
        stop();error="";learnError="";workerError="";log=summary
        do {
            let process=Process(),stdin=Pipe(),console=Pipe(),audioPipe=Pipe()
            process.executableURL=python; process.currentDirectoryURL=resource
            process.arguments=["-IBu",resource.appendingPathComponent("render.py").path]
            process.standardInput=stdin; process.standardOutput=audioPipe; process.standardError=console
            process.environment=["HOME":NSHomeDirectory(),"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","LANG":"en_US.UTF-8","TMPDIR":NSTemporaryDirectory()]
            _=fcntl(stdin.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
            try process.run()
            started=Date(); busy=true; message="正在启动"; worker=process
            DispatchQueue.global(qos:.userInitiated).async {
                autoreleasepool {
                    if let payload=try? JSONSerialization.data(withJSONObject:makeJob()),process.isRunning {
                        try? stdin.fileHandleForWriting.write(contentsOf:payload)
                    }
                }
                try? stdin.fileHandleForWriting.close()
                let logGroup=DispatchGroup(); logGroup.enter()
                DispatchQueue.global(qos:.utility).async {
                    var buffer=Data()
                    while true {
                        let data=console.fileHandleForReading.availableData
                        if data.isEmpty { break }
                        buffer.append(data)
                        while let idx=buffer.firstIndex(of:10) {
                            let line=String(decoding:buffer[..<idx],as:UTF8.self)
                            buffer.removeSubrange(...idx)
                            DispatchQueue.main.async {self.add(line)}
                        }
                    }
                    if !buffer.isEmpty {
                        let line=String(decoding:buffer,as:UTF8.self)
                        DispatchQueue.main.async {self.add(line)}
                    }
                    logGroup.leave()
                }
                let audioData=audioPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                logGroup.wait()
                DispatchQueue.main.async {
                    defer { self.clean() }
                    if self.cancelling {self.add("已取消");return}
                    guard process.terminationStatus==0 else {
                        self.fail(self.workerError.isEmpty ? "任务失败，请查看运行日志。" : self.workerError);return
                    }
                    done(audioData)
                }
            }
        } catch { clean(); fail("启动失败："+error.localizedDescription) }
    }
    private func add(_ line:String) {
        if line.hasPrefix(">> ") && !cancelling {message=String(line.dropFirst(3))}
        if line.hasPrefix("ERROR: ") {workerError=String(line.dropFirst(7))}
        log=String((log+line+"\n").suffix(16000))
    }
    private func clean() {
        worker=nil; busy=false; cancelling=false; message=""
    }

    func saveCurrent() {
        let item=track
        let panel=NSSavePanel()
        panel.canCreateDirectories=true; panel.directoryURL=folder
        let date=DateFormatter(); date.dateFormat="yyyyMMdd-HHmmss"
        panel.nameFieldStringValue=item.isSample ? "清晨.wav" : "\(item.voice) · \(date.string(from:Date())).wav"
        panel.allowedContentTypes=[.wav]
        guard panel.runModal() == .OK, let url=panel.url else { return }
        save(item,to:url)
    }
    func save(_ item:Recording,to url:URL) {
        do {
            try item.bytes().write(to:url,options:.atomic)
            folder=url.deletingLastPathComponent(); prefs.set(folder,forKey:"folder")
            let saved=Recording(file:url,voice:item.voice,lang:item.lang,excerpt:item.excerpt ?? item.title,group:item.group,version:item.version)
            tracks.removeAll { $0.file == url || $0.id == item.id }
            tracks.insert(saved,at:0)
            if track.id == item.id { track=saved }
            let recent=tracks.filter { $0.file != nil }.prefix(30)
            prefs.set(try JSONEncoder().encode(Array(recent)),forKey:"tracks")
            add("已保存："+url.path)
        } catch { self.error="保存失败："+error.localizedDescription }
    }
    func cancel() {
        guard busy else {return}
        cancelling=true; message="正在取消"
        if let p=worker,p.isRunning { p.terminate() }
    }
    func quit() {
        stop()
        cancel(); if let p=worker,p.isRunning {kill(p.processIdentifier,SIGKILL)}
        clean()
    }
}
