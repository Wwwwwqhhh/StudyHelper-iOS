import Foundation
import Vision

let image = URL(fileURLWithPath: CommandLine.arguments[1])
let request = VNRecognizeTextRequest()
request.recognitionLanguages = ["zh-Hans", "en-US"]
request.recognitionLevel = .accurate
try VNImageRequestHandler(url: image).perform([request])
for item in request.results ?? [] {
    if let text = item.topCandidates(1).first { print(text.string) }
}
