package com.etducky.lamplight

import android.app.AppOpsManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.os.Process
import android.provider.Settings
import com.etducky.lamplight.data.InstalledApp
import com.etducky.lamplight.data.launchableApps

private const val HOME_ALIAS = "com.etducky.lamplight.HomeAlias"
private const val FIRE_TV = "amazon.hardware.fire_tv"
private val LAUNCHER_CATEGORIES = listOf(Intent.CATEGORY_LEANBACK_LAUNCHER, Intent.CATEGORY_LAUNCHER)

/** The parts of opening at power-on and kiosk mode that have to ask Android. */
object DeviceModes {
    fun isFireTv(context: Context): Boolean = context.packageManager.hasSystemFeature(FIRE_TV)

    fun launchIntent(context: Context): Intent? {
        val packages = context.packageManager
        val intent = packages.getLeanbackLaunchIntentForPackage(context.packageName) ?: packages.getLaunchIntentForPackage(context.packageName)
        return intent?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }

    /** Whether Android will let the app open itself with nothing on screen. Before Android 10 it always does. */
    fun mayOpenItself(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        val ops = context.getSystemService(AppOpsManager::class.java)
        val mode = ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_SYSTEM_ALERT_WINDOW, Process.myUid(), context.packageName)
        return mode == AppOpsManager.MODE_ALLOWED
    }

    /** Turns the home-app entry on or off. Android then counts Lamplight among the device's home screens, or stops doing so. */
    fun setHomeApp(context: Context, on: Boolean) {
        val state = if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        context.packageManager.setComponentEnabledSetting(ComponentName(context, HOME_ALIAS), state, PackageManager.DONT_KILL_APP)
    }

    fun isHomeApp(context: Context): Boolean = runCatching {
        context.packageManager.getComponentEnabledSetting(ComponentName(context, HOME_ALIAS)) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
    }.getOrDefault(false)

    /** Every package on the device that offers a home screen, this app included while its entry is on. */
    fun homeApps(context: Context, switchedOffToo: Boolean = false): List<String> {
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val flags = if (switchedOffToo) PackageManager.MATCH_DISABLED_COMPONENTS else 0
        return context.packageManager.queryIntentActivities(home, flags).map { it.activityInfo.packageName }
    }

    /** Apps with an entry on a television home screen or an ordinary one. Android only tells a build that declares it wants to know. */
    fun installedApps(context: Context): List<InstalledApp> {
        val packages = context.packageManager
        val found = LAUNCHER_CATEGORIES.flatMap { category ->
            packages.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(category), 0)
        }
        return launchableApps(found.map { InstalledApp(it.activityInfo.packageName, it.loadLabel(packages).toString()) }, context.packageName)
    }

    /** The wide banner a television app supplies, or its ordinary icon. */
    fun appPicture(context: Context, appPackage: String): Drawable? = runCatching {
        context.packageManager.getApplicationBanner(appPackage) ?: context.packageManager.getApplicationIcon(appPackage)
    }.getOrNull()

    /** False when the app could not be opened, for instance because it was uninstalled a moment ago. */
    fun openApp(context: Context, appPackage: String): Boolean {
        val packages = context.packageManager
        val intent = packages.getLeanbackLaunchIntentForPackage(appPackage) ?: packages.getLaunchIntentForPackage(appPackage)
        return intent != null && runCatching { context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }.isSuccess
    }

    /** Hands a web address to whichever app on the device opens it. False when none does. */
    fun openWeb(context: Context, address: String): Boolean = runCatching {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(address)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }.isSuccess

    fun openSettings(context: Context) {
        runCatching { context.startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }
}
