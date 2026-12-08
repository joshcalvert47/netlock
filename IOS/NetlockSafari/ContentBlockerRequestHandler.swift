import SafariServices

/// Handing Safari a declarative rule list is the whole extension. The code never
/// sees a URL request, which is what lets the blocker run with no server.
final class ContentBlockerRequestHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        guard let url = Bundle.main.url(forResource: "blockerList", withExtension: "json"),
              let provider = NSItemProvider(contentsOf: url) else {
            context.completeRequest(returningItems: nil)
            return
        }

        let item = NSExtensionItem()
        item.attachments = [provider]
        context.completeRequest(returningItems: [item])
    }
}
