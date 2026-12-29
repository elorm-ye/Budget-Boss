package com.budgetboss.budget_boss

import android.Manifest
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Intent
import com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver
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

    // v1.4.1 and earlier shipped without the Gson/R8 preservation rules. Their
    // plugin cache may contain obfuscated notification fields. Invalidate only
    // that cache once; Flutter restores the opted-in reminder from its own
    // preference. No financial records, transaction alerts or permissions change.
    private fun migrateDailyReminderCache() {
        val migration = getSharedPreferences("notification_migrations", MODE_PRIVATE)
        if (migration.getBoolean("stable_schedule_schema_v1", false)) return
        val cache = getSharedPreferences("scheduled_notifications", MODE_PRIVATE)
        val intent = Intent(this, ScheduledNotificationReceiver::class.java)
        val oldAlarm = PendingIntent.getBroadcast(this, 1, intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)
        if (oldAlarm != null) {
            getSystemService(AlarmManager::class.java).cancel(oldAlarm)
            oldAlarm.cancel()
        }
        if (cache.edit().remove("scheduled_notifications").commit()) {
            migration.edit().putBoolean("stable_schedule_schema_v1", true).commit()
        }
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        migrateDailyReminderCache()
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
