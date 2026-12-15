// macOS 本地 OCR：逐页识别扫描试卷，不联网、不外传图片。
// 用法：vision-ocr <图片目录> <输出目录>
// 已识别的页面会跳过，便于中断后续跑。中文与英文混排用 zh-Hans 模型；
// 同时传 en-US 与 zh-Hans 会退化成乱码，故只用 zh-Hans。
import AppKit
import Foundation
import Vision

let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let out = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let files = try FileManager.default
    .contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension.lowercased() == "png" }
    .sorted { $0.path < $1.path }

for file in files {
    let target = out.appendingPathComponent(file.deletingPathExtension().lastPathComponent + ".txt")
    if FileManager.default.fileExists(atPath: target.path) { continue }
    let started = Date()
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["zh-Hans"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(url: file).perform([request])
    let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    try text.write(to: target, atomically: true, encoding: .utf8)
    print("PAGE \(file.lastPathComponent) \(text.count) chars \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
    fflush(stdout)
}
