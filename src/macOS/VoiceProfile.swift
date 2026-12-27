import Foundation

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
    private static let fm = FileManager.default
    func apply(to job: inout [String:Any]) {
        job["features"] = features.base64EncodedString()
        job["transcript"] = transcript
        job["prompt"] = prompt?.base64EncodedString()
        job["adapter"] = adapter?.base64EncodedString()
    }
    static let directory=fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.voxcpm2.studio").appendingPathComponent("Voices")
    var url:URL {Self.directory.appendingPathComponent(id.uuidString+".voice")}
    func stored() throws -> Voice {
        var copy=self;copy.persistent=true
        try Self.fm.createDirectory(at:Self.directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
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
