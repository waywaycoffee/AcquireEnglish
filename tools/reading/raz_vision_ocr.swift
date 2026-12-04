// macOS local OCR. No image or vendor credential leaves this machine.
import Foundation
import Vision
import AppKit

for path in CommandLine.arguments.dropFirst() {
    do {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(url: URL(fileURLWithPath: path))
        try handler.perform([request])
        var rows: [[String: Any]] = []
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let ns = candidate.string as NSString
            let regex = try NSRegularExpression(pattern: "\\S+")
            for match in regex.matches(in: candidate.string, range: NSRange(location: 0, length: ns.length)) {
                guard let range = Range(match.range, in: candidate.string),
                      let box = try candidate.boundingBox(for: range) else { continue }
                let r = box.boundingBox
                rows.append(["text": ns.substring(with: match.range), "line": candidate.string,
                             "confidence": candidate.confidence,
                             "box": ["x": r.minX, "y": 1-r.maxY, "w": r.width, "h": r.height]])
            }
        }
        let data = try JSONSerialization.data(withJSONObject: ["path": path, "words": rows], options: [.sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    } catch { fputs("OCR failed: \(error)\n", stderr); exit(1) }
}
