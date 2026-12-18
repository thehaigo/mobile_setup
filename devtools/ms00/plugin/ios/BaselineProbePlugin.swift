import Foundation

final class BaselineProbePlugin: MobilePlugin {
    func invoke(_ action: String, input: [String: Any], completion: @escaping ([String: Any]) -> Void) {
        guard action == "echo", let nonce = input["nonce"] as? String else {
            completion(["status": "error", "code": "invalid_request"])
            return
        }
        completion(["status": "ok", "value": ["platform": "ios", "nonce": nonce]])
    }
}
