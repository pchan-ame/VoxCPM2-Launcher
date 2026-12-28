import SwiftUI

struct DialogueView: View {
    @ObservedObject var t: Conversation
    @ObservedObject var s: Studio
    @State private var draft: TalkProfile?
    @State private var pendingDelete: TalkProfile?
    @State private var confirm = false
    var voice: Voice? { s.voices.first { $0.id == t.options.voice } }
    var body: some View {
        HStack(spacing:18) {
            conversation
            controls.frame(width:286)
        }
        HStack {
            Label(t.options.memory == "本地" ? "本机保存最近 50 轮文字 · 音频仅在内存中":"对话音频仅在内存中 · 点击保存才写入文件",systemImage:"memorychip")
            Spacer(); Text("SenseVoiceSmall   ·   VoxCPM2   ·   48 kHz")
        }.font(.system(size:12)).foregroundStyle(muted).padding(.horizontal,4)
        .sheet(item:$draft) { TalkSettings(t:t,draft:$0) }
        .alert("删除助手？",isPresented:Binding(get:{pendingDelete != nil},set:{if !$0 {pendingDelete = nil}}),presenting:pendingDelete) { item in
            Button("取消",role:.cancel) {}
            Button("删除",role:.destructive) {
                do { try t.removeProfile(item.id) } catch { t.hint = error.localizedDescription }
            }
        } message: { item in Text("将移除「\(item.name)」的配置、密钥和聊天记录。已导出的音频会保留。") }
        .alert("清空当前对话？",isPresented:$confirm) {
            Button("取消",role:.cancel){}; Button("清空",role:.destructive){t.clear()}
        } message: { Text("当前配置的聊天记录和未保存的回复音频将被移除。") }
    }
    var conversation: some View {
        VStack(spacing:0) {
            HStack {
                Label("对话",systemImage:"bubble.left.and.bubble.right").font(.system(size:16,weight:.semibold))
                Spacer()
                Button {confirm = true} label:{Label("清空",systemImage:"trash")}.foregroundStyle(muted).disabled(t.exchanges.isEmpty || t.active)
            }.padding(.bottom,16)
            Divider().opacity(0.6)
            if t.exchanges.isEmpty {
                Spacer()
                Image(systemName:"waveform.circle.fill").font(.system(size:54)).foregroundStyle(iris)
                Text(t.phase == .listening ? "我在听，请说话" : t.phase == .recording ? "听到你的声音了" : "语音对话").font(.system(size:19,weight:.semibold)).padding(.top,13)
                Text(t.profile.valid ? "说完停顿 \(t.options.gap.formatted()) 秒，自动发送。\n只将转写文字和所选上下文发给 \(t.profile.endpoint?.host ?? t.profile.name)。":"在右侧设置 AI 地址和模型，然后开始对话。\n录音和语音识别都在本机完成。")
                    .lineSpacing(5).multilineTextAlignment(.center).foregroundStyle(muted).padding(.top,10)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:16) {
                            ForEach(t.exchanges) { item in
                                HStack { Spacer(minLength:40); Text(item.question).padding(13).background(accent.opacity(0.10),in:RoundedRectangle(cornerRadius:15)) }
                                HStack(alignment:.top,spacing:10) {
                                    Image(systemName:"waveform").foregroundStyle(.white).frame(width:30,height:30).background(iris,in:Circle())
                                    VStack(alignment:.leading,spacing:8) {
                                        Text(item.reply.isEmpty ? (t.active && item.id == t.exchanges.last?.id ? "正在思考…":"未收到回复") : item.reply).fixedSize(horizontal:false,vertical:true).padding(.top,4)
                                        if let audio = item.audio {
                                            HStack(spacing:16) {
                                                Button { t.replay(audio) } label:{Label("回放",systemImage:"play.fill")}
                                                Button { t.save(audio) } label:{Label("保存",systemImage:"square.and.arrow.down")}
                                            }.foregroundStyle(accent).font(.system(size:12)).disabled(t.active).help("暂停对话后可以回放或保存")
                                        } else if !item.complete && (!t.active || item.id != t.exchanges.last?.id) { Text("本轮未完成").font(.caption).foregroundStyle(muted) }
                                    }; Spacer(minLength:8)
                                }
                            }
                            Color.clear.frame(height:1).id("bottom")
                        }.padding(.vertical,16).padding(.trailing,6).font(.system(size:15)).lineSpacing(4).textSelection(.enabled)
                    }.onChange(of:t.exchanges.last?.reply,initial:true) { proxy.scrollTo("bottom",anchor:.bottom) }
                }
            }
            Divider().opacity(0.6)
            HStack(spacing:12) {
                Circle().fill(t.active ? accent:muted.opacity(0.45)).frame(width:8,height:8)
                Text(t.phase.rawValue).fontWeight(.medium)
                Spacer()
                HStack(spacing:3) {
                    ForEach(t.level.indices,id:\.self) { i in
                        Capsule().fill(accent.opacity(t.active ? 0.85:0.25)).frame(width:3,height:3+28*t.level[i])
                    }
                }.frame(height:34)
            }.padding(.top,12)
        }.padding(21).frame(maxWidth:.infinity,maxHeight:.infinity).panel()
    }
    var controls: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("对话设置").font(.system(size:16,weight:.semibold)); Spacer()
                Button { draft = t.profiles.isEmpty ? t.newProfile() : t.profile } label:{Label("设置",systemImage:"slider.horizontal.3").foregroundStyle(accent)}.disabled(t.active)
            }
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text("助手")
                    Menu {
                        ForEach(t.profiles) { item in
                            Button {
                                if let i = t.profiles.firstIndex(where:{ $0.id == item.id }) { t.select(i) }
                            } label: {
                                if item.id == t.profile.id { Label(item.name,systemImage:"checkmark") }
                                else { Text(item.name) }
                            }
                        }
                        Divider()
                        Button("添加 AI 配置…") { draft = t.newProfile() }
                        if !t.profiles.isEmpty {
                            Menu("删除助手") {
                                ForEach(t.profiles) { item in
                                    Button("\(item.name) · \(item.model)",role:.destructive) { pendingDelete = item }
                                }
                            }
                        }
                    } label: { Text(t.profile.name).lineLimit(1).frame(maxWidth:.infinity,alignment:.leading) }
                    if !t.profiles.isEmpty {
                        Button { pendingDelete = t.profile } label: { Image(systemName:"trash").foregroundStyle(muted) }.help("删除当前助手")
                    }
                }
                Picker("声线",selection:$t.options.voice) {
                    Text("自然声线").tag(nil as UUID?)
                    ForEach(s.voices) { v in Text(v.name).tag(Optional(v.id)) }
                    if let id = t.options.voice, voice == nil { Text("请重新选择").tag(Optional(id)) }
                }
                Picker("质量",selection:$t.options.quality) {
                    ForEach(SpeechQuality.presets,id:\.flag) { p in Text(p.name).tag(p.flag) }
                }
                HStack { Text("语气"); TextField("默认",text:$t.options.style).textFieldStyle(.roundedBorder) }
                HStack { Image(systemName:"speaker.fill");Slider(value:$t.options.volume);Image(systemName:"speaker.wave.3.fill") }.foregroundStyle(muted)
            }.disabled(t.active)
            Divider()
            if !t.installed {
                Text("内置识别模型缺失，请重新安装应用。").foregroundStyle(.red)
            } else {
                Label(t.options.continuous ? "朗读结束后自动聆听":"每次只对话一轮",systemImage:"arrow.triangle.2.circlepath")
                Label("静音 \(t.options.gap.formatted()) 秒发送 · \(t.options.idle) 秒无输入暂停",systemImage:"timer").font(.system(size:12)).foregroundStyle(muted)
            }
            Spacer(minLength:0)
            if !t.hint.isEmpty { Text(t.hint).font(.system(size:12)).lineLimit(3).foregroundStyle(muted).help(t.hint) }
            if t.canInterrupt {
                Button {t.interrupt()} label:{Label("打断并说话  ⌘I",systemImage:"hand.raised").frame(maxWidth:.infinity).foregroundStyle(accent)}.keyboardShortcut("i",modifiers:.command)
            }
            Button {
                if t.active { t.stop() } else if !t.profile.valid { draft = t.profiles.isEmpty ? t.newProfile() : t.profile } else { t.begin(voice) }
            } label: {
                Label(t.active ? (t.phase == .replay ? "停止回放":"暂停对话") : (t.profile.valid ? (t.exchanges.isEmpty ? "开始对话":"继续对话"):"配置 AI"),systemImage:t.active ? "pause.fill":"mic.fill")
                    .font(.system(size:16,weight:.semibold)).foregroundStyle(.white).frame(maxWidth:.infinity).frame(height:48).background(iris,in:RoundedRectangle(cornerRadius:14))
            }.buttonStyle(Press(highlight:true)).disabled(!t.installed && t.profile.valid).keyboardShortcut(.return,modifiers:.command)
        }.padding(21).frame(maxHeight:.infinity).panel().onDisappear {t.saveOptions()}
    }
}

