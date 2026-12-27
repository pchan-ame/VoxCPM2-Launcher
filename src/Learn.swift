import SwiftUI
import UniformTypeIdentifiers

struct Learn:View {
    @ObservedObject var s:Studio
    @StateObject private var mic=Capture()
    @State private var name=""
    @State private var persist=false
    @State private var method=Method.fine
    @State private var denoise=false
    @State private var rounds=4
    @State private var page=0
    @State private var takes=[Take]()
    @State private var focus:UUID?
    @State private var preferred:UUID?
    @State private var importing=false
    @State private var serial=0
    @State private var replacing:UUID?
    var index:Int? {takes.firstIndex {$0.id==focus}}
    var duration:Double {takes.reduce(0){$0+$1.clip.seconds}}
    var recording:Bool {mic.pending || mic.recording}
    var checked:[Take] {takes.filter {$0.valid && $0.included}}
    var selected:[Take] {
        let ranked=checked.sorted {a,b in
            if a.id==b.id {return false}
            if a.id==preferred {return true}
            if b.id==preferred {return false}
            if a.score != b.score {return a.score>b.score}
            return !a.text.isEmpty && b.text.isEmpty
        }
        return Array(ranked.prefix(method == .quick ? 1 : method == .fine ? 3 : ranked.count))
    }
    var needText:Bool {method == .deep && checked.contains {$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Group {
                HStack(spacing:12) {
                    Mark()
                    VStack(alignment:.leading,spacing:4) {
                        Text("学习我的声音").font(.system(size:20,weight:.bold))
                        Text("单人录音 · 每段 2–30 秒 · 合计最多 30 分钟").foregroundStyle(muted).font(.caption)
                    }
                    Spacer()
                    Picker("学习方式",selection:$method) {ForEach(Method.allCases,id:\.self){Text($0.rawValue)}}.labelsHidden().pickerStyle(.segmented).frame(width:366)
                }
                HStack {
                    Text(method.hint).foregroundStyle(muted)
                    Spacer()
                    if method == .deep {Stepper("训练 \(rounds) 轮",value:$rounds,in:1...12)}
                }.frame(height:20)
                script
                captureBar
                HStack(spacing:16) {
                    library.frame(width:300)
                    inspector.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                }.frame(height:234).disabled(recording)
                HStack(spacing:14) {
                    TextField("声线名称",text:$name).textFieldStyle(.plain).padding(10).background(muted.opacity(0.07),in:RoundedRectangle(cornerRadius:9))
                    Toggle("轻度降噪",isOn:$denoise).help("用于转录和学习。干净的录音建议关闭。")
                    Toggle("保存声线档案",isOn:$persist).help("保存到本机，包含特征、首选原文和可选的 LoRA 权重。")
                }.toggleStyle(.checkbox).disabled(recording)
            }.disabled(s.busy || importing)
            Divider()
            footer
        }.padding(22).frame(width:800).background(.white).foregroundStyle(ink).tint(accent).buttonStyle(Press())
        .interactiveDismissDisabled(s.busy || recording || importing)
        .onChange(of:denoise) {_,_ in for i in takes.indices {takes[i].recognized=nil}}
        .onChange(of:focus) {_,_ in mic.endPreview()}
        .onAppear {
            mic.onRecorded={clip in
                defer {replacing=nil}
                let old=takes.firstIndex(where:{$0.id==replacing})
                let removed=old.map {takes[$0].clip.seconds} ?? 0
                guard duration-removed+clip.seconds<=1800 else {s.learnError="录音总长超过 30 分钟。";return}
                serial+=1
                var take=Take(clip,"麦克风 · 第 \(serial) 段")
                if let i=old {
                    guard take.valid else {s.learnError="新录音未通过检测，已保留原片段。";return}
                    if preferred==replacing {preferred=take.id}
                    take.text=takes[i].text;take.included=takes[i].included || !takes[i].valid
                    takes[i]=take
                } else {takes.append(take)}
                focus=take.id
            }
            #if DEBUG
            if CommandLine.arguments.contains("--preview"),let items=try? Clip.readAll(example) {takes=items;focus=items.first?.id;name="我的日常声音";takes[0].text=sampleText}
            #endif
        }.onDisappear {mic.close()}
    }
    var script:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:14) {
                Text("试读文案").bold()
                Button {page=(page+readings.count-1)%readings.count} label:{Image(systemName:"chevron.left")}
                Text("\(page+1) / \(readings.count)").monospacedDigit()
                Button {page=(page+1)%readings.count} label:{Image(systemName:"chevron.right")}
                Spacer()
                if let i=index {Button("用作当前段原文"){takes[i].text=readings[page]}.disabled(recording)}
            }.foregroundStyle(accent)
            Text(readings[page]).font(.system(size:15)).lineSpacing(4).frame(height:42,alignment:.topLeading)
        }.padding(13).background(accent.opacity(0.065),in:RoundedRectangle(cornerRadius:13))
    }
    var captureBar:some View {
        HStack(spacing:14) {
            Button {
                s.learnError="";if mic.recording {mic.finish()} else {replacing=nil;mic.record()}
            } label:{Label(mic.recording ? "结束录音":"录制一段",systemImage:mic.recording ? "stop.fill":"mic.fill").foregroundStyle(.white).frame(width:114,height:34).background(mic.recording ? Color.red:accent,in:RoundedRectangle(cornerRadius:9))}.disabled(mic.pending)
            if recording {
                ProgressView(value:mic.level);Text(clockText(mic.seconds)+" / 00:30").monospacedDigit()
            } else {
                Button {pick()} label:{Label("导入录音",systemImage:"folder").padding(.horizontal,16).frame(height:34).background(muted.opacity(0.08),in:RoundedRectangle(cornerRadius:9))}.help("支持多选 WAV、M4A、MP3 等，长录音自动分段")
                Spacer()
                Text("共 \(takes.count) 段 · \(clockText(duration))").foregroundStyle(muted)
                Button("自动优选") {preferred=nil;for i in takes.indices {takes[i].included=takes[i].valid && takes[i].score>=60}}.disabled(takes.isEmpty)
                Button {transcribe(checked)} label:{Label("转录并对齐",systemImage:"text.badge.checkmark")}.disabled(checked.isEmpty).help("处理所有勾选片段；已填写的原文只重新对齐，清空后可重新识别")
            }
        }.foregroundStyle(accent).fontWeight(.medium)
    }
    var library:some View {
        ScrollViewReader {proxy in
            ScrollView {
                LazyVStack(spacing:4) {
                    if takes.isEmpty {
                        VStack(spacing:10) {
                            Image(systemName:"waveform.badge.plus").font(.largeTitle).foregroundStyle(accent)
                            Text("录制或一次导入多份音频").fontWeight(.medium)
                            Text("支持 WAV、M4A、MP3 等\n长录音自动在较安静处切分").multilineTextAlignment(.center).foregroundStyle(muted).lineSpacing(4)
                        }.frame(maxWidth:.infinity).padding(.top,54)
                    }
                    ForEach($takes) { $take in
                        HStack(spacing:8) {
                            Toggle("使用",isOn:$take.included).labelsHidden().toggleStyle(.checkbox).disabled(!take.valid)
                            Button {focus=take.id} label:{
                                HStack {
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(take.title).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                                        Text(String(format:"%.1f 秒 · %d 分 · ",take.clip.seconds,take.score)+(take.aligned ? "已对齐":take.notes)).font(.caption).foregroundStyle(take.valid ? muted:Color.red).lineLimit(1)
                                    }
                                    Spacer(minLength:0)
                                    if take.id==selected.first?.id {Image(systemName:"star.fill").foregroundStyle(accent)}
                                }
                            }
                        }.padding(9).background(focus==take.id ? accent.opacity(0.12):Color.white,in:RoundedRectangle(cornerRadius:8)).id(take.id)
                    }
                }.padding(5)
            }.background(muted.opacity(0.055),in:RoundedRectangle(cornerRadius:12))
            .onChange(of:focus) {_,id in if let id {proxy.scrollTo(id)}}
        }
    }
    @ViewBuilder var inspector:some View {
        if let i=index {
            let t=takes[i]
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:14) {
                    Button {mic.listening ? mic.endPreview():mic.preview(t.clip)} label:{Label(mic.listening ? "停止":"试听",systemImage:mic.listening ? "stop.circle.fill":"play.circle.fill")}
                    Button(preferred==t.id ? "取消首选":"设为首选") {preferred=preferred==t.id ? nil:t.id;takes[i].included=true}.disabled(!t.valid)
                    Spacer()
                    Button("重录") {replacing=t.id;s.learnError="";mic.record()}.help("替换当前段并保留原文；新录音不合格时保留原片段")
                    Button("单段对齐") {transcribe([t])}.disabled(!t.valid)
                    Button {mic.endPreview();takes.remove(at:i);focus=takes.isEmpty ? nil:takes[min(i,takes.count-1)].id} label:{Image(systemName:"trash").foregroundStyle(muted)}.help("移除此段")
                }.foregroundStyle(accent).fontWeight(.semibold)
                Text(t.metrics).font(.system(size:11)).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.85)
                HStack {
                    Text("录音原文").fontWeight(.semibold)
                    Text(t.notes=="可用" ? (method == .deep ? "必填":"选填"):t.notes).foregroundStyle(t.notes=="可用" ? muted:Color.orange).font(.caption).lineLimit(1)
                }
                ZStack(alignment:.topLeading) {
                    if t.text.isEmpty {Text("填写实际读出的内容，或点「转录并对齐」").foregroundStyle(muted).padding(.leading,5)}
                    TextEditor(text:Binding(get:{takes.first(where:{$0.id==t.id})?.text ?? ""},set:{v in if let j=takes.firstIndex(where:{$0.id==t.id}) {takes[j].text=v}})).scrollContentBackground(.hidden)
                }.padding(9).background(muted.opacity(0.065),in:RoundedRectangle(cornerRadius:10))
                if t.aligned,let words=t.recognized?.words {
                    ScrollView(.horizontal) {
                        HStack(spacing:5) {
                            ForEach(words.indices,id:\.self) {k in
                                let word=words[k]
                                Button {mic.preview(t.clip,from:word.start)} label:{
                                    VStack(spacing:3) {Text(word.text);Text(String(format:"%.2f",word.start)).font(.system(size:10,design:.monospaced)).foregroundStyle(muted)}.padding(5).background(accent.opacity(0.07),in:RoundedRectangle(cornerRadius:6))
                                }.help(String(format:"%.2f–%.2f 秒 · 从此处试听",word.start,word.end))
                            }
                        }
                    }.id(t.id).frame(height:48)
                } else {Text(t.text.isEmpty ? "对齐后，点击单字或词语即可定位试听。":"学习时自动对齐。可先点「单段对齐」检查时间。 ").font(.caption).foregroundStyle(muted)}
            }.padding(.vertical,4)
        } else {
            VStack(alignment:.leading,spacing:13) {
                Label("录音与校对",systemImage:"text.viewfinder").font(.headline)
                Text("在安静处自然说话，保持与麦克风的距离。每次录完可继续添加下一段。")
                Text("录音会自动评分。勾选要用的片段，点击「转录并对齐」，再逐段试听、核对原文。")
                Text("星标代表首选片段，影响合成的节奏和语气。")
            }.lineSpacing(4).foregroundStyle(muted).padding(14)
        }
    }
    var footer:some View {
        HStack(spacing:14) {
            if s.busy || importing {
                ProgressView().controlSize(.small);Text(importing ? "正在读取和分段…":s.message);Spacer()
                if s.busy {Text(s.started,style:.timer);Button("取消任务"){s.cancel()}.disabled(s.cancelling)}
            } else {
                Button("取消"){s.creating=false}.disabled(recording).keyboardShortcut(.cancelAction)
                Spacer()
                let message=mic.notice.isEmpty ? s.learnError:mic.notice
                if !message.isEmpty {Text(message).foregroundStyle(.red).lineLimit(2).help(message)}
                else if method == .deep && checked.count<2 {Text("请至少勾选两段录音").foregroundStyle(muted)}
                else if needText {Text("请转录或补齐勾选片段的原文").foregroundStyle(muted)}
                else {Text("使用 \(selected.count) 段 · "+(persist ? "保存至本机":"仅本次使用")).foregroundStyle(muted)}
                let ok = !recording && !selected.isEmpty && !needText && (method != .deep || checked.count>=2) && !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
                Button {
                    mic.endPreview();s.learn(selected,name:name,method:method,denoise:denoise,rounds:rounds,persist:persist)
                } label:{Label(method == .deep ? "训练并使用":"学习并使用",systemImage:"waveform").fontWeight(.semibold).foregroundStyle(.white).padding(.horizontal,20).frame(height:40).background(iris,in:RoundedRectangle(cornerRadius:11))}.disabled(!ok).opacity(ok ? 1:0.45)
            }
        }.frame(height:40)
    }
    func transcribe(_ list:[Take]) {
        mic.endPreview();mic.notice=""
        s.analyze(list,denoise:denoise) {results in
            for (take,result) in zip(list,results) {
                guard let i=takes.firstIndex(where:{$0.id==take.id}) else {continue}
                takes[i].text=result.text;takes[i].recognized=result
            }
            if let j=results.firstIndex(where:{$0.words.isEmpty}) {focus=list[j].id;s.learnError="部分片段未能对齐，请试听并核对原文。"}
        }
    }
    func pick() {
        let panel=NSOpenPanel();panel.allowsMultipleSelection=true;panel.allowedContentTypes=[.audio]
        mic.endPreview();mic.notice="";s.learnError=""
        guard panel.runModal() == .OK else {return}
        let urls=panel.urls,current=duration
        importing=true
        DispatchQueue.global(qos:.userInitiated).async {
            var imported=[Take](),errors=[String](),total=current
            for url in urls {
                do {
                    let rows=try Clip.readAll(url)
                    guard !rows.isEmpty else {throw CocoaError(.fileReadCorruptFile)}
                    let seconds=rows.reduce(0){$0+$1.clip.seconds}
                    if total+seconds>1800 {errors.append(url.lastPathComponent+"：超过 30 分钟上限");continue}
                    total+=seconds;imported+=rows
                } catch {errors.append(url.lastPathComponent+"：读取失败，请检查格式和时长")}
            }
            DispatchQueue.main.async { [imported,errors] in
                importing=false;takes+=imported;focus=imported.first?.id ?? focus;s.learnError=errors.joined(separator:"；")
            }
        }
    }
}
