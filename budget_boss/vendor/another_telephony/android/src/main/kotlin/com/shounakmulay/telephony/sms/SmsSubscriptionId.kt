package com.shounakmulay.telephony.sms

/**
 * SMS broadcasts on different Android versions carry the subscription id as
 * an Int or Long under the standardized or legacy key. Slot/phone indexes
 * are not subscription IDs and must never be used as a substitute.
 */
internal fun resolveSmsSubscriptionId(standard: Any?, legacy: Any?): Int? {
    fun valid(value: Any?): Int? {
        val id = when (value) {
            is Int -> value.toLong()
            is Long -> value
            else -> return null
        }
        return if (id >= 0 && id < Int.MAX_VALUE) id.toInt() else null
    }
    val first = valid(standard)
    val second = valid(legacy)
    if (first != null && second != null && first != second) return null
    return first ?: second
}
