package com.joshc.netlock.parent

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Apps
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.shape.RoundedCornerShape
import com.joshc.netlock.ui.SymbolTile
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import java.util.Collections

/**
 * Resolves child app names and icons on this parent phone only.
 *
 * Order: an app installed on this phone (PackageManager), then a small disk and
 * memory cache, then the public Apple App Store lookup for iOS bundle ids, then
 * the Play Store page for Android package names. The family server never gets
 * icon data or lookups, so no extra KV writes happen.
 */
object AppMetadataStore {
    private val knownNames: Map<String, String> = mapOf(
        "com.apple.AppStore" to "App Store",
        "com.apple.mobilesafari" to "Safari",
        "com.apple.MobileSMS" to "Messages",
        "com.apple.mobilemail" to "Mail",
        "com.apple.mobilephone" to "Phone",
        "com.apple.Maps" to "Maps",
        "com.apple.camera" to "Camera",
        "com.apple.mobileslideshow" to "Photos",
        "com.apple.Music" to "Music",
        "com.apple.tv" to "TV",
        "com.apple.podcasts" to "Podcasts",
        "com.apple.news" to "News",
        "com.apple.stocks" to "Stocks",
        "com.apple.weather" to "Weather",
        "com.apple.reminders" to "Reminders",
        "com.apple.mobilenotes" to "Notes",
        "com.apple.mobilecal" to "Calendar",
        "com.apple.MobileAddressBook" to "Contacts",
        "com.apple.facetime" to "FaceTime",
        "com.apple.iBooks" to "Books",
        "com.apple.shortcuts" to "Shortcuts",
        "com.apple.Health" to "Health",
        "com.apple.Fitness" to "Fitness",
        "com.apple.Watch" to "Watch",
        "com.apple.Passbook" to "Wallet",
        "com.apple.measure" to "Measure",
        "com.apple.compass" to "Compass",
        "com.apple.VoiceMemos" to "Voice Memos",
        "com.apple.mobiletimer" to "Clock",
        "com.apple.calculator" to "Calculator",
        "com.apple.Home" to "Home",
        "com.apple.DocumentsApp" to "Files",
        "com.apple.FindMy" to "Find My",
        "com.apple.Preferences" to "Settings",
        "com.google.chrome.ios" to "Chrome",
        "org.mozilla.ios.Firefox" to "Firefox",
        "org.mozilla.ios.Focus" to "Firefox Focus",
        "com.microsoft.msedge" to "Edge",
        "com.brave.ios.browser" to "Brave",
        "com.duckduckgo.mobile.ios" to "DuckDuckGo",
        "com.opera.OperaTouch" to "Opera",
        "com.ecosia.ecosiaapp" to "Ecosia",
        "com.vivaldi.Vivaldi" to "Vivaldi",
        "company.thebrowser.ArcMobile" to "Arc",
        "com.zhiliaoapp.musically" to "TikTok",
        "com.burbn.instagram" to "Instagram",
        "com.facebook.Facebook" to "Facebook",
        "com.facebook.Messenger" to "Messenger",
        "com.google.ios.youtube" to "YouTube",
        "com.google.YouTube" to "YouTube",
        "com.spotify.client" to "Spotify",
        "com.netflix.Netflix" to "Netflix",
        "com.snapchat.client.snapchat" to "Snapchat",
        "net.whatsapp.WhatsApp" to "WhatsApp",
        "com.whatsapp.WhatsApp" to "WhatsApp",
        "org.telegram.TelegramHD" to "Telegram",
        "com.discord.Discord" to "Discord",
        "com.reddit.Reddit" to "Reddit",
        "com.roblox.robloxmobile" to "Roblox",
        "com.mojang.minecraftpe" to "Minecraft",
    )

    private val icons = mutableStateMapOf<String, ImageBitmap>()
    private val displayNames = mutableStateMapOf<String, String>()
    private val failedIds: MutableSet<String> = Collections.synchronizedSet(mutableSetOf())
    private val inFlight: MutableSet<String> = Collections.synchronizedSet(mutableSetOf())