struct TalkSettings: View {
    @ObservedObject var t: Conversation
    @Environment(\.dismiss) private var dismiss
    @State private var p:TalkProfile
    @State private var o:TalkOptions
    @State private var secret = ""
    @State private var error = ""
    @State private var erase = false
    @State private var delete = false
    @State private var tab = 0
    @State private var probe:Task<Void,Never>?
    @State private var result = ""
    @State private var autoFilled = false
    @State private var catalog = [TalkModel]()
    @State private var notice = ""
    @State private var refreshing = false
    @State private var revision = 0
    @FocusState private var editingKey: Bool
    private var current: TalkModel? { catalog.first { $0.id == p.modelID } }
    private var levels: [String] { current?.efforts ?? TalkModel.common }
    private func credential() throws -> String {
        if erase { return "" }
        let key = secret.trimmingCharacters(in:.whitespacesAndNewlines)
        if !adding && key.isEmpty && p.base == t.profile.base { return try p.key() }
        return key
    }
    private func resetTest() {
        probe?.cancel(); probe = nil; result = ""; error = ""
    }
    private func refresh() {
        catalog = []; notice = ""; refreshing = false; revision += 1
    }
    @MainActor private func discover() async {
        guard !p.base.isEmpty else { return }
        let target = p, ticket = revision
        do {
            try await Task.sleep(for:.milliseconds(600))
            guard !Task.isCancelled, ticket == revision, target.base == p.base, !editingKey || secret.isEmpty else { return }
            _ = try target.serviceRoot()
            refreshing = true
            let key = try credential()
            try Task.checkCancellation()
            let list = try await TalkService.models(target,key:key)
            guard !Task.isCancelled, ticket == revision else { return }
            catalog = list
            if (p.modelID.isEmpty || autoFilled) && list.count == 1 {
                p.selectModel(list[0].id); autoFilled = true
            } else if autoFilled && current == nil {
                p.selectModel(""); autoFilled = false
            }
            if let effort = p.effort, let allowed = current?.efforts, !allowed.contains(effort) {
                p.effort = nil; notice = "此模型不支持原推理等级，已改用服务默认。"
            }
        } catch {
            guard !Task.isCancelled, ticket == revision else { return }
            notice = error.localizedDescription
        }
        refreshing = false
    }
    private var modelFields: some View {
        Group {
            HStack {
                TextField("模型名称",text:Binding(get:{ p.model },set:{ autoFilled = false; p.selectModel($0) }),prompt:Text("从列表选择或手动填写"))
                if refreshing { ProgressView().controlSize(.small) }
                if !catalog.isEmpty {
                    Menu("可选模型（\(catalog.count)）") {
                        ForEach(catalog) { item in Button(item.id) { autoFilled = false; p.selectModel(item.id) } }
                    }.fixedSize()
                }
                Button { editingKey = false; refresh() } label: { Image(systemName:"arrow.clockwise") }
                    .help("重新获取模型列表").disabled(p.base.isEmpty || refreshing)
            }
            if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(muted) }
            Picker("推理等级",selection:$p.effort) {
                Text(current?.preferred.map { "服务默认（" + TalkModel.title($0) + "）" } ?? "服务默认").tag(String?.none)
                ForEach(levels,id:\.self) { value in Text(TalkModel.title(value)).tag(Optional(value)) }
                if let value = p.effort, !levels.contains(value) { Text(value).tag(Optional(value)) }
            }.disabled(levels.isEmpty)
        }
    }
    func testEndpoint() {
        editingKey = false
        if let issue = p.validationError { error = issue; return }
        var target = p; target.prompt = ""
        error = ""; result = "正在连接…"
        let key: String
        do { key = try credential() } catch { result = ""; self.error = error.localizedDescription; return }
        probe = Task {
            defer { if !Task.isCancelled { probe = nil } }
            do {
                try await TalkService.reply(target,key:key,history:[],question:"请只回复：你好。") { _ in }
                if !Task.isCancelled { result = "连接成功" }
            } catch { if !Task.isCancelled { result = ""; self.error = error.localizedDescription } }
        }
    }
    let adding: Bool
    init(t:Conversation,draft:TalkProfile) {
        adding = !t.profiles.contains(where:{ $0.id == draft.id })
        self.t = t; _p = State(initialValue:draft); _o = State(initialValue:t.options)
    }
    var body: some View {
        VStack(spacing:14) {
            Picker("设置",selection:$tab) {
                Text("AI 接口").tag(0);Text("对话与记忆").tag(1);Text("聆听与朗读").tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            Form {
                if tab == 0 {
                    Section("兼容 Chat Completions 的服务") {
                        TextField("名称",text:$p.name)
                        TextField("API 地址",text:$p.base,prompt:Text("https://…/v1"))
                        SecureField("API Key",text:$secret,prompt:Text(adding ? "按服务要求填写" : p.base == t.profile.base ? "留空沿用已有密钥":"新地址需重新填写")).disabled(erase).focused($editingKey)
                        modelFields
                        if !adding { Toggle("移除已保存的密钥",isOn:$erase) }
                    }
                    Text("密钥存入 macOS 钥匙串。支持 HTTPS 或本机 HTTP。更换地址或模型会清空当前对话。")
                        .font(.caption).foregroundStyle(muted)
                    HStack {
                        Button("测试连接"){testEndpoint()}.disabled(probe != nil).help("向填写的地址发送测试问候，不发送聊天记录")
                        Text(result).font(.caption).foregroundStyle(accent)
                    }
                    if !adding { Button("删除此配置",role:.destructive){delete = true} }
                } else if tab == 1 {
                    Section("系统提示词") { TextEditor(text:$p.prompt).frame(height:72) }
                    Picker("对话记忆",selection:$o.memory) { ForEach(["临时","本地","关闭"],id:\.self){Text($0)} }
                    Text("临时：离开页面后清空。关闭：每次只发当前问题。本地：保留最近 50 轮文字，改回其他模式会清除所有配置的本地记录。") .font(.caption).foregroundStyle(muted)
                    Stepper("上下文 · 最近 \(p.turns) 轮",value:$p.turns,in:1...30)
                    Toggle("附带更早 8 轮的简短摘录",isOn:$p.briefHistory).disabled(o.memory == "关闭")
                    Stepper("回复上限 · \(p.tokens) tokens",value:$p.tokens,in:128...4096,step:128)
                    Slider(value:$p.temperature,in:0...1.5,step:0.1){Text("温度 \(p.temperature.formatted())")}
                    Stepper("请求超时 · \(p.timeout) 秒",value:$p.timeout,in:10...180,step:10)
                    Toggle("流式接收，分句朗读",isOn:$p.streaming)
                } else {
                    Picker("停顿多久发送",selection:$o.gap) {
                        ForEach([0.8,1.2,2.0,3.0,4.0],id:\.self){Text("\($0.formatted()) 秒").tag($0)}
                    }
                    Stepper("无输入暂停 · \(o.idle) 秒",value:$o.idle,in:5...120,step:5)
                    Stepper("最长录音 · \(o.maximum) 秒",value:$o.maximum,in:15...120,step:15)
                    Picker("人声检测灵敏度",selection:$o.threshold) { Text("低").tag(0.65);Text("标准").tag(0.5);Text("高").tag(0.35) }
                    Toggle("朗读结束时播放提示音",isOn:$o.chime)
                    Toggle("自动继续下一轮",isOn:$o.continuous)
                    Section("朗读替换 · 每行一条，例如 AI=人工智能") { TextEditor(text:$o.substitutions).frame(height:60) }
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden)
            HStack {
                Text(error).font(.caption).foregroundStyle(.red);Spacer()
                Button("取消"){ dismiss() }.keyboardShortcut(.cancelAction)
                Button("完成") {
                    p.model = p.modelID
                    if let issue = p.validationError { error = issue;tab = 0;return }
                    do {
                        let key = erase ? "" : secret.trimmingCharacters(in:.whitespacesAndNewlines)
                        try t.configure(p,options:o,key:(!erase && key.isEmpty && (adding || p.base == t.profile.base)) ? nil : key)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:570,height:604).background(LinearGradient(colors:[Color(red:0.91,green:0.97,blue:0.96),Color(red:0.95,green:0.97,blue:0.98)],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()).tint(accent).buttonStyle(.automatic).preferredColorScheme(.light)
        .onDisappear { probe?.cancel() }
        .task(id:revision) { await discover() }
        .onChange(of:p.base) {
            if autoFilled { p.selectModel(""); autoFilled = false }
            secret = ""; p.effort = nil; resetTest(); refresh()
        }
        .onChange(of:secret) { resetTest(); refresh() }
        .onChange(of:editingKey) { if !editingKey && !secret.isEmpty { refresh() } }
        .onChange(of:erase) { resetTest(); refresh() }
        .onChange(of:p.modelID) { resetTest() }
        .onChange(of:p.effort) { resetTest() }
        .alert("删除此配置、密钥和对话记录？",isPresented:$delete) {
            Button("取消",role:.cancel){};Button("删除",role:.destructive){ do {try t.removeProfile(p.id);dismiss()} catch {self.error = error.localizedDescription} }
        }
    }
}
