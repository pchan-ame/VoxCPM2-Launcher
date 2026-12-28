import SwiftUI

struct Content:View {
    @ObservedObject var s:Studio
    #if DEBUG
    @State private var chatting=CommandLine.arguments.contains("--dialogue")
    #else
    @State private var chatting=false
    #endif
    @StateObject private var talk = Conversation()
    @State private var quality=false
    @State private var history=false
    let presets = SpeechQuality.presets
    var preset:String {presets.first {$0.steps==s.steps && abs($0.cfg-s.cfg)<0.01}?.name ?? "自定义"}
    @State private var logs=false
    @State private var showingVoices=false
    @State private var deleting:Voice?
    @FocusState private var focused:Bool
    var body:some View {
        VStack(spacing:18) {
            header.padding(.bottom,5)
            if chatting {
                DialogueView(t:talk,s:s)
            } else {
                HStack(spacing:18) { editor; options.frame(width:304) }
                player
                footer
            }
        }.padding(.horizontal,28).padding(.top,38).padding(.bottom,21)
        .frame(minWidth:830,minHeight:646)
        .background(LinearGradient(colors:[Color(red:0.882,green:0.968,blue:0.951),Color(red:0.959,green:0.977,blue:0.974),Color(red:0.902,green:0.95,blue:0.97)],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea())
        .foregroundStyle(ink).tint(accent).buttonStyle(Press()).preferredColorScheme(.light)
        .onDisappear { talk.stop(); talk.saveOptions() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in talk.stop() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.willSleepNotification)) { _ in talk.stop() }
        .sheet(isPresented:$s.creating) { Learn(s:s) }
        .alert("移除声线？",isPresented:Binding(get:{deleting != nil},set:{if !$0 {deleting=nil}}),presenting:deleting) {v in
            Button("取消",role:.cancel){};Button("移除",role:.destructive){s.remove(v)}
        } message:{v in Text("移除「\(v.name)」的声线档案？已导出的音频不受影响。")}
        .alert("VoxCPM2",isPresented:Binding(get:{!s.error.isEmpty},set:{ if !$0 {s.error=""} })) {
            Button("好",role:.cancel) {s.error=""}
        } message: { Text(s.error) }
    }
    var header:some View {
        HStack(spacing:13) {
            Mark()
            VStack(alignment:.leading,spacing:3) {
                Text("VoxCPM2").font(.system(size:23,weight:.bold,design:.rounded))
                Text(chatting ? "个性化语音对话":"个性化语音合成").font(.system(size:12,weight:.medium)).foregroundStyle(muted)
            }
            Spacer()
            HStack(spacing:3) {
                ForEach([false,true],id:\.self) { chat in
                    Button {
                        if chat != chatting {
                            s.stop(); if !chat { talk.leave() }; chatting=chat
                        }
                    } label: {
                        Label(chat ? "语音对话":"语音合成",systemImage:chat ? "bubble.left.and.bubble.right":"waveform")
                            .foregroundStyle(chatting == chat ? .white:muted).padding(.horizontal,12).frame(height:32)
                            .background { if chatting == chat { Capsule().fill(iris) } }
                    }.disabled(s.busy)
                }
            }.padding(3).background(.white.opacity(0.87),in:Capsule())
            Spacer()
            if chatting {
                Label(talk.installed ? "本地识别就绪":"内置识别模型缺失",systemImage:"waveform.badge.mic").foregroundStyle(muted)
            } else {
            HStack(spacing:7) {
                Circle().fill(s.busy ? accent : (s.ready ? Color(red:0.1,green:0.71,blue:0.52) : .red)).frame(width:7,height:7)
                Text(s.busy ? "运行中" : (s.ready ? "本地就绪" : "资源缺失"))
            }.font(.system(size:12,weight:.medium)).foregroundStyle(muted).padding(.trailing,7)
            Button {history.toggle()} label:{Label("历史记录",systemImage:"clock.arrow.circlepath").padding(.horizontal,13).frame(height:34).background(.white.opacity(0.87),in:Capsule())}
                .popover(isPresented:$history,arrowEdge:.bottom) { historyView }
            Button {logs.toggle()} label:{Image(systemName:"terminal").frame(width:34,height:34).background(.white.opacity(0.87),in:Circle())}.help("运行日志")
                .popover(isPresented:$logs,arrowEdge:.bottom) { logView }
            }
        }.font(.system(size:13,weight:.medium))
    }
    var editor:some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Label("朗读文本",systemImage:"text.alignleft").foregroundStyle(ink).font(.system(size:16,weight:.semibold))
                Spacer()
                Button { if let t=NSPasteboard.general.string(forType:.string){s.text=t;focused=true} } label:{ Label("粘贴",systemImage:"doc.on.clipboard") }.help("用剪贴板内容替换文本")
                Divider().frame(height:12)
                Button("清空"){s.text="";focused=true}.disabled(s.text.isEmpty)
            }.font(.system(size:13)).foregroundStyle(muted).padding(.bottom,18)
            Divider().opacity(0.6)
            ZStack(alignment:.topLeading) {
                if s.text.isEmpty {Text("输入或粘贴要朗读的文字…").foregroundStyle(muted.opacity(0.7)).padding(.top,3).padding(.leading,5)}
                TextEditor(text:$s.text).scrollContentBackground(.hidden).focused($focused).foregroundStyle(ink)
            }.font(.system(size:18)).lineSpacing(9).padding(.horizontal,-4).padding(.vertical,17)
            HStack {
                Button {s.text=sampleText} label:{ Label("填入示例",systemImage:"text.badge.plus").foregroundStyle(accent) }
                Spacer()
                Text("\(s.text.count) 字").foregroundStyle(muted).monospacedDigit()
            }.font(.system(size:12,weight:.medium))
        }.padding(23).panel()
    }
    var options:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Label("我的声线",systemImage:"person.wave.2").font(.system(size:16,weight:.semibold))
                Spacer()
                Button {createVoice()} label:{Label("学习声音",systemImage:"plus").foregroundStyle(accent).fontWeight(.semibold)}.disabled(s.busy).opacity(s.busy ? 0.4:1)
            }
            Spacer().frame(minHeight:12,maxHeight:16)
            Button {showingVoices.toggle()} label:{
                HStack {
                    VStack(alignment:.leading,spacing:6) {
                        Text(s.current?.name ?? "自然声线").lineLimit(1).font(.system(size:21,weight:.bold,design:.rounded))
                        Text(s.current.map {$0.persistent ? "我的声音 · 已保存":"我的声音 · 仅本次"} ?? "模型生成 · 点击切换").font(.system(size:12,weight:.medium)).foregroundStyle(ink.opacity(0.66))
                    }
                    Spacer()
                    Image(systemName:"chevron.up.chevron.down").font(.system(size:12,weight:.semibold)).frame(width:24,height:24).background(.white.opacity(0.84),in:Circle())
                }.padding(.horizontal,16).frame(height:82).background(Landscape(voice:s.current==nil ? 0:1))
            }.popover(isPresented:$showingVoices) { voiceList }.help("选择或管理声线")
            Spacer(minLength:12)
            HStack {
                Label("语言",systemImage:"globe").foregroundStyle(muted);Spacer();Text("自动识别")
            }
            Spacer(minLength:11)
            HStack(spacing:8){
                Image(systemName:"slider.horizontal.3").foregroundStyle(muted)
                TextField("语气描述，如温柔、轻快（选填）",text:$s.style).textFieldStyle(.plain).font(.system(size:12))
            }.padding(.horizontal,11).frame(height:38).background(muted.opacity(0.075),in:RoundedRectangle(cornerRadius:10))
            Spacer(minLength:13)
            HStack {
                Text("段落停顿").foregroundStyle(muted); Spacer();Text(String(format:"%.1f 秒",s.pause)).foregroundStyle(accent).monospacedDigit()
            }
            Slider(value:$s.pause,in:0...2,step:0.1).controlSize(.small).padding(.top,6).help("换行处额外插入的静音时长")
            Spacer(minLength:9)
            Button {quality.toggle()} label:{
                HStack {
                    Label("质量与版本",systemImage:"slider.horizontal.3").foregroundStyle(muted)
                    Spacer();Text("\(preset) · \(s.count) 版").foregroundStyle(accent);Image(systemName:"chevron.right").font(.caption).foregroundStyle(muted)
                }.frame(height:23)
            }.popover(isPresented:$quality) {qualityView}.disabled(s.busy)
            Spacer(minLength:11)
            action
        }.padding(22).frame(maxHeight:.infinity).font(.system(size:13,weight:.medium)).panel()
    }
    var qualityView:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {Text("合成设置").font(.headline);Spacer();Button("完成"){quality=false}.foregroundStyle(accent)}
            HStack(spacing:5) {
                ForEach(presets.indices,id:\.self) { i in
                    let p=presets[i]
                    Button {s.steps=p.steps;s.cfg=p.cfg} label:{
                        Text(p.name).font(.system(size:12,weight:.medium)).padding(.horizontal,9).frame(height:28).foregroundStyle(preset==p.name ? .white:ink).background(preset==p.name ? accent:muted.opacity(0.08),in:RoundedRectangle(cornerRadius:7))
                    }
                }
            }
            VStack(spacing:6) {
                HStack {Text("推理步数");Spacer();Text("\(s.steps) 步").foregroundStyle(accent)}
                Slider(value:Binding(get:{Double(s.steps)},set:{s.steps=Int($0.rounded())}),in:5...40,step:1)
                HStack {Text("引导强度 · CFG");Spacer();Text(String(format:"%.1f",s.cfg)).foregroundStyle(accent)}
                Slider(value:$s.cfg,in:1...3,step:0.1)
                if s.current?.adapter != nil {
                    HStack {Text("个人 LoRA 强度");Spacer();Text(String(format:"%.1f",s.strength)).foregroundStyle(accent)}
                    Slider(value:$s.strength,in:0...1.5,step:0.1).help("调到 0 可关闭微调，仅使用参考声线")
                }
            }.controlSize(.small).monospacedDigit()
            Picker("生成版本",selection:$s.count) {ForEach(1...3,id:\.self){Text("\($0) 版")}}.pickerStyle(.segmented)
            Text("步数越多耗时越长。多个版本使用相同设置独立生成，可在播放器里切换试听。 ").font(.caption).lineSpacing(3).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
        }.padding(18).frame(width:350).tint(accent).foregroundStyle(ink).buttonStyle(Press())
    }
    var action:some View {
        let empty=s.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        return Group {
            if s.busy {
                HStack(spacing:7) {
                    ProgressView().controlSize(.small)
                    Text(s.message).lineLimit(1).minimumScaleFactor(0.8)
                    Text(s.started,style:.timer).monospacedDigit().foregroundStyle(muted).fixedSize()
                    Spacer(minLength:0)
                    Button("取消"){s.cancel()}.disabled(s.cancelling).foregroundStyle(accent)
                }.font(.system(size:12)).frame(height:48)
            } else {
                Button {focused=false;s.generate()} label:{
                    HStack(spacing:9) {Image(systemName:"waveform");Text("生成语音");Text("⌘↩").font(.system(size:12)).opacity(0.78)}
                        .foregroundStyle(.white).font(.system(size:16,weight:.semibold)).frame(maxWidth:.infinity).frame(height:48).background(iris,in:RoundedRectangle(cornerRadius:14))
                        .shadow(color:accent.opacity(0.18),radius:6,y:3)
                }.buttonStyle(Press(highlight:true)).keyboardShortcut(.return,modifiers:.command).disabled(empty).opacity(empty ? 0.45 : 1)
            }
        }
    }
    var player:some View {
        HStack(spacing:16) {
            Button {s.toggle()} label:{ Image(systemName:s.playing ? "pause.fill":"play.fill").font(.system(size:19)).offset(x:s.playing ? 0:1).foregroundStyle(.white).frame(width:48,height:48).background(iris,in:Circle()) }.buttonStyle(Press(highlight:true)).help(s.playing ? "暂停":"播放")
            VStack(alignment:.leading,spacing:6) {
                Text(s.track.title).font(.system(size:14,weight:.semibold)).lineLimit(1)
                Text("\(s.track.voice)  ·  \(s.track.lang)  ·  WAV").font(.system(size:12)).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.85)
            }.frame(width:166,alignment:.leading).help(s.track.isSample ? "内置试听" : (s.track.file?.path ?? "仅在内存中"))
            if s.variants.count>1 {
                HStack(spacing:4) {
                    ForEach(s.variants) { v in
                        Button {
                            let play=s.playing
                            if s.select(v),play {s.toggle()}
                        } label:{
                            Text("\(v.version ?? 1)").font(.system(size:12,weight:.semibold)).frame(width:25,height:27).foregroundStyle(s.track.id==v.id ? .white:accent).background(s.track.id==v.id ? accent:accent.opacity(0.09),in:RoundedRectangle(cornerRadius:7))
                        }.help("切换到版本 \(v.version ?? 1)")
                    }
                }
            }
            Wave(s:s)
            Text(clockText(s.elapsed)+" / "+clockText(s.duration)).font(.system(size:12,weight:.medium,design:.monospaced)).foregroundStyle(muted).fixedSize()
            Divider().frame(height:24)
            Button {s.saveCurrent()} label:{
                Label("保存",systemImage:"square.and.arrow.down").font(.system(size:13,weight:.semibold))
                    .foregroundStyle(accent).padding(.horizontal,13).frame(height:36)
                    .background(accent.opacity(0.09),in:RoundedRectangle(cornerRadius:11))
            }.keyboardShortcut("s",modifiers:.command).help("保存当前音频为 WAV（⌘S）")
        }.padding(.horizontal,22).frame(height:92).panel()
    }
    var footer:some View {
        HStack(spacing:8) {
            if let file=s.track.file, !s.track.isSample {
                Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label:{
                    Label("已保存 · "+(file.path as NSString).abbreviatingWithTildeInPath,systemImage:"folder")
                        .lineLimit(1).truncationMode(.middle)
                }.help("在访达中显示")
            } else {
                Label(s.track.isSample ? "合成后可先试听，点击保存才写入文件" : "仅在内存中 · 未保存的语音将在退出时清除",systemImage:"memorychip")
            }
            Spacer()
            Text("VoxCPM2   ·   BF16   ·   48 kHz   ·   MLX").fixedSize()
        }.foregroundStyle(muted).font(.system(size:12)).padding(.horizontal,4)
    }
    func createVoice(){s.stop();s.learnError="";s.creating=true}
    var voiceList:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("声线档案").font(.headline);Spacer()
                Button {showingVoices=false;createVoice()} label:{Label("学习声音",systemImage:"plus").foregroundStyle(accent)}.disabled(s.busy)
            }
            Button {s.current=nil;showingVoices=false} label:{
                HStack {Image(systemName:"waveform");Text("自然声线");Spacer();if s.current==nil {Image(systemName:"checkmark")}}
                    .padding(10).background(accent.opacity(0.08),in:RoundedRectangle(cornerRadius:9))
            }.foregroundStyle(accent)
            if s.voices.isEmpty {Text("录制或导入你的声音，学习后可在此切换。 ").font(.system(size:12)).foregroundStyle(muted)}
            else {
                ScrollView {
                    VStack(spacing:6){
                        ForEach(s.voices) { v in
                            HStack {
                                Button {s.current=v;s.strength=1;showingVoices=false} label:{
                                    HStack {
                                        Image(systemName:s.current?.id==v.id ? "checkmark.circle.fill":"person.circle").foregroundStyle(accent)
                                        VStack(alignment:.leading,spacing:3) {
                                            Text(v.name).fontWeight(.medium).lineLimit(1)
                                            Text((v.method ?? "参考声线")+" · \(v.used ?? 1) 段 · "+(v.persistent ? "已保存":"仅本次")).font(.system(size:11)).foregroundStyle(muted)
                                        };Spacer()
                                    }
                                }
                                if !v.persistent {Button("保存"){s.keep(v)}.foregroundStyle(accent)}
                                Button {showingVoices=false;deleting=v} label:{Image(systemName:"trash").foregroundStyle(muted)}.help("移除声线")
                            }.padding(.horizontal,10).frame(height:49).background(muted.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
                        }
                    }
                }.frame(height:min(300,CGFloat(s.voices.count)*55))
            }
        }.padding(15).frame(width:310).buttonStyle(Press()).foregroundStyle(ink)
    }
    var logView:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {Text("运行日志").bold();Spacer();Button("复制"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(s.log,forType:.string)}}
            ScrollView {Text(s.log).font(.system(size:12,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}
        }.padding().frame(width:460,height:310)
    }
    var historyView:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("最近生成").font(.headline)
            if s.tracks.isEmpty {Text("生成的语音会显示在这里").foregroundStyle(muted).padding(.vertical,8)}
            ScrollView {
                VStack(spacing:6) {
                    ForEach(s.tracks+[.sample]) { item in
                        Button {s.select(item);history=false} label:{
                            HStack {Image(systemName:"waveform").foregroundStyle(accent); VStack(alignment:.leading,spacing:2) {Text(item.title).lineLimit(1); if !item.isSample { Text(item.file?.lastPathComponent ?? "\(item.voice) · 未保存").font(.system(size:10)).foregroundStyle(muted) }};Spacer();if s.track.id==item.id {Image(systemName:"checkmark").foregroundStyle(accent)}}.padding(10).background(accent.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
                        }.buttonStyle(Press())
                    }
                }
            }.frame(height:min(300,CGFloat(s.tracks.count+1)*57))
        }.padding().frame(width:345)
    }
}
