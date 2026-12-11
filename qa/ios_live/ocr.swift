import Foundation
import Vision
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = ["zh-Hans", "en-US"]
request.usesLanguageCorrection = false
try VNImageRequestHandler(url: URL(fileURLWithPath: CommandLine.arguments[1])).perform([request])
var labels = [[String: Any]]()
for obs in request.results ?? [] {
    guard let text = obs.topCandidates(1).first?.string else { continue }
    let r = obs.boundingBox
    labels.append(["text":text, "x":r.midX, "y":1-r.midY])
}
let data = try JSONSerialization.data(withJSONObject: labels)
print(String(data:data, encoding:.utf8)!)
