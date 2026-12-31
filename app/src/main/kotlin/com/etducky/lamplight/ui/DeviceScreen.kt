package com.etducky.lamplight.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.etducky.lamplight.BuildConfig
import com.etducky.lamplight.DeviceModes
import com.etducky.lamplight.data.bootPermissionCommand
import com.etducky.lamplight.data.kioskHeldNotes
import com.etducky.lamplight.data.kioskMayTurnOff
import com.etducky.lamplight.data.kioskNotes
import com.etducky.lamplight.data.kioskOffered
import com.etducky.lamplight.data.switchedOffHomeApps
import com.etducky.lamplight.data.otherHomeApps

/** The device screen is for televisions, in builds that have opening at power-on and kiosk mode. */
@Composable
fun deviceScreenOffered(): Boolean = BuildConfig.KIOSK && LocalIsTv.current

/** Opening at power-on and kiosk mode. Both are off until turned on here, and both are undone here. */
@Composable
fun DeviceScreen() {
    val context = LocalContext.current
    val session = app().session
    var atBoot by remember { mutableStateOf(session.startAtBoot) }
    var kiosk by remember { mutableStateOf(DeviceModes.isHomeApp(context)) }
    var held by remember { mutableStateOf(false) }
    val othersOn = otherHomeApps(DeviceModes.homeApps(context), context.packageName)
    val switchedOff = switchedOffHomeApps(DeviceModes.homeApps(context, switchedOffToo = true), othersOn, context.packageName)
    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = SCREEN_PADDING, vertical = 24.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("This device", style = MaterialTheme.typography.headlineMedium)
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            ToggleChip("Open at power-on", atBoot) {
                atBoot = !atBoot
                session.startAtBoot = atBoot
            }
            if (kioskOffered(BuildConfig.KIOSK, LocalIsTv.current, DeviceModes.isFireTv(context))) {
                ToggleChip("Kiosk mode", kiosk) {
                    // Turning it off with no other home app switched on would leave the device with no home screen.
                    held = kiosk && !kioskMayTurnOff(othersOn)
                    if (!held) {
                        kiosk = !kiosk
                        DeviceModes.setHomeApp(context, kiosk)
                    }
                }
            }
            PillButton(onClick = { DeviceModes.openSettings(context) }) { Text("Device settings") }
        }
        if (atBoot) BootNotes(DeviceModes.mayOpenItself(context), context.packageName)
        if (held) Notes(kioskHeldNotes(switchedOff)) else if (kiosk) Notes(kioskNotes(othersOn, switchedOff))
    }
}

@Composable
private fun BootNotes(allowed: Boolean, appPackage: String) {
    Notes(
        if (allowed) {
            listOf("Lamplight opens by itself after the device restarts. Some devices take a minute or two to get to it. Waking from sleep does not count as a restart.")
        } else {
            listOf(
                "One step is left. Android blocks apps from opening themselves until this is run once from a computer:",
                bootPermissionCommand(appPackage),
                "After that, Lamplight opens by itself when the device restarts. Some devices take a minute or two to get to it. Waking from sleep does not count as a restart.",
            )
        },
    )
}

@Composable
private fun Notes(lines: List<String>) {
    Column(Modifier.widthIn(max = 900.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        lines.forEach { line ->
            val command = line.startsWith("adb ")
            Text(line, color = if (command) Paper else Mist, style = if (command) MaterialTheme.typography.bodyLarge else MaterialTheme.typography.bodyMedium)
        }
    }
}
