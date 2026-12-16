package com.joshc.netlock.dns

/**
 * Maps a search site to the host that forces safe search. The filter answers
 * the normal name with the safe host's addresses, so the browser reaches the
 * same site with safe search locked on.
 *
 * Google's safe host works for every country domain. YouTube has a moderate
 * and a strict host; the moderate one keeps most videos usable.
 */
object SafeSearch {
    private val googleHost = Regex("^(www\\.)?google\\.[a-z]{2,3}(\\.[a-z]{2})?$")

    fun rewrite(host: String): String? {
        val name = host.lowercase().removeSuffix(".")
        if (googleHost.matches(name)) return "forcesafesearch.google.com"
        return when (name) {
            "bing.com", "www.bing.com" -> "strict.bing.com"
            "youtube.com", "www.youtube.com", "m.youtube.com" ->
                "restrictmoderate.youtube.com"
            "duckduckgo.com", "www.duckduckgo.com" -> "safe.duckduckgo.com"
            else -> null
        }
    }
}