    fun displayName(id: String, reported: String): String {
        val trimmed = reported.trim()
        if (!looksLikeId(trimmed, id)) return trimmed
        knownNames[id]?.let { return it }
        displayNames[id]?.takeIf { it.isNotBlank() }?.let { return it }
        return cleanedName(id)
    }

    fun icon(id: String): ImageBitmap? = icons[id]

    suspend fun ensureLoaded(context: Context, id: String) {
        val cleanId = id.trim()
        if (cleanId.isEmpty()) return
        if (icons.containsKey(cleanId) || failedIds.contains(cleanId)) return
        if (!inFlight.add(cleanId)) return
        try {
            val (name, bitmap) = withContext(Dispatchers.IO) {
                resolve(context.applicationContext, cleanId)
            }
            if (!name.isNullOrBlank()) displayNames[cleanId] = name
            if (bitmap != null) {
                icons[cleanId] = bitmap.asImageBitmap()
            } else {
                failedIds.add(cleanId)
            }
        } catch (_: Throwable) {
            failedIds.add(cleanId)
        } finally {
            inFlight.remove(cleanId)
        }
    }

    suspend fun prefetch(context: Context, ids: List<String>) {
        val pending = ids.asSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .distinct()
            .filter { !icons.containsKey(it) && !failedIds.contains(it) }
            .take(80)
            .toList()
        if (pending.isEmpty()) return
        // Small batches keep network use modest and the UI responsive.
        for (chunk in pending.chunked(6)) {
            coroutineScope {
                chunk.forEach { id ->
                    launch { ensureLoaded(context, id) }
                }
            }
        }
    }

    private fun looksLikeId(value: String, id: String): Boolean {
        if (value.isEmpty()) return true
        if (value.equals(id, ignoreCase = true)) return true
        // Only a compact lower-case reverse-DNS string is an identifier. Real
        // app names can hold dots too, like "1.1.1.1" or "P.I.G.".
        if (value.contains('.') && !value.contains(' ') && value == value.lowercase()) {
            return Regex("^[a-z][a-z0-9_]*(\\.[a-z0-9_]+)+$").matches(value)
        }
        return false
    }

    private fun cleanedName(id: String): String {
        val last = id.substringAfterLast('.').ifBlank { id }
        val spaced = last
            .replace(Regex("([a-z0-9])([A-Z])"), "$1 $2")
            .replace('_', ' ')
            .trim()
        val words = spaced.split(' ').filter { it.isNotEmpty() }.map { word ->
            word.replaceFirstChar { it.uppercase() }
        }
        return words.joinToString(" ").ifBlank { "App" }
    }

    private fun cacheDir(context: Context): File {
        val dir = File(context.cacheDir, "netlock-app-meta")
        if (!dir.exists()) dir.mkdirs()
        return dir
    }

    private fun cacheKey(id: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(id.toByteArray())
        return digest.joinToString("") { "%02x".format(it) }.take(32)
    }

