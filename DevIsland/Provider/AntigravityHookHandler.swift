import Foundation

struct AntigravityHookHandler: ProviderHookHandler {
    let kind: ProviderKind = .antigravity

    func providerOutput(context: ProviderHookContext) -> [String: AnyJSON]? {
        guard context.normalizedEvent == "pretooluse" else { return [:] }
        if context.decision == "pass" || context.decision == "timeout" {
            return ["decision": .string("allow")]
        }
        if context.allow {
            return ["decision": .string("auto_approve")]
        }
        return [
            "decision": .string("deny"),
            "reason": .string(context.denialMessage)
        ]
    }
}
