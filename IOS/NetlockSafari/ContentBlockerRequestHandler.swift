import SafariServices

/// Handing Safari a declarative rule list is the whole extension. The code never
/// sees a URL request, which is what lets the blocker run with no server.
///
/// The bundled list holds the domain rules. The keyword rules are built from
/// the list the app and extensions share, so a word the parent adds is live
/// after the app reloads this blocker.
final class ContentBlockerRequestHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        guard let url = Self.combinedRulesURL(),
              let provider = NSItemProvider(contentsOf: url) else {
            context.completeRequest(returningItems: nil)
            return
        }

        let item = NSExtensionItem()
        item.attachments = [provider]
        context.completeRequest(returningItems: [item])
    }

    /// The bundled file is one big JSON array of domain rules. The keyword rules
    /// are serialised as their own array and the two are joined as text, so the
    /// bundled list is never parsed into objects in this extension.
    private static func combinedRulesURL() -> URL? {
        guard let bundled = Bundle.main.url(forResource: "blockerList", withExtension: "json"),
              let domainJSON = try? String(contentsOf: bundled, encoding: .utf8)
        else { return nil }

        var domains = domainJSON.trimmingCharacters(in: .whitespacesAndNewlines)
        guard domains.hasPrefix("["), domains.hasSuffix("]") else { return nil }
        domains = String(domains.dropFirst().dropLast())
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var body = domains
        // The gambling list is also bundled as its own rules array and is
        // joined only while the gambling filter is on. The flag lives in the
        // App Group, so the app's reload picks up a parent change.
        if NetlockShared.gamblingFilterOn,
           let gamblingURL = Bundle.main.url(forResource: "gamblingList", withExtension: "json"),
           let gamblingJSON = try? String(contentsOf: gamblingURL, encoding: .utf8) {
            var inner = gamblingJSON.trimmingCharacters(in: .whitespacesAndNewlines)
            if inner.hasPrefix("["), inner.hasSuffix("]") {
                inner = String(inner.dropFirst().dropLast())
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty {
                    if !body.isEmpty { body += "," }
                    body += inner
                }
            }
        }
        if let data = try? JSONSerialization.data(withJSONObject: NetlockShared.keywordRules()),
           let extra = String(data: data, encoding: .utf8),
           extra.hasPrefix("["), extra.hasSuffix("]") {
            let inner = String(extra.dropFirst().dropLast())
            if !inner.isEmpty {
                if !body.isEmpty { body += "," }
                body += inner
            }
        }

        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("netlock-blocker.json")
        do {
            try Data(("[" + body + "]").utf8).write(to: target, options: .atomic)
        } catch {
            return nil
        }
        return target
    }
}
