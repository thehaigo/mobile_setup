package com.example.template_app

import androidx.activity.ComponentActivity
import org.json.JSONObject

class BaselineProbePlugin : MobilePlugin {
    override fun invoke(activity: ComponentActivity, action: String, input: JSONObject, completion: (JSONObject) -> Unit) {
        val nonce = input.optString("nonce")
        if (action != "echo" || nonce.isEmpty()) {
            completion(JSONObject().put("status", "error").put("code", "invalid_request"))
            return
        }
        completion(JSONObject().put("status", "ok").put("value", JSONObject().put("platform", "android").put("nonce", nonce)))
    }
}
