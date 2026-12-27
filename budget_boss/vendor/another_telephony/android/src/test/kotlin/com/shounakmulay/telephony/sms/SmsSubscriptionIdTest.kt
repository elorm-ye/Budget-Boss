package com.shounakmulay.telephony.sms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SmsSubscriptionIdTest {
    @Test fun standardAndLegacyNumericIdsAreSupported() {
        assertEquals(17, resolveSmsSubscriptionId(17, null))
        assertEquals(42, resolveSmsSubscriptionId(null, 42L))
        assertEquals(42, resolveSmsSubscriptionId(42, 42L))
        assertEquals(0, resolveSmsSubscriptionId(0L, null))
    }

    @Test fun invalidMissingOrConflictingIdsStayUnknown() {
        assertNull(resolveSmsSubscriptionId(null, null))
        assertNull(resolveSmsSubscriptionId(-1, null))
        assertNull(resolveSmsSubscriptionId(Int.MAX_VALUE, null))
        assertNull(resolveSmsSubscriptionId(Long.MAX_VALUE, null))
        assertNull(resolveSmsSubscriptionId("2", null))
        assertNull(resolveSmsSubscriptionId(1, 2L))
        assertEquals(8, resolveSmsSubscriptionId(-1, 8L))
    }
}
