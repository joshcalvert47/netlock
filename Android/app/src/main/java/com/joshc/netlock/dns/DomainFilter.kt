package com.joshc.netlock.dns

import android.content.Context
import com.joshc.netlock.data.Keywords

/**
 * Blocks a name when it or any parent domain is listed, so "example.com" also
 * covers "a.b.example.com". The list ships in assets; the parent's extra sites
 * are passed in on each query so they never need writing to disk by the service.
 *
 * A keyword filter runs first: a host name that holds a blocked word is refused
 * even when the domain itself is not listed.
 */
class DomainFilter internal constructor(
    private val base: Set<String>,
    private val allowed: Set<String>,
    private val bypass: Set<String> = emptySet(),
    private val gambling: Set<String> = emptySet()
) {
    /**
     * The extra sites and the keywords are always applied. The bundled adult
     * list is applied only while [adult] is true, and the gambling list only
     * while [gamblingOn] is true, so the VPN's URL blocker keeps working when a
     * layer is switched off.
     */
    fun blocks(
        host: String,
        extra: List<String>,
        keywords: List<String> = emptyList(),
        adult: Boolean = true,
        allowedExtra: List<String> = emptyList(),
        gamblingOn: Boolean = true
    ): Boolean {
        var name = host.lowercase().removeSuffix(".")
        if (name.isEmpty()) return false

        // The allowed name still wins, so the tunnel's own resolver and the
        // app store install hosts stay reachable even if a keyword matches
        // part of their name.
        if (isAllowed(name)) return false
        if (isAllowedExtra(name, allowedExtra)) return false
        if (Keywords.blocked(name, keywords)) return true

        while (true) {
            // An allowed name wins over a blocked parent: the tunnel's own
            // resolver shares a domain with a public DoH endpoint on the list.
            if (isAllowed(name)) return false
            if (isAllowedExtra(name, allowedExtra)) return false
            if (bypass.contains(name)) return true
            if (extra.contains(name)) return true
            if (adult && base.contains(name)) return true
            if (gamblingOn && gambling.contains(name)) return true

            val dot = name.indexOf('.')
            if (dot < 0) return false
            name = name.substring(dot + 1)
            if (name.isEmpty()) return false
        }
    }

    /** True when the name or any parent domain is on the parent's allow list. */
    private fun isAllowedExtra(host: String, allowedExtra: List<String>): Boolean {
        if (allowedExtra.isEmpty()) return false
        var name = host
        while (true) {
            if (allowedExtra.contains(name)) return true
            val dot = name.indexOf('.')
            if (dot < 0) return false
            name = name.substring(dot + 1)
            if (name.isEmpty()) return false
        }
    }

    /** True when the name or any parent domain is on the allow list. */
    private fun isAllowed(host: String): Boolean {
        var name = host
        while (true) {
            if (allowed.contains(name)) return true
            val dot = name.indexOf('.')
            if (dot < 0) return false
            name = name.substring(dot + 1)
            if (name.isEmpty()) return false
        }
    }

    companion object {
        /**
         * App store hosts always pass, so the filter never blocks app
         * downloads. Google Play on Android and the Apple App Store hosts are
         * both listed; the parent's install block is the only control that
         * should stop installs.
         */
        val installDomains: Set<String> = setOf(
            "play.google.com",
            "play.googleapis.com",
            "android.clients.google.com",
            "dl.google.com",
            "apps.apple.com",
            "itunes.apple.com",
            "mzstatic.com",
            "appstore.apple.com",
            "storekit.apple.com",
            "aaplimg.com"
        )

        /**
         * Public encrypted-DNS endpoints, blocked by name. Android protects no
         * DNS the way a tunnel does, so this is what stops an app from switching
         * to its own resolver by hostname. A hard-coded IP still gets through.
         */
        val bypass: Set<String> = setOf(
            "dns.google",
            "dns.google.com",
            "dns64.dns.google",
            "cloudflare-dns.com",
            "mozilla.cloudflare-dns.com",
            "one.one.one.one",
            "1dot1dot1dot1.cloudflare-dns.com",
            "dns.quad9.net",
            "dns9.quad9.net",
            "doh.quad9.net",
            "doh.opendns.com",
            "doh.cleanbrowsing.org",
            "dns.cleanbrowsing.org",
            "dns.adguard.com",
            "dns.adguard-dns.com",
            "doh.adguard-dns.com",
            "dns.nextdns.io",
            "doh.nextdns.io",
            "doh.mullvad.net",
            "dns.mullvad.net",
            "doh.controld.com",
            "dns.controld.com",
            "doh.libredns.gr",
            "doh.dns.sb",
            "doh.applied-privacy.net",
            "doh.ffmuc.net",
            "doh.digitale-gesellschaft.ch",
            "dnsforge.de",
            "doh.dnsforge.de",
            "dns.alidns.com",
            "doh.alidns.com",
            "doh.pub",
            "dot.pub",
            "doh.360.cn",
            "doh.bunny.net",
            "dns0.eu",
            "zero.dns0.eu",
            "public.dns.iij.jp"
        )

        fun load(context: Context, allowed: List<String>): DomainFilter {
            val base = HashSet<String>(90_000)
            context.assets.open("blocklist.txt").bufferedReader().useLines { lines ->
                for (line in lines) {
                    val trimmed = line.trim()
                    if (trimmed.isNotEmpty() && !trimmed.startsWith("#")) {
                        base.add(trimmed.lowercase())
                    }
                }
            }
            val gambling = HashSet<String>(25_000)
            context.assets.open("gambling.txt").bufferedReader().useLines { lines ->
                for (line in lines) {
                    val trimmed = line.trim()
                    if (trimmed.isNotEmpty() && !trimmed.startsWith("#")) {
                        gambling.add(trimmed.lowercase())
                    }
                }
            }
            return DomainFilter(
                base = base,
                allowed = allowed.map { it.lowercase() }.toSet() + installDomains,
                bypass = bypass,
                gambling = gambling
            )
        }
    }
}
