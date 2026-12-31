import Foundation

/// Broad app groups the parent can block in one tap. Matching uses known
/// bundle ids and app names, so it works without extra data from the child.
enum ParentAppCategory: String, CaseIterable, Identifiable {
    case games
    case social
    case video

    var id: String { rawValue }

    var title: String {
        switch self {
        case .games: return "Games"
        case .social: return "Social apps"
        case .video: return "Video apps"
        }
    }

    var actionTitle: String {
        switch self {
        case .games: return "Block all games"
        case .social: return "Block all social apps"
        case .video: return "Block all video apps"
        }
    }

    var symbol: String {
        switch self {
        case .games: return "gamecontroller.fill"
        case .social: return "bubble.left.and.bubble.right.fill"
        case .video: return "play.rectangle.fill"
        }
    }

    private var tokens: [String] {
        switch self {
        case .games:
            return [
                "roblox", "minecraft", "clash royale", "clash of clans", "pokemon go", "pokémon go",
                "among us", "subway surfers", "candy crush", "brawl stars", "fortnite", "supercell",
                "call of duty", "pubg", "mojang", "nianticlabs.pokemongo", "epicgames", "com.roblox",
            ]
        case .social:
            return [
                "tiktok", "musically", "instagram", "facebook", "messenger", "snapchat", "whatsapp",
                "telegram", "discord", "reddit", "pinterest", "twitter", "tweetie2", " com.atebits",
                "threads", "bluesky", "signal", "bereal",
            ]
        case .video:
            return [
                "youtube", "netflix", "twitch", "disney", "prime video", "hulu", "spotify",
                "bbc iplayer", "itv", "channel 4", "my5", "channel 5",
            ]
        }
    }

    func matches(_ app: InstalledApp) -> Bool {
        let text = (app.id + " " + app.name).lowercased()
        return tokens.contains { text.contains($0.trimmingCharacters(in: .whitespaces)) }
    }
}

enum ParentAppCategorizer {
    /// One category per app, checked in this order so a game with a chat
    /// feature still counts as a game.
    static func category(for app: InstalledApp) -> ParentAppCategory? {
        for category in ParentAppCategory.allCases where category.matches(app) {
            return category
        }
        return nil
    }
}
