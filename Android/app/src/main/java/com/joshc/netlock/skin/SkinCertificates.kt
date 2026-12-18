package com.joshc.netlock.skin

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.security.KeyChain
import org.bouncycastle.asn1.x500.X500Name
import org.bouncycastle.asn1.x509.BasicConstraints
import org.bouncycastle.asn1.x509.ExtendedKeyUsage
import org.bouncycastle.asn1.x509.Extension
import org.bouncycastle.asn1.x509.GeneralName
import org.bouncycastle.asn1.x509.GeneralNames
import org.bouncycastle.asn1.x509.KeyPurposeId
import org.bouncycastle.asn1.x509.KeyUsage
import org.bouncycastle.cert.jcajce.JcaX509CertificateConverter
import org.bouncycastle.cert.jcajce.JcaX509v3CertificateBuilder
import org.bouncycastle.jce.provider.BouncyCastleProvider
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder
import java.io.File
import java.math.BigInteger
import java.security.KeyFactory
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.security.spec.ECGenParameterSpec
import java.security.spec.PKCS8EncodedKeySpec
import java.util.Date
import java.util.concurrent.ConcurrentHashMap
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext

/** Creates the local certificate authority and per-site certificates. */
object SkinCertificates {
    private const val CA_CERT = "skin-ca.cer"
    private const val CA_KEY = "skin-ca.key"
    private const val PASSWORD = "netlock"
    private val contexts = ConcurrentHashMap<String, SSLContext>()

    // Android ships a reduced provider also named "BC". Use our own instance
    // directly, without registering it by name.
    private val provider = BouncyCastleProvider()

    @Synchronized
    private fun ensureCa(context: Context): Pair<X509Certificate, PrivateKey> {
        val dir = context.filesDir
        val certFile = File(dir, CA_CERT)
        val keyFile = File(dir, CA_KEY)
        if (certFile.exists() && keyFile.exists()) {
            try {
                val cert = CertificateFactory.getInstance("X.509")
                    .generateCertificate(certFile.inputStream()) as X509Certificate
                val spec = PKCS8EncodedKeySpec(keyFile.readBytes())
                val key = KeyFactory.getInstance("EC", provider).generatePrivate(spec)
                return cert to key
            } catch (_: Throwable) {
                // Regenerate a broken pair.
            }
        }
        val keys = KeyPairGenerator.getInstance("EC", provider).apply {
            initialize(ECGenParameterSpec("secp256r1"))
        }.generateKeyPair()
        val now = System.currentTimeMillis()
        val name = X500Name("CN=Netlock Skin CA")
        val builder = JcaX509v3CertificateBuilder(
            name,
            BigInteger.valueOf(now),
            Date(now - 86_400_000L),
            Date(now + 10L * 365 * 86_400_000L),
            name,
            keys.public
        )
        builder.addExtension(Extension.basicConstraints, true, BasicConstraints(3))
        builder.addExtension(
            Extension.keyUsage, true,
            KeyUsage(KeyUsage.keyCertSign or KeyUsage.cRLSign)
        )
        val signer = JcaContentSignerBuilder("SHA256withECDSA").setProvider(provider).build(keys.private)
        val cert = JcaX509CertificateConverter().setProvider(provider)
            .getCertificate(builder.build(signer)) as X509Certificate
        certFile.writeBytes(cert.encoded)
        keyFile.writeBytes(keys.private.encoded)
        return cert to keys.private
    }

    /** True when the Netlock CA certificate is in Android's trusted CA store. */
    fun isCaInstalled(context: Context): Boolean {
        return try {
            val (ca, _) = ensureCa(context)
            val store = KeyStore.getInstance("AndroidCAStore")
            store.load(null, null)
            for (alias in store.aliases()) {
                val cert = store.getCertificate(alias) as? X509Certificate ?: continue
                if (cert.subjectX500Principal == ca.subjectX500Principal &&
                    cert.publicKey.encoded.contentEquals(ca.publicKey.encoded)
                ) return true
            }
            false
        } catch (_: Throwable) {
            false
        }
    }

    const val DOWNLOAD_FILE = "Netlock-skin-ca.crt"

    /**
     * Saves the CA certificate to Downloads. Android 11 and later only allow
     * CA certificates to be installed from Settings, so the returned intent
     * opens the security settings page.
     */
    fun installIntent(context: Context): Intent {
        val (ca, _) = ensureCa(context)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return KeyChain.createInstallIntent().apply {
                putExtra(KeyChain.EXTRA_CERTIFICATE, ca.encoded)
                putExtra(KeyChain.EXTRA_NAME, "Netlock Skin")
            }
        }
        saveToDownloads(context, ca.encoded)
        return Intent(Settings.ACTION_SECURITY_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
    }

    private fun saveToDownloads(context: Context, der: ByteArray) {
        try {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, DOWNLOAD_FILE)
                put(MediaStore.Downloads.MIME_TYPE, "application/x-x509-ca-cert")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri: Uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return
            resolver.openOutputStream(uri)?.use { it.write(der) }
            val done = ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }
            resolver.update(uri, done, null, null)
        } catch (_: Throwable) {
            // The settings button still opens; the file can be saved another way.
        }
    }

    fun contextFor(context: Context, host: String): SSLContext {
        contexts[host]?.let { return it }
        val (ca, caKey) = ensureCa(context)
        val keys = KeyPairGenerator.getInstance("EC", provider).apply {
            initialize(ECGenParameterSpec("secp256r1"))
        }.generateKeyPair()
        val now = System.currentTimeMillis()
        val name = X500Name("CN=$host")
        val builder = JcaX509v3CertificateBuilder(
            X500Name(ca.subjectX500Principal.name),
            BigInteger.valueOf(now + host.hashCode()),
            Date(now - 86_400_000L),
            Date(now + 365L * 86_400_000L),
            name,
            keys.public
        )
        val isIp = host.matches(Regex("^[0-9.]+$")) || host.contains(":")
        val san = if (isIp) GeneralName(GeneralName.iPAddress, host)
        else GeneralName(GeneralName.dNSName, host)
        builder.addExtension(Extension.basicConstraints, true, BasicConstraints(false))
        builder.addExtension(Extension.subjectAlternativeName, false, GeneralNames(san))
        builder.addExtension(Extension.keyUsage, true, KeyUsage(KeyUsage.digitalSignature))
        builder.addExtension(
            Extension.extendedKeyUsage, false,
            ExtendedKeyUsage(KeyPurposeId.id_kp_serverAuth)
        )
        val signer = JcaContentSignerBuilder("SHA256withECDSA").setProvider(provider).build(caKey)
        val leaf = JcaX509CertificateConverter().setProvider(provider)
            .getCertificate(builder.build(signer)) as X509Certificate
        val store = KeyStore.getInstance("PKCS12")
        store.load(null, null)
        store.setKeyEntry("host", keys.private, PASSWORD.toCharArray(), arrayOf(leaf, ca))
        val kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm())
        kmf.init(store, PASSWORD.toCharArray())
        val ssl = SSLContext.getInstance("TLS")
        ssl.init(kmf.keyManagers, null, null)
        if (contexts.size > 200) contexts.clear()
        contexts[host] = ssl
        return ssl
    }
}
