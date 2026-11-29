import Foundation
import SafariServices

/// Safari 延伸功能的原生端。目前所有功能都在內容腳本裡完成，這裡只回應 ping。
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: ["ok": true, "version": "0.2.0"]]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }
}
