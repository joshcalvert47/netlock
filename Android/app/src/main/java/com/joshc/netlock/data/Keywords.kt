package com.joshc.netlock.data

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Keyword filter. The built-in words are always on: there is no switch and no
 * way to remove them. The only choice the app offers is to add more words.
 *
 * A lookup for a host name that holds a keyword is refused before it leaves the
 * phone, in every app. The built-in list is the same as the iOS app's.
 */
object Keywords {
    private const val KEY = "blockedKeywords"
    const val MAX = 50

    val defaults: List<String> = listOf(
        "adultfriendfinder", "bdsm", "blowjob", "bongacams", "brazzers",
        "camgirl", "camsex", "camwhores", "chaturbate", "childporn", "daftsex",
        "e621", "eporner", "erotic", "fansly", "fapello", "fetish", "fetlife",
        "handjob", "hentai", "hqporner", "jailbait", "livejasmin", "lolicon",
        "milf", "motherless", "nhentai", "nude", "nudes", "nudity", "onlyfans",
        "playboy", "porn", "porno", "pornhub", "pornvid", "redtube", "rule34",
        "sexcam", "sexchat", "sexting", "sextube", "sexy", "sexvid",
        "sexvideo", "shotacon", "spankbang", "stripchat", "threesome", "upskirt",
        "voyeur", "xhamster", "xnxx", "xvideo", "xvideos", "xxx", "youporn"
    )

    private lateinit var settings: android.content.SharedPreferences
    private val _flow = MutableStateFlow<List<String>>(emptyList())
    val flow: StateFlow<List<String>> = _flow

    fun init(context: Context) {
        settings = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
        _flow.value = read()
    }

    /** Words the parent added. */
    fun current(): List<String> = _flow.value

    /** The built-in words plus the parent's words. */
    fun all(): List<String> = defaults + current()

    fun add(raw: String): Boolean {
        val word = normalize(raw) ?: return false
        if (defaults.contains(word) || _flow.value.contains(word) || _flow.value.size >= MAX) {
            return false
        }
        save(_flow.value + word)
        return true
    }

    fun remove(word: String) {
        save(_flow.value.filterNot { it == word })
    }

    /** True when a host name holds a built-in keyword or one of the extra words. */
    fun blocked(host: String, extra: List<String>): Boolean {
        val name = host.lowercase()
        for (word in defaults) {
            if (name.contains(word)) return true
        }
        for (word in extra) {
            if (word.isNotEmpty() && name.contains(word)) return true
        }
        return false
    }

    /** One lowercase word of 3 to 30 letters, digits or hyphens, or null. */
    fun normalize(raw: String): String? {
        val word = raw.trim().lowercase()
        if (word.length !in 3..30) return null
        val allowed = 'a'..'z'
        if (!word.all { it in allowed || it.isDigit() || it == '-' }) return null
        if (word.startsWith('-') || word.endsWith('-')) return null
        return word
    }

    private fun save(list: List<String>) {
        settings.edit().putString(KEY, list.joinToString("\n")).apply()
        _flow.value = list
    }

    private fun read(): List<String> {
        val text = settings.getString(KEY, "") ?: ""
        val seen = LinkedHashSet<String>()
        for (line in text.lineSequence()) {
            val word = normalize(line) ?: continue
            if (defaults.contains(word)) continue
            seen.add(word)
            if (seen.size >= MAX) break
        }
        return seen.toList()
    }
}
