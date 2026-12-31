package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DeviceModesTest {
    @Test
    fun `kiosk mode is offered on televisions other than Fire TV, in builds that include it`() {
        assertTrue(kioskOffered(inBuild = true, isTv = true, isFireTv = false))
        assertFalse(kioskOffered(inBuild = true, isTv = true, isFireTv = true))
        assertFalse(kioskOffered(inBuild = true, isTv = false, isFireTv = false))
        assertFalse(kioskOffered(inBuild = false, isTv = true, isFireTv = false))
    }

    @Test
    fun `the commands name the app and the home apps found on the device`() {
        assertEquals("adb shell appops set com.example.app SYSTEM_ALERT_WINDOW allow", bootPermissionCommand("com.example.app"))
        val found = listOf("com.example.app", "com.vendor.launcher", "com.android.tv.settings", "com.vendor.launcher", "com.vendor.setup")
        val others = otherHomeApps(found, "com.example.app")
        assertEquals(listOf("com.vendor.launcher", "com.vendor.setup"), others)
        assertEquals(emptyList<String>(), otherHomeApps(listOf("com.example.app"), "com.example.app"))
        assertEquals(
            listOf("adb shell pm disable-user --user 0 com.vendor.launcher", "adb shell pm disable-user --user 0 com.vendor.setup"),
            disableCommands(others),
        )
        assertEquals(listOf("adb shell pm enable com.vendor.launcher", "adb shell pm enable com.vendor.setup"), enableCommands(others))
    }

    @Test
    fun `knows which home apps were switched off for kiosk mode`() {
        val all = listOf("com.example.app", "com.tv.launcher", "com.tv.setup", "com.tv.settings", "com.tv.launcher")
        assertEquals(listOf("com.tv.launcher", "com.tv.setup"), switchedOffHomeApps(all, emptyList(), "com.example.app"))
        assertEquals(listOf("com.tv.setup"), switchedOffHomeApps(all, listOf("com.tv.launcher"), "com.example.app"))
        assertEquals(emptyList<String>(), switchedOffHomeApps(all, listOf("com.tv.launcher", "com.tv.setup"), "com.example.app"))
    }

    @Test
    fun `kiosk mode stays on while Lamplight is the only home screen`() {
        assertFalse(kioskMayTurnOff(emptyList()))
        assertTrue(kioskMayTurnOff(listOf("com.tv.launcher")))
        assertEquals(
            listOf(
                "Kiosk mode stays on for now. Lamplight is the only home screen on this device, and turning it off would leave the Home button with a black screen. First switch the device's own home app back on from a computer:",
                "adb shell pm enable com.tv.launcher",
                "Then turn Kiosk mode off here.",
            ),
            kioskHeldNotes(listOf("com.tv.launcher")),
        )
        assertEquals("adb shell pm enable <the home app that was switched off>", kioskHeldNotes(emptyList())[1])
        assertEquals(3, kioskHeldNotes(emptyList()).size)
    }

    @Test
    fun `the kiosk notes give the commands that fit what is switched on and off`() {
        val before = kioskNotes(listOf("com.tv.launcher"), emptyList())
        assertEquals(
            listOf(
                "Lamplight is now a home app.",
                "To make the Home button and power-on land here, switch off the device's own home app from a computer:",
                "adb shell pm disable-user --user 0 com.tv.launcher",
                "Keep debugging turned on. If it is off and something goes wrong, the only way back is a factory reset.",
                "Kiosk mode can be turned off here once another home app is switched on. Device settings stay reachable from the button above.",
            ),
            before,
        )
        val after = kioskNotes(emptyList(), listOf("com.tv.launcher"))
        assertEquals(
            listOf(
                "Lamplight is now a home app.",
                "Keep debugging turned on. If it is off and something goes wrong, the only way back is a factory reset.",
                "To undo, switch the device's own home app back on first:",
                "adb shell pm enable com.tv.launcher",
                "Kiosk mode can be turned off here once another home app is switched on. Device settings stay reachable from the button above.",
            ),
            after,
        )
    }
}
