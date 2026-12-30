package com.joshc.netlock.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import com.joshc.netlock.MainActivity
import com.joshc.netlock.R
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule
import com.joshc.netlock.dns.DnsProxyUpstream
import com.joshc.netlock.dns.DohClient
import com.joshc.netlock.dns.DomainFilter
import com.joshc.netlock.dns.Ipv4
import java.net.InetAddress

/**
 * The DNS filter. Only the resolver's own address is routed into the tunnel, so
 * every other packet keeps its normal path and filtering costs no throughput.
 */
class FilterVpnService : VpnService() {

    companion object {
        const val ACTION_START = "com.joshc.netlock.START"
        const val ACTION_PAUSE = "com.joshc.netlock.PAUSE"
        const val ACTION_STOP = "com.joshc.netlock.STOP"
        const val ACTION_RESTART = "com.joshc.netlock.RESTART"

        const val DOH_HOST = "family.cloudflare-dns.com"

        private const val CHANNEL = "filter"
        private const val NOTIFICATION_ID = 1
        private const val REVOKED_ID = 2

        /** How often the service checks whether the VPN slot is free again. */
        private const val RECONNECT_MS = 1000L

        /** Reserved for the tunnel. It never collides with a real network. */
        private const val CLIENT = "10.111.222.1"
        private const val SERVER = "10.111.222.2"
        private const val FALLBACK_IP = "1.1.1.3"

        /** The same pair over IPv6, for a network with no IPv4 at all. */
        private const val CLIENT6 = "fd11:222::1"
        private const val SERVER6 = "fd11:222::2"
        private const val FALLBACK_IP6 = "2606:4700:4700::1113"
        private const val FALLBACK_IP_ALT = "1.1.1.2"
        private const val FALLBACK_IP6_ALT = "2606:4700:4700::1112"

        fun start(context: Context) {
            val intent = Intent(context, FilterVpnService::class.java).setAction(ACTION_START)
            context.startForegroundService(intent)
        }

        fun pause(context: Context) {
            context.startService(Intent(context, FilterVpnService::class.java).setAction(ACTION_PAUSE))
        }

        fun stop(context: Context) {
            context.startService(Intent(context, FilterVpnService::class.java).setAction(ACTION_STOP))
        }

        fun restart(context: Context) {
            context.startService(Intent(context, FilterVpnService::class.java).setAction(ACTION_RESTART))
        }
    }

    private var tun: ParcelFileDescriptor? = null
    private var proxy: DnsProxy? = null
    private val handler = Handler(Looper.getMainLooper())

    /** True while the service stays up and waits for the VPN slot to free. */
    private var waiting = false

