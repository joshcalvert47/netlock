package com.joshc.netlock.canary

import java.net.InetAddress
import java.net.UnknownHostException

/**
 * Proves the filter is working instead of trusting the VPN flag. The two hosts
 * are public DoH endpoints: Netlock's list refuses them, and Cloudflare for
 * Families resolves them. If they resolve, lookups are leaving through
 * something else.
 */
object Canary {
    enum class Result { UNKNOWN, FILTERED, LEAKING }

    private val hosts = listOf("dns.google", "one.one.one.one")

    fun run(): Result {
        // A control lookup first: offline means the canary says nothing.
        if (resolves("apple.com") != true) return Result.UNKNOWN

        var answered = false
        var attempted = false
        for (host in hosts) {
            when (resolves(host)) {
                true -> {
                    answered = true
                    attempted = true
                }

                false -> attempted = true
                null -> Unit
            }
        }

        return when {
            answered -> Result.LEAKING
            attempted -> Result.FILTERED
            else -> Result.UNKNOWN
        }
    }

    /** True when the name resolves, false when the resolver refuses it, null when untested. */
    private fun resolves(host: String): Boolean? = try {
        InetAddress.getAllByName(host)
        true
    } catch (error: UnknownHostException) {
        false
    } catch (error: Exception) {
        null
    }
}
