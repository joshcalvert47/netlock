import SafariServices

/// Bridges the web extension to the app. The extension asks for the skin
/// filter switch, which lives in the App Group the app writes.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any]
        let type = message?["type"] as? String ?? ""

        let response = NSExtensionItem()
        switch type {
        case "state":
            response.userInfo = [
                SFExtensionMessageKey: ["enabled": NetlockShared.skinFilterOn]
            ]
        default:
            response.userInfo = [
                SFExtensionMessageKey: ["ok": true]
            ]
        }
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }
}
