package com.budgetboss.budget_boss

import android.Manifest
import android.content.pm.PackageManager
import android.telephony.SubscriptionManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val secureFlag = android.view.WindowManager.LayoutParams.FLAG_SECURE
    private val privacy by lazy { getSharedPreferences("privacy", MODE_PRIVATE) }
    private var privacyChannel: MethodChannel? = null
    private var resumed = false

    private fun applyPrivacy() {
        if (!resumed || privacy.getBoolean("secure", true)) window.addFlags(secureFlag)
        else window.clearFlags(secureFlag)
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        if (android.os.Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(false)
        applyPrivacy()
    }

    override fun onPause() {
        resumed = false
        applyPrivacy()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        applyPrivacy()
    }

    private var themeChannel: MethodChannel? = null
    private var simChannel: MethodChannel? = null
    private var updateChannel: UpdateChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        privacyChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "budget_boss/privacy")
        privacyChannel?.setMethodCallHandler { call, result ->
            if (call.method == "set" && call.arguments is Boolean) {
                privacy.edit().putBoolean("secure", call.arguments as Boolean).apply()
                applyPrivacy()
            }
            result.success(privacy.getBoolean("secure", true))
        }
        themeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "budget_boss/theme")
        themeChannel?.setMethodCallHandler { call, result ->
            if (call.method != "accent") {
                result.notImplemented()
            } else if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
                result.success(getColor(android.R.color.system_accent1_500))
            } else {
                result.success(null)
            }
        }
        updateChannel = UpdateChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        simChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "budget_boss/sim")
        simChannel?.setMethodCallHandler { call, result ->
            if (call.method != "getActiveSubscriptions") {
                result.notImplemented()
            } else if (checkSelfPermission(Manifest.permission.READ_PHONE_STATE) != PackageManager.PERMISSION_GRANTED) {
                result.error("PERMISSION_DENIED", "Allow phone permission to identify SIM slots.", null)
            } else {
                try {
                    val manager = getSystemService(SubscriptionManager::class.java)
                    val subscriptions = manager?.activeSubscriptionInfoList.orEmpty()
                        .filter { it.subscriptionId >= 0 && it.subscriptionId < Int.MAX_VALUE }
                        .sortedWith(compareBy({ it.simSlotIndex }, { it.subscriptionId }))
                        .map { info ->
                            mapOf(
                                "id" to info.subscriptionId,
                                "slotIndex" to info.simSlotIndex,
                                "carrier" to info.carrierName?.toString().orEmpty()
                            )
                        }
                    // Deliberately never request/read phone numbers, ICCIDs or contacts.
                    result.success(subscriptions)
                } catch (_: SecurityException) {
                    result.error("PERMISSION_DENIED", "SIM information is unavailable.", null)
                } catch (_: UnsupportedOperationException) {
                    result.success(emptyList<Map<String, Any>>())
                } catch (_: Exception) {
                    result.error("UNAVAILABLE", "SIM information is unavailable.", null)
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        privacyChannel?.setMethodCallHandler(null)
        privacyChannel = null
        themeChannel?.setMethodCallHandler(null)
        themeChannel = null
        updateChannel?.close()
        updateChannel = null
        simChannel?.setMethodCallHandler(null)
        simChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
