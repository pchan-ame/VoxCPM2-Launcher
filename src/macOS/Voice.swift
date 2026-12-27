import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

struct Voice:Identifiable,Codable {
    let id:UUID
    let name:String
    let transcript:String
    let features:Data
    let seconds:Double
    var persistent:Bool
    var prompt:Data?
    var adapter:Data?
    var used:Int?
    var method:String?
    static let directory=fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier!).appendingPathComponent("Voices")
    var url:URL {Self.directory.appendingPathComponent(id.uuidString+".voice")}
    func stored() throws -> Voice {
        var copy=self;copy.persistent=true
        try fm.createDirectory(at:Self.directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try PropertyListEncoder().encode(copy).write(to:url,options:.atomic)
        return copy
    }
    static func load() -> [Voice] {
        let files=(try? fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)) ?? []
        return files.compactMap { file -> Voice? in
            guard file.pathExtension=="voice", let v=try? PropertyListDecoder().decode(Voice.self,from:Data(contentsOf:file)),v.url.lastPathComponent==file.lastPathComponent,v.persistent,!v.features.isEmpty else {return nil}
            return v
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

struct Clip {
    let rate:Int
    let samples:[Float]
    var seconds:Double { Double(samples.count)/Double(rate) }
    var base64:String {samples.withUnsafeBytes {Data($0).base64EncodedString()}}
    func wav() -> Data {
        var data=Data("RIFF".utf8)
        func put<T:FixedWidthInteger>(_ x:T){var n=x.littleEndian;withUnsafeBytes(of:&n){data.append(contentsOf:$0)}}
        put(UInt32(samples.count*2+36));data.append(Data("WAVEfmt ".utf8));put(UInt32(16));put(UInt16(1));put(UInt16(1))
        put(UInt32(rate));put(UInt32(rate*2));put(UInt16(2));put(UInt16(16));data.append(Data("data".utf8));put(UInt32(samples.count*2))
        let pcm=samples.map { Int16(min(1,max(-1,$0))*32767) }
        pcm.withUnsafeBytes {data.append(contentsOf:$0)};return data
    }

}

final class Capture:ObservableObject {
    @Published var recording=false
    @Published var pending=false
    @Published var notice=""
    @Published var seconds=0.0
    @Published var level=0.0
    @Published var listening=false
    private var engine:AVAudioEngine?
    private var samples=[Float]()
    private var rate=48000
    private var player:AVAudioPlayer?
    private var timer:Timer?
    var onRecorded:((Clip)->Void)?
    func record() {
        endPreview();pending=true;notice=""
        AVCaptureDevice.requestAccess(for:.audio) { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self,self.pending else {return};self.pending=false
                guard allowed else {self.notice="请在「系统设置 → 隐私与安全性 → 麦克风」中允许 VoxCPM2 录音。";return}
                self.start()
            }
        }
    }
    private func start() {
        let device=AVAudioEngine(),node=device.inputNode,fmt=node.outputFormat(forBus:0)
        guard fmt.sampleRate>=8000,fmt.channelCount>0 else {notice="没有可用的麦克风。";return}
        rate=Int(fmt.sampleRate);samples=[];samples.reserveCapacity(rate*30)
        node.installTap(onBus:0,bufferSize:2048,format:nil) { [weak self,weak device] buf,_ in
            guard let ptr=buf.floatChannelData?[0] else {return}
            let block=Array(UnsafeBufferPointer(start:ptr,count:Int(buf.frameLength)))
            DispatchQueue.main.async {
                guard let self,self.recording,self.engine === device else {return}
                self.samples.append(contentsOf:block.prefix(self.rate*30-self.samples.count))
                self.seconds=Double(self.samples.count)/Double(self.rate)
                self.level=min(1,Double(block.map {abs($0)}.max() ?? 0)*4)
                if self.samples.count>=self.rate*30 {self.finish()}
            }
        }
        do {try device.start();engine=device;recording=true;seconds=0}
        catch {node.removeTap(onBus:0);notice="无法录音："+error.localizedDescription}
    }
    func finish() {
        guard recording else {return}
        recording=false;engine?.inputNode.removeTap(onBus:0);engine?.stop();engine=nil
        if !samples.isEmpty {onRecorded?(Clip(rate:rate,samples:samples))}; samples=[]
    }
    func preview(_ clip:Clip,from offset:Double=0) {
        endPreview()
        player=try? AVAudioPlayer(data:clip.wav());player?.currentTime=offset;listening=player?.play() ?? false
        timer=Timer.scheduledTimer(withTimeInterval:0.15,repeats:true) { [weak self] timer in
            if self?.player?.isPlaying != true {self?.endPreview();timer.invalidate()}
        }
    }
    func endPreview(){timer?.invalidate();player?.stop();player=nil;listening=false}
    func close(){pending=false;onRecorded=nil;finish();endPreview()}
}
