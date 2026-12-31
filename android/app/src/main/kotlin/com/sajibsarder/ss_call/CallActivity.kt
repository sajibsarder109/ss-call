package com.sajibsarder.ss_call

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.media.AudioManager
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast

/**
 * In-app call screen. The call itself runs in a WebView on the chosen
 * Jitsi-compatible server (SFU), so mobile NAT is handled by the
 * server instead of fragile peer-to-peer. Camera/mic are granted to
 * the WebView only for the chosen call-server origin.
 */
class CallActivity : Activity() {
    private lateinit var webView: WebView
    private var callHost: String = ""
    private var callUrl: String = ""
    private var inviteText: String = ""
    private var audioOnly: Boolean = false
    private var loaded = false

    companion object {
        private const val REQ_PERMISSIONS = 4101
        // Host-login fallback (meet.jit.si) signs in through these.
        private val AUTH_HOSTS = setOf(
            "accounts.google.com", "github.com", "www.facebook.com",
            "facebook.com", "login.microsoftonline.com"
        )
        // The only hosts that may ever receive camera/mic. Mirrors
        // kCallServers in lib/call_logic.dart — keep both in sync.
        private val CALL_HOSTS = setOf(
            "fairmeeting.net", "meet.greenhost.net", "meet.jit.si"
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        callUrl = intent.getStringExtra("url") ?: ""
        callHost = (intent.getStringExtra("host") ?: "").lowercase()
        inviteText = intent.getStringExtra("inviteText") ?: ""
        audioOnly = intent.getBooleanExtra("audioOnly", false)
        if (callUrl.isEmpty() || callHost !in CALL_HOSTS) {
            Toast.makeText(this, "কলের লিংক ঠিক নয়", Toast.LENGTH_LONG).show()
            finish()
            return
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        buildUi()
        requestCallPermissions()
    }

    private fun buildUi() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.rgb(7, 59, 70))
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(24, 12, 12, 12)
        }
        val title = TextView(this).apply {
            text = if (audioOnly) "SS Call — অডিও কল" else "SS Call — ভিডিও কল"
            setTextColor(Color.WHITE)
            textSize = 17f
            layoutParams = LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f
            )
        }
        val shareBtn = Button(this).apply {
            text = "লিংক শেয়ার"
            setOnClickListener { shareInvite() }
        }
        val leaveBtn = Button(this).apply {
            text = "কল ছাড়ুন"
            setOnClickListener { confirmLeave() }
        }
        bar.addView(title)
        bar.addView(shareBtn)
        bar.addView(leaveBtn)
        root.addView(bar)

        webView = WebView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f
            )
        }
        root.addView(webView)
        setContentView(root)
        configureWebView()
    }

    private fun configureWebView() {
        CookieManager.getInstance().setAcceptCookie(true)
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, true)
        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            mediaPlaybackRequiresUserGesture = false
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            loadsImagesAutomatically = true
            useWideViewPort = true
            loadWithOverviewMode = true
            userAgentString = userAgentString + " SSCall/1.0.1"
        }
        webView.webChromeClient = object : WebChromeClient() {
            override fun onPermissionRequest(request: PermissionRequest) {
                val originHost = try {
                    Uri.parse(request.origin.toString()).host?.lowercase()
                } catch (_: Exception) {
                    null
                }
                // Grant camera/mic ONLY to the chosen call server,
                // and never the camera on an audio-only call.
                if (originHost == null || originHost != callHost ||
                    callHost !in CALL_HOSTS
                ) {
                    request.deny()
                    return
                }
                val wanted = request.resources.filter {
                    it == PermissionRequest.RESOURCE_AUDIO_CAPTURE ||
                        (!audioOnly &&
                            it == PermissionRequest.RESOURCE_VIDEO_CAPTURE)
                }.toTypedArray()
                if (wanted.isEmpty()) request.deny() else request.grant(wanted)
            }
        }
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView,
                request: WebResourceRequest
            ): Boolean {
                val uri = request.url
                val host = uri.host?.lowercase() ?: return true
                val allowed = host == callHost ||
                    host.endsWith(".$callHost") ||
                    host in AUTH_HOSTS
                if (uri.scheme == "https" && allowed) return false
                // Keep the call inside the app; never jump to a store,
                // deep link or unknown site from the call screen.
                Toast.makeText(
                    this@CallActivity,
                    "কলের বাইরের লিংক এখানে খোলা হয়নি",
                    Toast.LENGTH_SHORT
                ).show()
                return true
            }

            override fun onReceivedError(
                view: WebView,
                request: WebResourceRequest,
                error: WebResourceError
            ) {
                // Never leave a silent blank page when the call server
                // cannot be reached: name the failure and offer retry.
                if (!request.isForMainFrame) return
                if (isFinishing || isDestroyed) return
                AlertDialog.Builder(this@CallActivity)
                    .setTitle("কল সার্ভারে পৌঁছানো যায়নি")
                    .setMessage(
                        "ইন্টারনেট বা সার্ভারের সমস্যায় কল খোলেনি " +
                            "(${error.description})। আবার চেষ্টা করুন, " +
                            "না হলে Settings থেকে অন্য সার্ভার বেছে নিন।"
                    )
                    .setNegativeButton("কল ছাড়ুন") { _, _ -> finish() }
                    .setPositiveButton("আবার চেষ্টা করুন") { _, _ ->
                        webView.loadUrl(callUrl)
                    }
                    .setCancelable(false)
                    .show()
            }
        }
    }

    private fun requestCallPermissions() {
        val needed = mutableListOf<String>()
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) needed.add(Manifest.permission.RECORD_AUDIO)
        if (!audioOnly &&
            checkSelfPermission(Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) needed.add(Manifest.permission.CAMERA)
        if (needed.isEmpty()) {
            loadCall()
        } else {
            requestPermissions(needed.toTypedArray(), REQ_PERMISSIONS)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_PERMISSIONS) return
        val micOk = checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        if (!micOk) {
            AlertDialog.Builder(this)
                .setTitle("মাইক্রোফোনের অনুমতি লাগবে")
                .setMessage(
                    "কলে কথা বলতে মাইক্রোফোনের অনুমতি দরকার। " +
                        "Settings > Apps > SS Call > Permissions থেকে অনুমতি দিয়ে আবার চেষ্টা করুন।"
                )
                .setPositiveButton("ঠিক আছে") { _, _ -> finish() }
                .setCancelable(false)
                .show()
            return
        }
        if (!audioOnly &&
            checkSelfPermission(Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            Toast.makeText(
                this,
                "ক্যামেরার অনুমতি পাওয়া যায়নি — অডিওতে কল চলবে",
                Toast.LENGTH_LONG
            ).show()
        }
        loadCall()
    }

    private fun loadCall() {
        if (loaded) return
        loaded = true
        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
        audio.mode = AudioManager.MODE_IN_COMMUNICATION
        @Suppress("DEPRECATION")
        audio.isSpeakerphoneOn = !audioOnly
        webView.loadUrl(callUrl)
    }

    private fun shareInvite() {
        if (inviteText.isEmpty()) return
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, inviteText)
        }
        startActivity(Intent.createChooser(intent, "Share"))
    }

    private fun confirmLeave() {
        AlertDialog.Builder(this)
            .setTitle("কল ছেড়ে যাবেন?")
            .setMessage("কল থেকে বের হয়ে যাবেন?")
            .setNegativeButton("থাকুন", null)
            .setPositiveButton("কল ছাড়ুন") { _, _ -> finish() }
            .show()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // Never silently exit a live call on back.
        confirmLeave()
    }

    override fun onDestroy() {
        try {
            val audio = getSystemService(AUDIO_SERVICE) as AudioManager
            audio.mode = AudioManager.MODE_NORMAL
            @Suppress("DEPRECATION")
            audio.isSpeakerphoneOn = false
        } catch (_: Exception) {
        }
        if (::webView.isInitialized) {
            webView.loadUrl("about:blank")
            webView.destroy()
        }
        super.onDestroy()
    }
}
