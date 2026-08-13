import Foundation

/// Stage2Normalizer only needs the canonical probability-kind label. The
/// prediction-evaluation module that owns the wider vocabulary is out of scope.
enum ForecastMetricVocabulary {
    static let modelForecastProbability = "Model Forecast Probability"
}

/// Exact price formatter required by ReferencePlanContract, extracted from the
/// upstream presentation helper without porting the macOS presentation layer.
func formatPrice(_ value: Double?, grouped: Bool = true) -> String {
    guard let value, value.isFinite else { return "—" }
    let absolute = abs(value)
    let digits: Int
    switch absolute {
    case 1000...: digits = 2
    case 100..<1000: digits = 3
    case 1..<100: digits = 4
    default: digits = 5
    }
    var text = String(format: "%.\(digits)f", value)
    if text.contains(".") {
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
    }
    if grouped, absolute >= 10000 { text = insertAgentThousands(text) }
    return text
}

private func insertAgentThousands(_ text: String) -> String {
    let negative = text.hasPrefix("-")
    var body = negative ? String(text.dropFirst()) : text
    var fraction = ""
    if let dot = body.firstIndex(of: ".") {
        fraction = String(body[dot...])
        body = String(body[body.startIndex..<dot])
    }
    var output = ""
    for (index, character) in body.reversed().enumerated() {
        if index > 0 && index % 3 == 0 { output.append(",") }
        output.append(character)
    }
    return (negative ? "-" : "") + String(output.reversed()) + fraction
}
