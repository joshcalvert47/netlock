package com.joshc.netlock.dns

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DomainFilterTest {
    private val filter = DomainFilter(
        base = setOf("example.com"),
        allowed = setOf("family.cloudflare-dns.com") + DomainFilter.installDomains,
        bypass = DomainFilter.bypass
    )

    @Test
    fun appStoresAreNeverBlockedByKeywordsOrTheList() {
        val keywords = listOf("play", "app", "apple", "store")
        assertFalse(filter.blocks("play.google.com", emptyList(), keywords))
        assertFalse(filter.blocks("dl.play.googleapis.com", emptyList(), keywords))
        assertFalse(filter.blocks("android.clients.google.com", emptyList(), keywords))
        assertFalse(filter.blocks("apps.apple.com", emptyList(), keywords))
        assertFalse(filter.blocks("iosapps.itunes.apple.com", emptyList(), keywords))
    }

    @Test
    fun keywordsStillBlockOtherHosts() {
        assertTrue(filter.blocks("porn.example.net", emptyList(), listOf("porn")))
        assertFalse(filter.blocks("family.cloudflare-dns.com", emptyList(), listOf("cloudflare")))
        assertTrue(filter.blocks("example.com", emptyList()))
        assertTrue(filter.blocks("family.example.com", listOf("example.com")))
    }

    @Test
    fun gamblingListAppliesOnlyWhenTheSwitchIsOn() {
        val casino = DomainFilter(
            base = emptySet(),
            allowed = DomainFilter.installDomains,
            bypass = DomainFilter.bypass,
            gambling = setOf("bet365.com")
        )
        assertTrue(casino.blocks("www.bet365.com", emptyList(), emptyList(), true, emptyList(), true))
        assertTrue(casino.blocks("bet365.com", emptyList(), emptyList(), true, emptyList(), true))
        assertFalse(casino.blocks("www.bet365.com", emptyList(), emptyList(), true, emptyList(), false))
        assertFalse(casino.blocks("www.bet365.com", emptyList(), emptyList(), true, listOf("bet365.com"), true))
    }
}
