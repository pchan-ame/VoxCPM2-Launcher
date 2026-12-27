import AVFoundation
import Foundation

enum Method:String,CaseIterable {
    case quick="快速学习", fine="高保真",deep="深度学习 · LoRA"
    var key:String {self == .quick ? "quick":self == .fine ? "fine":"deep"}
    var hint:String {
        switch self {
        case .quick:return "取评分最高的一段，也可以手动指定。建议 10–20 秒。"
        case .fine:return "建议录制 1–3 分钟。自动选取最多三段，首选段用于模仿语调。"
        case .deep:return "训练所有勾选片段。建议 10–30 分钟，至少两段，需逐段核对原文。"
        }
    }
}
struct Timing:Decodable {let text:String;let start:Double;let end:Double}
struct Analysis:Decodable {let text:String;let words:[Timing]}
struct Take:Identifiable {
    let id=UUID()
    let title:String,clip:Clip,score:Int,notes:String,valid:Bool,metrics:String
    var included:Bool
    var text=""
    var recognized:Analysis?
    var aligned:Bool {recognized?.text==text && !(recognized?.words.isEmpty ?? true)}
    init(_ clip:Clip,_ title:String) {
        self.clip=clip;self.title=title
        let window=max(1,clip.rate/50)
        var levels=[Double](),clipped=0,peak:Float=0
        for i in stride(from:0,to:clip.samples.count,by:window) {
            var energy:Float=0
            for x in clip.samples[i..<min(i+window,clip.samples.count)] {
                if abs(x)>=0.999 {clipped+=1};peak=max(peak,abs(x));energy+=x*x
            }
            levels.append(10*log10(max(1e-10,Double(energy)/Double(window))))
        }
        levels.sort()
        let floor=levels[levels.count/10],speech=levels[levels.count*9/10]
        let quiet=Double(levels.filter{$0<max(-55,speech-30)}.count)/Double(levels.count)
        let distortion=Double(clipped)/Double(clip.samples.count)
        var problems=[String](),points=100
        if clip.seconds<2 || Double(levels.count)*(1-quiet)<40 {problems.append("有效录音太短");points-=70}
        if peak<0.002 || speech < -55 {problems.append("接近静音");points-=80}
        else if speech < -36 {problems.append("音量偏低");points-=15}
        if distortion>0.0002 {problems.append("有削波，降低增益重录");points-=35}
        if quiet>0.5 {problems.append("停顿过长");points-=22}
        if floor > -40 && speech-floor < 18 {problems.append("疑似底噪，建议试听");points-=20}
        if clip.seconds<6 {points-=10}
        score=max(0,points);notes=problems.isEmpty ? "可用":problems.joined(separator:" · ")
        valid=clip.seconds>=2 && peak>=0.002 && speech >= -55 && score>15 && distortion<0.015
        included=valid && score>=60
        metrics=String(format:"峰值 %.0f dBFS  ·  估计底噪 %.0f dBFS  ·  静音 %.0f%%  ·  削波 %.2f%%",20*log10(max(Double(peak),0.00001)),floor,quiet*100,distortion*100)
    }
    var job:[String:Any] {
        var data:[String:Any]=["pcm":clip.base64,"rate":clip.rate,"text":text]
        if aligned,let first=recognized?.words.first,let last=recognized?.words.last {data["bounds"]=[first.start,last.end]}
        return data
    }
}
extension Clip {
    static func readAll(_ url:URL) throws -> [Take] {
        let file=try AVAudioFile(forReading:url,commonFormat:.pcmFormatFloat32,interleaved:false)
        let fmt=file.processingFormat,r=Int(fmt.sampleRate)
        guard r>=8000,r<=384000,file.length>0,file.length<=Int64(1800*r),fmt.channelCount>0 else {throw CocoaError(.fileReadUnsupportedScheme)}
        var takes=[Take]()
        while file.framePosition<file.length {
            let start=file.framePosition
            let count=AVAudioFrameCount(min(file.length-start,Int64(r*30)))
            guard let buf=AVAudioPCMBuffer(pcmFormat:fmt,frameCapacity:count) else {throw CocoaError(.fileReadCorruptFile)}
            try file.read(into:buf,frameCount:count)
            guard let input=buf.floatChannelData,buf.frameLength>0 else {break}
            let n=Int(fmt.channelCount);var x=[Float](repeating:0,count:Int(buf.frameLength))
            for c in 0..<n {for i in x.indices {x[i]+=input[c][i]/Float(n)}}
            guard x.allSatisfy({$0.isFinite}) else {throw CocoaError(.fileReadCorruptFile)}
            if start+Int64(x.count)<file.length && x.count>=r*29 {
                var cut=r*22,minimum=Float.infinity
                for i in stride(from:16*r,to:27*r,by:r/20) {
                    let e=x[i-r/16..<i+r/16].reduce(Float(0)){$0+abs($1)}
                    if e<minimum {minimum=e;cut=i}
                }
                file.framePosition=start+Int64(cut);x.removeLast(x.count-cut)
            }
            if x.count>=r*2 || takes.isEmpty {takes.append(Take(Clip(rate:r,samples:x),url.deletingPathExtension().lastPathComponent+" · "+clockText(Double(start)/Double(r))))}
        }
        return takes
    }
}
struct Learned:Decodable {
    let features:Data,prompt:Data,transcript:String,adapter:Data?,initial:Double?,best:Double?,used:Int
}