    private fun resolve(context: Context, id: String): Pair<String?, Bitmap?> {
        // 1. Installed on this parent phone: fast and exact.
        try {
            val pm = context.packageManager
            val info = pm.getApplicationInfo(id, 0)
            val label = pm.getApplicationLabel(info).toString().trim().ifEmpty { null }
            val drawable = try {
                pm.getApplicationIcon(info)
            } catch (_: Throwable) {
                null
            }
            val bitmap = drawable?.let { drawableToBitmap(it) }
            if (bitmap != null) {
                return (label ?: knownNames[id]) to bitmap
            }
        } catch (_: Throwable) {
            // Not installed here. Try cache and network below.
        }

        val dir = cacheDir(context)
        val key = cacheKey(id)
        val nameFile = File(dir, "$key.name")
        val iconFile = File(dir, "$key.png")
        val cachedRaw = if (nameFile.exists()) nameFile.readText().trim().ifEmpty { null } else null
        // Older builds cached the raw Google Play page title, like
        // "App Name - Apps on Google Play". Clean it and fix the cache file.
        val cachedName = cleanPlayTitle(cachedRaw)
        if (cachedName != null && cachedName != cachedRaw) {
            try {
                nameFile.writeText(cachedName)
            } catch (_: Throwable) {
                // A cache write failure must not hide the name.
            }
        }
        val cachedIcon = if (iconFile.exists()) BitmapFactory.decodeFile(iconFile.path) else null
        if (cachedIcon != null) {
            return (cachedName ?: knownNames[id]) to cachedIcon
        }

        var name: String? = cachedName ?: knownNames[id]
        var bitmap: Bitmap? = null

        // 2. Apple App Store lookup works for iOS bundle ids.
        if (id.contains('.') && !id.startsWith("com.android.")) {
            val apple = lookupApple(id)
            if (apple != null) {
                apple.first?.takeIf { it.isNotBlank() }?.let { name = it }
                apple.second?.takeIf { it.isNotBlank() }?.let { bitmap = downloadBitmap(it) }
            }
        }

        // 3. Play Store page for Android package names (and anything Apple missed).
        if (bitmap == null && !id.startsWith("com.apple.") && !id.startsWith("com.joshc.")) {
            val play = lookupPlay(id)
            if (play != null) {
                val playName = play.first
                if ((name.isNullOrBlank() || looksLikeId(name ?: "", id)) && !playName.isNullOrBlank()) {
                    name = playName
                }
                play.second?.takeIf { it.isNotBlank() }?.let { bitmap = downloadBitmap(it) }
            }
        }

        if (bitmap != null) {
            val scaled = scaleBitmap(bitmap, 128)
            try {
                iconFile.outputStream().use { out ->
                    scaled.compress(Bitmap.CompressFormat.PNG, 100, out)
                }
                if (!name.isNullOrBlank()) nameFile.writeText(name)
            } catch (_: Throwable) {
                // A cache write failure must not hide the icon.
            }
            return name to scaled
        }
        if (!name.isNullOrBlank()) {
            try {
                nameFile.writeText(name)
            } catch (_: Throwable) {
            }
        }
        return name to null
    }

    private fun lookupApple(id: String): Pair<String?, String?>? {
        val encoded = URLEncoder.encode(id, "UTF-8")
        val body = readText(
            "https://itunes.apple.com/lookup?bundleId=$encoded&entity=software&limit=1&country=US",
            120_000
        ) ?: return null
        return try {
            val results = JSONObject(body).optJSONArray("results") ?: return null
            if (results.length() == 0) return null
            val first = results.getJSONObject(0)
            val returnedId = first.optString("bundleId")
            if (returnedId.isNotEmpty() && !returnedId.equals(id, ignoreCase = true)) return null
            val name = first.optString("trackName").takeIf { it.isNotBlank() && it != "null" }
            val art = first.optString("artworkUrl512").takeIf { it.startsWith("http") }
                ?: first.optString("artworkUrl100").takeIf { it.startsWith("http") }
            name to art
        } catch (_: Throwable) {
            null
        }
    }

    private fun lookupPlay(id: String): Pair<String?, String?>? {
        val encoded = URLEncoder.encode(id, "UTF-8")
        val html = readText(
            "https://play.google.com/store/apps/details?id=$encoded&hl=en&gl=US",
            300_000
        ) ?: return null
        val image = firstMeta(html, "og:image")?.let { decodeHtml(it) }
            ?.replace("\\u003d", "=")
            ?.replace("\\u0026", "&")
        val title = firstMeta(html, "og:title")?.let { decodeHtml(it) }
            ?: Regex("<title>([^<]+)</title>").find(html)?.groupValues?.getOrNull(1)?.let { decodeHtml(it) }
        if (image.isNullOrBlank() && title.isNullOrBlank()) return null
        return cleanPlayTitle(title) to image
    }

    /// Google Play writes its page title as "App Name - Apps on Google Play".
    private fun cleanPlayTitle(raw: String?): String? {
        val text = raw?.trim() ?: return null
        val suffixes = listOf(
            " - Apps on Google Play",
            " - Google Play",
            " - Play Store"
        )
        for (suffix in suffixes) {
            if (text.endsWith(suffix)) {
                val name = text.removeSuffix(suffix).trim()
                if (name.isNotEmpty()) return name
            }
        }
        return text
    }

