import Foundation

/// Canonical audit rendering of a JSON-contract value, shared by every Bridge
/// projection that surfaces raw model fields as text: strings stay verbatim,
/// integral doubles lose their trailing `.0`, booleans spell out, and anything
/// else serializes. The null spelling is the one real difference between the
/// consumers — the rewrite diff says "null", the basis table hides absent
/// values — so it stays at the call site.
enum AgentAuditValueText {
    static func render(_ value: JSONValue, null: String) -> String {
        if value.isNull { return null }
        if let text = value.stringValue { return text }
        if let number = value.doubleValue {
            if number.isFinite, number == number.rounded(), abs(number) < 1e15 {
                return String(Int(number))
            }
            return String(number)
        }
        if let flag = value.boolValue { return flag ? "true" : "false" }
        return value.serialized()
    }
}
