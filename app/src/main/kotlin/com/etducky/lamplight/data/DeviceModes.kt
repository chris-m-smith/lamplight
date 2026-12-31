package com.etducky.lamplight.data

/** Kiosk mode replaces the home screen. Fire TV does not allow that, so it is not offered there. */
fun kioskOffered(inBuild: Boolean, isTv: Boolean, isFireTv: Boolean): Boolean = inBuild && isTv && !isFireTv

/** Run from a computer. It lets the app open itself after the device starts, which Android otherwise blocks. */
fun bootPermissionCommand(appPackage: String): String = "adb shell appops set $appPackage SYSTEM_ALERT_WINDOW allow"

/**
 * The home apps that would have to be switched off for Lamplight to take their place. Settings
 * apps are left out: some register as a home screen for the first moments after start-up, and
 * switching one off would leave the device without settings.
 */
fun otherHomeApps(found: List<String>, own: String): List<String> =
    found.filter { it != own }.filter { "settings" !in it }.distinct()

/**
 * The home apps that have been switched off, which is how kiosk mode is finished from a computer.
 * [all] counts apps that are switched off and [on] only those that are not.
 */
fun switchedOffHomeApps(all: List<String>, on: List<String>, own: String): List<String> =
    otherHomeApps(all, own).filter { it !in on }

/**
 * Whether kiosk mode may be turned off. With no other home app switched on, turning it off would
 * leave the device with no home screen at all: a black screen behind the Home button.
 */
fun kioskMayTurnOff(othersOn: List<String>): Boolean = othersOn.isNotEmpty()

/** What the device screen says in place of turning kiosk mode off when that would leave no home screen. */
fun kioskHeldNotes(switchedOff: List<String>): List<String> =
    listOf("Kiosk mode stays on for now. Lamplight is the only home screen on this device, and turning it off would leave the Home button with a black screen. First switch the device's own home app back on from a computer:") +
        enableCommands(switchedOff).ifEmpty { listOf("adb shell pm enable <the home app that was switched off>") } +
        listOf("Then turn Kiosk mode off here.")

/** What the device screen says while kiosk mode is on. */
fun kioskNotes(othersOn: List<String>, switchedOff: List<String>): List<String> =
    listOf("Lamplight is now a home app.") +
        listOfNotNull("To make the Home button and power-on land here, switch off the device's own home app from a computer:".takeIf { othersOn.isNotEmpty() }) +
        disableCommands(othersOn) +
        listOf("Keep debugging turned on. If it is off and something goes wrong, the only way back is a factory reset.") +
        listOfNotNull("To undo, switch the device's own home app back on first:".takeIf { switchedOff.isNotEmpty() }) +
        enableCommands(switchedOff) +
        listOf("Kiosk mode can be turned off here once another home app is switched on. Device settings stay reachable from the button above.")

fun disableCommands(apps: List<String>): List<String> = apps.map { "adb shell pm disable-user --user 0 $it" }

fun enableCommands(apps: List<String>): List<String> = apps.map { "adb shell pm enable $it" }
