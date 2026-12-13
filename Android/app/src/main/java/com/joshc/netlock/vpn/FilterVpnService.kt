package com.joshc.netlock.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import com.joshc.netlock.MainActivity
import com.joshc.netlock.R
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule
import com.joshc.netlock.dns.DomainFilter
import com.joshc.netlock.dns.Ipv4

/**
 * The DNS filter. Only the resolver's own address is routed into the tunnel, so
 * every other packet keeps its normal path and filtering costs no throughput.
 */
class FilterVpnService : VpnService() {

    companion object {
        const val ACTION_START = "com.joshc.netlock.START"
        const val ACTION_PAUSE = "com.joshc.netlock.PAUSE"
        const val ACTION_STOP = "com.joshc.netlock.STOP"

        const val DOH_HOST = "family.cloudflare-dns.com"

        private const val CHANNEL = "filter"
        private const val NOTIFICATION_ID = 1
        private const val REVOKED_ID = 2

        /** Reserved for the tunnel. It never collides with a real network. */
        private const val CLIENT = "10.111.222.1"
        private const val SERVER = "10.111.222.2"
        private const val FALLBACK_IP = "1.1.1.3"

        /** The same pair over IPv6, for a network with no IPv4 at all. */
        private const val CLIENT6 = "fd11:222::1"
        private const val SERVER6 = "fd11:222::2"
        private const val FALLBACK_IP6 = "2606:4700:4700::1113"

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
    }

    private var tun: ParcelFileDescriptor? = null
    private var proxy: DnsProxy? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PAUSE -> {
                Prefs.paused = true
                Prefs.wanted = true
                EventLog.log("filter", "Filter paused for another VPN")
                stopFilter()
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_STOP -> {
                Prefs.wanted = false
                Prefs.paused = false
                EventLog.log("filter", "Filter turned off")
                stopFilter()
                stopSelf()
                return START_NOT_STICKY
            }

            else -> {
                Prefs.paused = false
                startFilter()
            }
        }
        return START_STICKY
    }

    private fun startFilter() {
        if (tun != null) return
        startForegroundNow()

        val descriptor = try {
            Builder()
                .setSession("Netlock")
                .setMtu(1400)
                .addAddress(CLIENT, 32)
                .addDnsServer(SERVER)
                .addRoute(SERVER, 32)
                .addAddress(CLIENT6, 128)
                .addDnsServer(SERVER6)
                .addRoute(SERVER6, 128)
                .establish()
        } catch (error: Exception) {
            null
        }

        if (descriptor == null) {
            // Consent was withdrawn, or another VPN holds the only slot.
            EventLog.log("filter", "Could not start: consent refused or another VPN holds the slot")
            Prefs.wanted = false
            stopFilter()
            stopSelf()
            return
        }

        tun = descriptor
        val filter = DomainFilter.load(this, listOf(DOH_HOST))
        proxy = DnsProxy(
            tun = descriptor,
            filter = filter,
            dohHost = DOH_HOST,
            dohAddress = Ipv4.address(FALLBACK_IP),
            dohAddress6 = try {
                java.net.InetAddress.getByName(FALLBACK_IP6).address
            } catch (error: Exception) {
                ByteArray(0)
            }
        ).also { it.start() }

        Schedule.arm(this)
        Prefs.wanted = true
        Prefs.paused = false
        Prefs.revoked = false
        FilterState.setRevoked(false)
        FilterState.setRunning(true)
        EventLog.log("filter", "Filter started")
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
        stopFilter()
        super.onDestroy()
    }

    /**
     * The system calls this when another VPN app takes the one VPN slot. Android
     * gives an app no way to stop that or to lock the phone, so the honest answer
     * is a notification and a flag the app shows on the next launch.
     */
    override fun onRevoke() {
        super.onRevoke()
        stopFilter()
        Prefs.revoked = true
        Prefs.wanted = true
        FilterState.setRevoked(true)
        EventLog.log("takeover", "Another VPN took the connection")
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

    private fun notifyRevoked() {
        val notification = notificationBuilder()
            .setContentTitle("Another VPN took over")
            .setContentText("DNS filtering has stopped. Open Netlock to take it back.")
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
