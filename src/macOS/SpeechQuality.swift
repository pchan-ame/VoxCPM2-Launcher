struct SpeechQuality {
    let flag: String
    let name: String
    let steps: Int
    let cfg: Double

    static let standard = SpeechQuality(flag: "--standard", name: "标准", steps: 10, cfg: 2.0)
    static let presets: [SpeechQuality] = [
        .init(flag: "--fast", name: "快速", steps: 7, cfg: 2.0),
        standard,
        .init(flag: "--high", name: "高质量", steps: 20, cfg: 2.0),
        .init(flag: "--extreme", name: "极致", steps: 30, cfg: 2.0),
        .init(flag: "--long", name: "长文本", steps: 15, cfg: 1.6)
    ]
}