    private fun firstMeta(html: String, property: String): String? {
        val escaped = Regex.escape(property)
        val patternOne = Regex(
            "<meta[^>]+(?:property|name)=[\"']$escaped[\"'][^>]+content=[\"']([^\"']+)[\"']",
            RegexOption.IGNORE_CASE
        )
        val patternTwo = Regex(
            "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+(?:property|name)=[\"']$escaped[\"']",
            RegexOption.IGNORE_CASE
        )
        return patternOne.find(html)?.groupValues?.getOrNull(1)
            ?: patternTwo.find(html)?.groupValues?.getOrNull(1)
    }

    private fun decodeHtml(text: String): String = text
        .replace("&amp;", "&")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&#x27;", "'")
        .replace("&apos;", "'")
        .replace("&nbsp;", " ")
        .replace("&lt;", "<")
        .replace("&gt;", ">")

    private fun readText(url: String, maxBytes: Int): String? {
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 5000
                readTimeout = 7000
                instanceFollowRedirects = true
                setRequestProperty(
                    "User-Agent",
                    "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Mobile Safari/537.36"
                )
                setRequestProperty("Accept-Language", "en-US,en;q=0.9")
            }
            if (connection.responseCode !in 200..299) return null
            connection.inputStream.bufferedReader(Charsets.UTF_8).use { reader ->
                val builder = StringBuilder()
                val buffer = CharArray(4096)
                var total = 0
                while (total < maxBytes) {
                    val read = reader.read(buffer)
                    if (read <= 0) break
                    val allow = minOf(read, maxBytes - total)
                    builder.append(buffer, 0, allow)
                    total += allow
                }
                builder.toString()
            }
        } catch (_: Throwable) {
            null
        } finally {
            connection?.disconnect()
        }
    }

    private fun downloadBitmap(url: String): Bitmap? {
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 5000
                readTimeout = 7000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 14) Netlock/1.0")
            }
            if (connection.responseCode !in 200..299) return null
            connection.inputStream.use { stream -> BitmapFactory.decodeStream(stream) }
        } catch (_: Throwable) {
            null
        } finally {
            connection?.disconnect()
        }
    }

    private fun drawableToBitmap(drawable: Drawable): Bitmap? {
        if (drawable is BitmapDrawable) {
            drawable.bitmap?.let { return it }
        }
        val width = drawable.intrinsicWidth.takeIf { it > 0 } ?: 128
        val height = drawable.intrinsicHeight.takeIf { it > 0 } ?: 128
        val bitmap = Bitmap.createBitmap(
            width.coerceIn(1, 256),
            height.coerceIn(1, 256),
            Bitmap.Config.ARGB_8888
        )
        val canvas = Canvas(bitmap)
        drawable.setBounds(0, 0, canvas.width, canvas.height)
        drawable.draw(canvas)
        return bitmap
    }

    private fun scaleBitmap(bitmap: Bitmap, maxSize: Int): Bitmap {
        val width = bitmap.width
        val height = bitmap.height
        val largest = maxOf(width, height)
        if (largest <= maxSize) return bitmap
        val ratio = maxSize.toFloat() / largest
        return Bitmap.createScaledBitmap(
            bitmap,
            (width * ratio).toInt().coerceAtLeast(1),
            (height * ratio).toInt().coerceAtLeast(1),
            true
        )
    }
}

@Composable
fun AppIcon(id: String, tint: Color, size: Dp = 32.dp) {
    val context = LocalContext.current
    LaunchedEffect(id) { AppMetadataStore.ensureLoaded(context, id) }
    val bitmap = AppMetadataStore.icon(id)
    if (bitmap != null) {
        Image(
            bitmap = bitmap,
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = Modifier
                .size(size)
                .clip(RoundedCornerShape(size * 0.26f))
        )
    } else {
        SymbolTile(Icons.Rounded.Apps, tint, size)
    }
}

@Composable
fun rememberAppName(id: String, reported: String): String {
    val context = LocalContext.current
    LaunchedEffect(id) { AppMetadataStore.ensureLoaded(context, id) }
    return AppMetadataStore.displayName(id, reported)
}
