package com.joshc.netlock.ui

import android.content.Context
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning

/**
 * Opens the Google code scanner to read a QR code. The scanner is part of
 * Google Play services, so it needs no camera permission and no camera code in
 * the app. When Play services are missing, [onError] gets a plain message so
 * the parent can type the code instead.
 */
object QrScanner {
    const val UNAVAILABLE = "The camera scanner is not available on this phone. Type the code instead."

    /** Pulls the 8-character pair code out of scanned text, or null. */
    fun parsePairCode(raw: String?): String? {
        val text = raw?.trim()?.uppercase().orEmpty()
        if (text.isEmpty()) return null
        val payload = if (text.startsWith("NETLOCK-PAIR:")) text.removePrefix("NETLOCK-PAIR:") else text
        val code = payload.replace(Regex("[^A-Z0-9]"), "")
        return if (code.length == 8) code else null
    }

    fun scan(context: Context, onResult: (String) -> Unit, onError: (String) -> Unit) {
        try {
            val options = GmsBarcodeScannerOptions.Builder()
                .setBarcodeFormats(Barcode.FORMAT_QR_CODE)
                .build()
            GmsBarcodeScanning.getClient(context, options)
                .startScan()
                .addOnSuccessListener { barcode ->
                    val value = barcode.rawValue
                    if (value != null) onResult(value) else onError(UNAVAILABLE)
                }
                .addOnFailureListener { onError(UNAVAILABLE) }
        } catch (error: Exception) {
            onError(UNAVAILABLE)
        }
    }
}
