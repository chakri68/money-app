package app.money.money_app.quick

import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.util.Log
import app.money.money_app.AppLock
import app.money.money_app.capture.AiJobWorker
import app.money.money_app.capture.CaptureQueue

/**
 * Quick-settings tile "Privacy mode" (T15): a toggle of `Prefs.privacyMode`
 * written from Kotlin ([PrivacyPref], the same key and JSON as Dart's
 * Prefs), so it works without opening the app. After the write the widget
 * redraws at once (it hides the amount while privacy mode is on), the
 * `widget` light job publishes its figure through Dart's `HomeWidget`, and a
 * running app hears it ([AppLock.prefsChanged]). Turning it on needs no
 * unlock; turning it off on a locked phone asks to unlock first, since it
 * shows amounts again.
 */
class PrivacyTile : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        Thread { show(read()) }.start()
    }

    override fun onClick() {
        super.onClick()
        val on = read() ?: return
        if (on && isLocked) unlockAndRun { set(false) } else set(!on)
    }

    /** The stored setting; null when the store cannot be read (before the first unlock). */
    private fun read(): Boolean? = try {
        PrivacyPref.decode(CaptureQueue.get(this).aiGet(PrivacyPref.KEY)[PrivacyPref.KEY])
    } catch (e: Exception) {
        Log.w("PrivacyTile", "setting unreadable: ${e.javaClass.simpleName}")
        null
    }

    private fun set(on: Boolean) {
        try {
            CaptureQueue.get(this).aiPut(PrivacyPref.KEY, PrivacyPref.encode(on))
        } catch (e: Exception) {
            Log.w("PrivacyTile", "setting not saved: ${e.javaClass.simpleName}")
            show(read())
            return
        }
        show(on)
        MoneyWidget.refresh(this)
        runCatching { AiJobWorker.schedule(this, "widget", null) }
        AppLock.prefsChanged()
    }

    private fun show(on: Boolean?) {
        val tile = qsTile ?: return
        tile.state = when (on) {
            null -> Tile.STATE_UNAVAILABLE
            true -> Tile.STATE_ACTIVE
            false -> Tile.STATE_INACTIVE
        }
        tile.updateTile()
    }
}
