import AppKit
import Darwin

let fm = FileManager.default
let identifier = "local.voxcpm2.studio"
let payload = Bundle.main.resourceURL!.appendingPathComponent("Payload")
let target = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String
let shared = Bundle.main.object(forInfoDictionaryKey: "SharedResources") as! [String]
let base = Bundle.main.object(forInfoDictionaryKey: "BaseVersion") as! String
struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
func tool(_ path: String, _ args: [String]) throws {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: path)
    task.arguments = args
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw Failure("更新失败，请检查磁盘空间和文件完整性。原应用未替换。") }
}
func checkClosed(_ app: URL) throws {
    if NSRunningApplication.runningApplications(withBundleIdentifier: identifier).contains(where: {
        $0.bundleURL?.resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path
    }) {
        throw Failure("请先退出 VoxCPM2，再重新打开更新包。")
    }
}
func update(_ app: URL) throws {
    try checkClosed(app)
    guard app.resolvingSymlinksInPath().standardizedFileURL.path == app.standardizedFileURL.path,
          let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
          info["CFBundleIdentifier"] as? String == identifier,
          var current = info["CFBundleShortVersionString"] as? String else {
        throw Failure("请先把完整安装包中的 VoxCPM2 拖到“应用程序”文件夹。")
    }
    // The first 1.0.0 release used the model generation as its bundle version.
    if base == "1.0.0", current == "2.0", info["CFBundleVersion"] as? String == "2",
       !fm.fileExists(atPath: app.appendingPathComponent("Contents/MacOS/voxcpm2").path) { current = base }
    guard current.split(separator: ".").first == base.split(separator: ".").first else {
        throw Failure("这个更新包只适用于 \(base) 所属的大版本，请下载对应的完整安装包。")
    }
    // The local 1.2.0 preview stored SenseVoice outside the application.
    let model = "Contents/Resources/SenseVoiceSmall/model.int8.onnx"
    let preview = current == "1.2.0" && target == current && !fm.fileExists(atPath:app.appendingPathComponent(model).path) && fm.fileExists(atPath:payload.appendingPathComponent(model).path)
    guard preview || current.compare(target, options: .numeric) == .orderedAscending else {
        throw Failure("已安装 \(current)，无需更新到 \(target)。")
    }
    let parent = app.deletingLastPathComponent()
    let stage = parent.appendingPathComponent(".VoxCPM2-\(UUID().uuidString)")
    try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: stage) }
    let next = stage.appendingPathComponent("VoxCPM2.app")
    try fm.copyItem(at: payload, to: next)
    for name in shared {
        let relative = "Contents/Resources/" + name
        let source = app.appendingPathComponent(relative)
        guard source.resolvingSymlinksInPath().path == source.path,
              (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            throw Failure("缺少或无法读取 \(name)，请重新安装 \(base) 完整包。")
        }
        let destination = next.appendingPathComponent(relative)
        try tool("/bin/cp", ["-cRP", source.path, destination.path])
        if name == "runtime" {
            let caches = fm.enumerator(at: destination, includingPropertiesForKeys: nil)
            while let url = caches?.nextObject() as? URL {
                if url.lastPathComponent == "__pycache__" {
                    caches?.skipDescendants()
                    try fm.removeItem(at: url)
                }
            }
        }
    }
    // Validate against the signed release, never re-sign local files.
    try tool("/usr/bin/codesign", ["--verify", "--strict", next.path])
    try checkClosed(app)
    guard renamex_np(next.path, app.path, UInt32(RENAME_SWAP)) == 0 else {
        throw Failure("无法替换应用，请确认有写入权限并使用 APFS 磁盘。")
    }
}

// Exercise the same update path on a disposable copy, never the installed app.
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--test-copy" {
    let dir = URL(fileURLWithPath: CommandLine.arguments[2]).resolvingSymlinksInPath()
    guard dir.path.hasPrefix(fm.temporaryDirectory.resolvingSymlinksInPath().path + "/") else { exit(2) }
    do { try update(dir.appendingPathComponent("VoxCPM2.app")) }
    catch { print(error.localizedDescription); exit(1) }
    exit(0)
}
let application = NSApplication.shared
application.setActivationPolicy(.regular)
application.activate(ignoringOtherApps: true)
func message(_ title: String, _ detail: String, confirm: Bool = false) -> Bool {
    let panel = NSAlert()
    panel.messageText = title
    panel.informativeText = detail
    panel.addButton(withTitle: confirm ? "开始更新" : "好")
    if confirm { panel.addButton(withTitle: "取消") }
    return panel.runModal() == .alertFirstButtonReturn
}
if message("将 VoxCPM2 更新到 \(target)", "请先退出 VoxCPM2 并结束命令行朗读。更新会复用已安装的模型，保留个人声线和设置。", confirm: true) {
    let progress = NSAlert()
    progress.messageText = "正在验证模型和更新文件…"
    progress.informativeText = "请稍候，验证通过后会自动替换旧版。"
    let bar = NSProgressIndicator(frame: NSRect(x: 0, y: 0, width: 260, height: 16))
    bar.isIndeterminate = true
    progress.accessoryView = bar
    progress.window.standardWindowButton(.closeButton)?.isEnabled = false
    progress.window.center()
    progress.window.makeKeyAndOrderFront(nil)
    bar.startAnimation(nil)
    DispatchQueue.global(qos: .userInitiated).async {
        let result = Result { try update(URL(fileURLWithPath: "/Applications/VoxCPM2.app")) }
        DispatchQueue.main.async {
            progress.window.orderOut(nil)
            switch result {
            case .success: _ = message("已更新到 \(target)", "现在可以从“应用程序”打开 VoxCPM2。")
            case .failure(let error): _ = message("未更新", error.localizedDescription)
            }
            application.terminate(nil)
        }
    }
    application.run()
}
