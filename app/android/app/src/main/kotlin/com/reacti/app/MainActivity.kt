package com.reacti.app

import android.content.Context
import android.media.AudioManager
import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.camerax.FrontVideoMirror

// FlutterFragmentActivity, not FlutterActivity: local_auth's Android
// implementation needs a FragmentActivity to host the BiometricPrompt, and
// throws at runtime without one.
class MainActivity : FlutterFragmentActivity() {
    /** Makes the shared clip of a media beside its reaction (ClipMaker.kt). */
    private var clipMaker: ClipMaker? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // After super, which registers the plugins: a selfie video can then be
        // recorded the way the preview showed it (lib/.../logic/selfie_mirror.dart).
        FrontVideoMirror.install(flutterEngine)
        // Google's test lab (Play pre-launch reports) sets this; analytics stays off there.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "reacti/test_lab")
            .setMethodCallHandler { call, result ->
                if (call.method == "isTestLab") {
                    result.success(Settings.System.getString(contentResolver, "firebase.test.lab") == "true")
                } else {
                    result.notImplemented()
                }
            }
        // The sign-up account limit counts accounts per phone
        // (lib/helpers/signup_device_id.dart). ANDROID_ID is per phone and per
        // app signing key; the build id the app already keeps is shared by a
        // whole phone model. A cheap read, no permission needed.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "reacti/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "androidId") {
                    result.success(Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID))
                } else {
                    result.notImplemented()
                }
            }
        // A call holds the mic, so sealed media must not open during one
        // (lib/helpers/call_status.dart). IN_CALL = phone call,
        // IN_COMMUNICATION = WhatsApp and other VoIP calls. No permission needed.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "reacti/call_status")
            .setMethodCallHandler { call, result ->
                if (call.method == "isInCall") {
                    val mode = (getSystemService(Context.AUDIO_SERVICE) as AudioManager).mode
                    result.success(mode == AudioManager.MODE_IN_CALL || mode == AudioManager.MODE_IN_COMMUNICATION)
                } else {
                    result.notImplemented()
                }
            }
        // One-time media is on screen: no screenshots, no screen recording, and a
        // blank tile in recent apps while it is (lib/helpers/secure_screen.dart).
        // "isSecure" reads it back for the device lab (one_time_media_test.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "reacti/secure_screen")
            .setMethodCallHandler { call, result ->
                val secure = WindowManager.LayoutParams.FLAG_SECURE
                when (call.method) {
                    "setSecure" -> {
                        if (call.arguments == true) window.addFlags(secure) else window.clearFlags(secure)
                        result.success(null)
                    }
                    "isSecure" -> result.success(window.attributes.flags and secure != 0)
                    // App Lock is on: the recent-apps tile shows no picture of
                    // the app. Not FLAG_SECURE, which would also block every
                    // screenshot. Android 13+ only; older phones keep the picture.
                    "setPreviewHidden" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            setRecentsScreenshotEnabled(call.arguments != true)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        clipMaker = ClipMaker(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    // Saving a clip to the gallery asks for storage on Android 9 and older;
    // the answer arrives here and the clip maker finishes the save. Other
    // answers belong to plugins, which super already told.
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        clipMaker?.onPermissionAnswer(requestCode, grantResults)
    }
}
