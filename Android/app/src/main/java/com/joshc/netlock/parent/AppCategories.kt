package com.joshc.netlock.parent

/** App groups a parent can block together from the installed app list. */
enum class ParentAppCategory(val label: String, val ids: List<String>, val words: List<String>) {
    GAMES(
        label = "Games",
        ids = listOf(
            "com.roblox.client", "com.mojang.minecraftpe", "com.supercell.clashroyale",
            "com.supercell.clashofclans", "com.supercell.brawlstars", "com.nianticlabs.pokemongo",
            "com.imangi.templerun2", "com.kiloo.subwaysurf", "com.king.candycrushsaga",
            "com.epicgames.fortnite", "com.innersloth.spacemafia", "com.ea.games.r3_row"
        ),
        words = listOf("game", "minecraft", "roblox", "clash", "pokemon", "subway surf", "candy crush", "fortnite", "among us", "brawl")
    ),
    SOCIAL(
        label = "Social apps",
        ids = listOf(
            "com.zhiliaoapp.musically", "com.instagram.android", "com.facebook.katana",
            "com.facebook.orca", "com.snapchat.android", "com.whatsapp", "org.telegram.messenger",
            "com.discord", "com.reddit.frontpage", "com.pinterest", "com.twitter.android",
            "com.atebits.Tweetie2", "com.burbn.instagram"
        ),
        words = listOf("tiktok", "instagram", "facebook", "messenger", "snapchat", "whatsapp", "telegram", "discord", "reddit", "pinterest", "twitter")
    ),
    VIDEO(
        label = "Video apps",
        ids = listOf(
            "com.google.android.youtube", "com.google.ios.youtube", "com.netflix.mediaclient",
            "tv.twitch.android.app", "com.disney.disneyplus", "com.amazon.avod.thirdpartyclient",
            "com.hulu.plus", "com.spotify.music", "com.spotify.client"
        ),
        words = listOf("youtube", "netflix", "twitch", "disney", "prime video", "hulu", "spotify", "video")
    );

    fun matches(app: InstalledApp): Boolean {
        val id = app.id.lowercase()
        val name = app.name.lowercase()
        if (ids.any { it.equals(app.id, ignoreCase = true) || id.startsWith(it.lowercase() + ".") || id.contains(it.lowercase()) }) return true
        return words.any { name.contains(it) || id.contains(it.replace(" ", "")) }
    }
}

fun appsInCategory(apps: List<InstalledApp>, category: ParentAppCategory): List<InstalledApp> =
    apps.filter { category.matches(it) }.distinctBy { it.id }
