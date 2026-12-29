package com.budgetboss.budget_boss

import android.Manifest
import android.content.pm.PackageManager
import android.telephony.SubscriptionManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var themeChannel: MethodChannel? = null
    private var simChannel: MethodChannel? = null
    private var updateChannel: UpdateChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
        themeChannel?.setMethodCallHandler(null)
        themeChannel = null
        updateChannel?.close()
        updateChannel = null
        simChannel?.setMethodCallHandler(null)
        simChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