    private val retry = object : Runnable {
        override fun run() {
            if (!waiting) return
            if (!Prefs.wanted || Prefs.paused) {
                stopReconnect()
                stopFilter()
                stopSelf()
                return
            }
            startFilter()
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PAUSE -> {
                Prefs.paused = true
                Prefs.wanted = true
                stopReconnect()
                Reconnect.cancel(this)
                EventLog.log("filter", "Filter paused for another VPN")
                stopFilter()
                com.joshc.netlock.widget.NetlockWidget.update(this)
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_STOP -> {
                Prefs.wanted = false
                Prefs.paused = false
                stopReconnect()
                Reconnect.cancel(this)
                EventLog.log("filter", "Filter turned off")
                stopFilter()
                com.joshc.netlock.widget.NetlockWidget.update(this)
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_RESTART -> {
                Prefs.paused = false
                stopReconnect()
                stopFilter()
                startFilter()
                return START_STICKY
            }

            else -> {
                Prefs.paused = false
                startFilter()
            }
        }
        return START_STICKY
    }

    private fun startFilter(): Boolean {
        if (tun != null) return true
        if (!waiting) startForegroundNow()

        val descriptor = try {
            val builder = Builder()
                .setSession("Netlock")
                .setMtu(1400)
                .addAddress(CLIENT, 32)
                .addDnsServer(SERVER)
                .addAddress(CLIENT6, 128)
                .addDnsServer(SERVER6)
            builder.addRoute(SERVER, 32)
            builder.addRoute(SERVER6, 128)
            builder.establish()
        } catch (error: Exception) {
            null
        }

        if (descriptor == null) {
            // Consent was withdrawn, or another VPN holds the only slot. If the
            // filter was already on, keep trying: the other VPN may still have
            // its hour.
            val reclaiming = Prefs.wanted || Prefs.revoked
            if (reclaiming && !Prefs.paused) {
                Prefs.revoked = true
                FilterState.setRevoked(true)
                waitForSlot()
            } else {
                EventLog.log("filter", "Could not start: consent refused or another VPN holds the slot")
                Prefs.wanted = false
                stopReconnect()
                stopFilter()
                stopSelf()
            }
            return false
        }

        stopReconnect()
        tun = descriptor
        val filter = DomainFilter.load(this, listOf(DOH_HOST))
        proxy = DnsProxy(
            tun = descriptor,
            filter = filter,
            dohHost = DOH_HOST,
            dohAddress = Ipv4.address(FALLBACK_IP),
            dohAddress6 = try {
                InetAddress.getByName(FALLBACK_IP6).address
            } catch (error: Exception) {
                ByteArray(0)
            },
            adultFilter = { Prefs.adultFilter },
            gamblingFilter = { Prefs.gamblingFilter },
            safeSearch = { Prefs.safeSearch },
            upstream = DohClient(
                endpoint = DnsProxyUpstream.endpoint(),
                fallbacks = fallbackServers(),
                protectSocket = { socket -> protect(socket) },
                protectDatagram = { socket -> protect(socket) }
            )
        ).also { it.start() }

        Schedule.arm(this)
        Reconnect.cancel(this)
        Prefs.wanted = true
        Prefs.paused = false
        Prefs.revoked = false
        FilterState.setRevoked(false)
        FilterState.setRunning(true)
        getSystemService(NotificationManager::class.java).cancel(REVOKED_ID)
        startForegroundNow()
        EventLog.log("filter", "Filter started")
        return true
    }

    /**
     * Keeps the service alive in the foreground and checks for a free VPN slot
     * every second. Android gives no callback when the other VPN is turned off,
     * so this is what takes the slot back at once instead of waiting for the
     * app to be opened.
     */
    private fun waitForSlot() {
        if (!waiting) {
            waiting = true
            EventLog.log("filter", "Another VPN holds the slot. Will try again.")
        }
        startForegroundWaiting()
        handler.removeCallbacks(retry)
        handler.postDelayed(retry, RECONNECT_MS)
    }

    private fun stopReconnect() {
        waiting = false
        handler.removeCallbacks(retry)
    }

    /**
     * The resolver IPs to try after DoH: Cloudflare's family pair first, then
     * the DNS servers of the network under the tunnel. Networks that block
     * DoH and outside DNS still allow their own resolver, so filtering keeps
     * working there.
     */
    private fun fallbackServers(): List<InetAddress> {
        val servers = mutableListOf<InetAddress>()
        for (ip in listOf(FALLBACK_IP, FALLBACK_IP_ALT, FALLBACK_IP6, FALLBACK_IP6_ALT)) {
            try {
                servers.add(InetAddress.getByName(ip))
            } catch (error: Exception) {
                // Skip a family this phone cannot use.
            }
        }
        servers.addAll(underlyingDnsServers())
        return servers
    }

    /** DNS servers of the first real network below this VPN. */
    private fun underlyingDnsServers(): List<InetAddress> {
        val manager = getSystemService(ConnectivityManager::class.java) ?: return emptyList()
        val networks = buildList {
            manager.activeNetwork?.let(::add)
            addAll(manager.allNetworks ?: emptyArray())
        }
        for (network in networks) {
            val caps = manager.getNetworkCapabilities(network) ?: continue
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
            if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) continue
            val properties = manager.getLinkProperties(network) ?: continue
            val dns = properties.dnsServers.filter { it.address != null && it.address.isNotEmpty() }
            if (dns.isNotEmpty()) return dns
        }
        return emptyList()
    }

    private fun stopFilter() {
        proxy?.shutdown()
        proxy = null
        tun?.close()
        tun = null
        FilterState.reset()
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    override fun onDestroy() {
        stopReconnect()
        stopFilter()
        super.onDestroy()
    }

    /**
     * The system calls this when another VPN app takes the one VPN slot. With
     * Allow other VPNs on, let it run for one hour and then try to take the
     * slot back. When off, keep the service up and take the slot back the
     * moment it is free.
     */
    override fun onRevoke() {
        super.onRevoke()
        Prefs.revoked = true
        Prefs.wanted = true
        FilterState.setRevoked(true)
        if (!Prefs.paused && !Prefs.allowOtherVPN) {
            // Stay in the foreground and poll instead of stopping: the system
            // gives no callback when the other VPN is turned off, and a restart
            // from the background can be refused.
            proxy?.shutdown()
            proxy = null
            tun?.close()
            tun = null
            FilterState.reset()
            notifyRevoked()
            EventLog.log("takeover", "Another VPN took the connection. Netlock is reconnecting.")
            startForegroundWaiting()
            waiting = true
            handler.removeCallbacks(retry)
            handler.post(retry)
            return
        }
        stopReconnect()
        stopFilter()
        if (!Prefs.paused) {
            Reconnect.scheduleIn(this, Reconnect.HOUR_MS)
            EventLog.log("takeover", "Another VPN took the connection. Netlock reconnects in 1 hour.")
        } else {
            EventLog.log("takeover", "Another VPN took the connection")
        }
        notifyRevoked()
        stopSelf()
    }

    // MARK: - Notification

    private fun startForegroundNow() {
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    getString(R.string.filter_channel),
                    NotificationManager.IMPORTANCE_LOW
                )
            )
        }

        // One action, and it opens the app: turning the filter off or pausing it
        // has to pass the parent PIN, and a notification button would skip it.
        val notification = notificationBuilder()
            .setContentText(getString(R.string.filter_running))
            .setOngoing(true)
            .addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(this, android.R.drawable.ic_menu_view),
                    "Open Netlock",
                    PendingIntent.getActivity(
                        this,
                        0,
                        Intent(this, MainActivity::class.java),
                        PendingIntent.FLAG_IMMUTABLE
                    )
                ).build()
            )
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    /** Foreground while waiting for the VPN slot, so the wait is visible and
     *  the service is not stopped in the background. */
    private fun startForegroundWaiting() {
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    getString(R.string.filter_channel),
                    NotificationManager.IMPORTANCE_LOW
                )
            )
        }
        val notification = notificationBuilder()
            .setContentText(getString(R.string.notify_other_vpn_text_off))
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun notifyRevoked() {
        val notification = notificationBuilder()
            .setContentTitle(getString(R.string.notify_other_vpn_title))
            .setContentText(
                when {
                    Prefs.paused -> getString(R.string.notify_other_vpn_paused)
                    Prefs.allowOtherVPN -> getString(R.string.notify_other_vpn_text)
                    else -> getString(R.string.notify_other_vpn_text_off)
                }
            )
            .setOngoing(false)
            .build()
        getSystemService(NotificationManager::class.java).notify(REVOKED_ID, notification)
    }

    private fun notificationBuilder(): Notification.Builder {
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Builder(this, CHANNEL)
            .setContentTitle(getString(R.string.app_name))
            .setContentIntent(open)
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setCategory(Notification.CATEGORY_SERVICE)
    }
}
