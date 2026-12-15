package com.joshc.netlock.data

import com.joshc.netlock.dns.DomainFilter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KeywordsTest {

    @Test
    fun normalizeKeepsOneWord() {
        assertEquals("fortnite", Keywords.normalize("  FortNite "))
        assertEquals("e621", Keywords.normalize("e621"))
        assertEquals("my-word", Keywords.normalize("my-word"))
    }

    @Test
    fun normalizeRejectsBadWords() {
        assertNull(Keywords.normalize("ab"))
        assertNull(Keywords.normalize("two words"))
        assertNull(Keywords.normalize("bad_word"))
        assertNull(Keywords.normalize("-word"))
        assertNull(Keywords.normalize("word-"))
        assertNull(Keywords.normalize("w".repeat(31)))
    }

    @Test
    fun builtInWordsBlockByName() {
        assertTrue(Keywords.blocked("www.pornhub.com", emptyList()))
        assertTrue(Keywords.blocked("cdn.sextube.example", emptyList()))
        assertTrue(Keywords.blocked("NUDES.example.com", emptyList()))
    }

    @Test
    fun builtInWordsDoNotBlockOrdinaryNames() {
        assertFalse(Keywords.blocked("sussex.gov.uk", emptyList()))
        assertFalse(Keywords.blocked("example.com", emptyList()))
        assertFalse(Keywords.blocked("bbc.co.uk", emptyList()))
    }

    @Test
    fun addedWordsBlockMore() {
        assertTrue(Keywords.blocked("fortnite.com", listOf("fortnite")))
        assertTrue(Keywords.blocked("epicfortnite.net", listOf("fortnite")))
        assertFalse(Keywords.blocked("example.com", listOf("fortnite")))
    }

    @Test
    fun defaultListIsNotEmptyAndClean() {
        assertTrue(Keywords.defaults.isNotEmpty())
        for (word in Keywords.defaults) {
            assertEquals(word, Keywords.normalize(word))
        }
    }

    @Test
    fun domainFilterChecksKeywordsBeforeTheList() {
        val filter = DomainFilter(setOf("example.com"), emptySet())
        assertTrue(filter.blocks("pornhub.com", emptyList()))
        assertTrue(filter.blocks("fortnite.com", emptyList(), listOf("fortnite")))
        assertFalse(filter.blocks("sussex.gov.uk", emptyList()))
        assertTrue(filter.blocks("sub.example.com", emptyList()))
        assertFalse(filter.blocks("cloudflare-dns.com", emptyList()))
    }

    @Test
    fun allowedNameStillWinsOverAKeyword() {
        val filter = DomainFilter(emptySet(), setOf("family.nude-dns.example"))
        assertFalse(filter.blocks("family.nude-dns.example", emptyList()))
        assertTrue(filter.blocks("other.nude-dns.example", emptyList()))
    }
}
