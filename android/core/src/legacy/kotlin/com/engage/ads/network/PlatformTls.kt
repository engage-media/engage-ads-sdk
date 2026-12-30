package com.engage.ads.network

import android.os.Build
import okhttp3.OkHttpClient
import okhttp3.tls.HandshakeCertificates
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate

// Android 5 and 6 predate ISRG Root X1. Scope the extra public anchor to SDK
// connections. OkHttp still validates the chain and the requested hostname.
private val certificates by lazy {
    val stream = checkNotNull(HttpTransport::class.java.getResourceAsStream("/com/engage/ads/isrgrootx1.pem"))
    val root = stream.use { CertificateFactory.getInstance("X.509").generateCertificate(it) as X509Certificate }
    HandshakeCertificates.Builder().addPlatformTrustedCertificates().addTrustedCertificate(root).build()
}

internal fun OkHttpClient.Builder.platformTls(): OkHttpClient.Builder = apply {
    if (Build.VERSION.SDK_INT < 24) {
        sslSocketFactory(certificates.sslSocketFactory(), certificates.trustManager)
    }
}
