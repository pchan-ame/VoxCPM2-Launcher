import AppKit
import AVFoundation
import SwiftUI

final class Delegate:NSObject,NSApplicationDelegate {
    var state:Studio?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    func applicationWillTerminate(_ notification:Notification){state?.quit()}
}
@main struct VoxApp:App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var studio=Studio()
    var body:some Scene {
        Window("VoxCPM2",id:"studio") {
            Content(s:studio).onAppear {
                delegate.state=studio
                NSApp.activate(ignoringOtherApps:true)
                #if DEBUG
                DispatchQueue.main.asyncAfter(deadline:.now()+1.0) { check(studio) }
                #endif
            }
        }.windowStyle(.hiddenTitleBar).defaultSize(width:944,height:660).windowResizability(.contentMinSize)
    }
}
#if DEBUG
func check(_ studio:Studio) {
    guard let view=NSApp.windows.first(where:{$0.title=="VoxCPM2"})?.contentView ?? NSApp.keyWindow?.contentView else {exit(2)}
    func snap(_ name:String,_ target:NSView?=nil) {
        let view=target ?? view
        if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
            view.cacheDisplay(in:view.bounds,to:bitmap)
            try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent(name+".png"))
        }
    }
    guard studio.text.isEmpty, studio.current==nil else {exit(8)}
    if CommandLine.arguments.contains("--dialogue") { snap("DialoguePreview"); if let sheet = view.window?.attachedSheet?.contentView {snap("DialogueSettings",sheet)};exit(0) }
    snap("Preview")
    if !CommandLine.arguments.contains("--test") {
        studio.creating=true
        DispatchQueue.main.asyncAfter(deadline:.now()+1.0) {
            guard let sheet=view.window?.attachedSheet?.contentView else {exit(12)}
            snap("Learn",sheet);exit(0)
        }
        return
    }
    // Export tests use a temporary folder, never the user’s Music folder.
    let destination=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    studio.text=sampleText
    studio.folder=destination
    let original=prefs.data(forKey:"tracks")
    studio.generate()
    DispatchQueue.main.asyncAfter(deadline:.now()+0.45) {snap("Running");studio.cancel()}
    var phase=0,segments=[Take]()
    _=Timer.scheduledTimer(withTimeInterval:0.25,repeats:true) { timer in
        if studio.busy {return}
        print(studio.log,studio.error)
        if !studio.error.isEmpty || !studio.learnError.isEmpty {print(studio.learnError);exit(1)}
        if phase==0 {
            guard studio.log.contains("已取消") else {exit(3)}
            phase=1
            let clip=try! Clip.readAll(example)[0].clip
            let preview=try! AVAudioPlayer(data:clip.wav());guard preview.duration>1 else {exit(9)}
            let source=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
            try! Clip(rate:clip.rate,samples:Array(repeating:clip.samples,count:4).flatMap{$0}).wav().write(to:source)
            segments=try! Clip.readAll(source);try! fm.removeItem(at:source)
            guard segments.count>=2,segments.allSatisfy({$0.valid && $0.included && $0.clip.seconds<=30}) else {exit(13)}
            studio.analyze(segments,denoise:true) { results in
                for i in segments.indices {segments[i].recognized=results[i];segments[i].text=results[i].text}
            }
        } else if phase==1 {
            guard segments.allSatisfy({$0.aligned}) else {exit(14)}
            phase=2
            studio.learn(segments,name:"试音-"+UUID().uuidString.prefix(5),method:.deep,denoise:true,rounds:2,persist:false)
        } else if phase==2 {
            phase=3
            guard let voice=studio.current,!fm.fileExists(atPath:voice.url.path) else {print(studio.learnError);exit(10)}
            studio.keep(voice)
            guard let loaded=Voice.load().first(where:{$0.id==voice.id}),loaded.features==voice.features,loaded.adapter != nil,loaded.adapter==voice.adapter else {exit(11)}
            studio.current=loaded;studio.count=2;studio.steps=7;studio.text="听，这是我学会的新声音。\n窗外的风很轻，天空很蓝。";studio.generate()
        } else {
            timer.invalidate()
            snap("Done");studio.remove(studio.current!)
            let item=studio.track
            guard studio.variants.count==2,studio.variants[1].audioData != item.audioData,studio.select(studio.variants[1]),studio.select(item),item.file == nil, let data=item.audioData, data.starts(with:Data("RIFF".utf8)),
                  studio.duration>0,studio.peaks.max() ?? 0 > 0,
                  prefs.data(forKey:"tracks")==original,!fm.fileExists(atPath:destination.path) else {exit(4)}
            studio.select(.sample);studio.select(item);studio.seek(0.5)
            studio.toggle(); guard studio.playing else {exit(5)}
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) {
                studio.stop()
                guard studio.elapsed>studio.duration/2 else {exit(6)}
                let url=destination.appendingPathComponent("export.wav")
                try! fm.createDirectory(at:destination,withIntermediateDirectories:true)
                studio.save(item,to:url)
                guard studio.track.file==url,studio.variants.count==2,studio.variants[1].file==nil, (try? Data(contentsOf:url))==data,
                      Studio().track.file==url,studio.tracks.allSatisfy({$0.id != item.id}) else {exit(7)}
                print("Verified playback, memory history and explicit WAV export:", data.count)
                try! fm.removeItem(at:url);try! fm.removeItem(at:destination)
                prefs.set(original,forKey:"tracks");prefs.removeObject(forKey:"folder")
                exit(0)
            }
        }
    }
}
#endif
