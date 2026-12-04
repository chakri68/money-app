package app.money.money_app.quick

import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.util.Log
import app.money.money_app.AppLock
import app.money.money_app.capture.AiJobWorker
import app.money.money_app.capture.CaptureQueue
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * Quick-settings tile "Privacy mode" (T15): a toggle of `Prefs.privacyMode`.
 *
 * - **On** is written from Kotlin ([PrivacyPref], the same key and JSON as
 *   Dart's Prefs) at once, with no unlock: hiding never needs one. Then the
 *   widget redraws (it hides the amount while privacy mode is on), the
 *   `widget` light job publishes its figure through Dart's `HomeWidget`, and
 *   a running app hears it ([AppLock.prefsChanged]).
 * - **Off** shows amounts again, so it needs the owner. With the app lock on
 *   it is never written here: the tile opens Settings → Security
 *   ([QuickLinks.SECURITY]), a link the app lock holds until unlocked, and
 *   the owner turns it off there. Without the app lock, a locked phone asks
 *   for its unlock first (`unlockAndRun`), then it is written as above.
 *
 * Store reads and writes run on one background thread, in order, so a slow
 * refresh never overwrites the state a click just showed.
 */
class PrivacyTile : TileService() {

    private val io = Executors.newSingleThreadExecutor()

    /** Bumped by each click: a refresh queued before it does not draw. */
    @Volatile private var clicks = 0

    override fun onStartListening() {
        super.onStartListening()
        val at = clicks
        background {
            val on = settings()?.let { PrivacyPref.decode(it[PrivacyPref.KEY]) }
            if (at == clicks) show(on)
        }
    }

    override fun onClick() {
        super.onClick()
        clicks++
        background {
            val stored = settings() ?: return@background show(null)
            when {
                !PrivacyPref.decode(stored[PrivacyPref.KEY]) -> write(true)
                PrivacyPref.lockOn(stored[PrivacyPref.LOCK_KEY]) -> mainThread { openSecurity() }
                else -> mainThread { if (isLocked) unlockAndRun { background { write(false) } } else background { write(false) } }
            }
        }
    }

    override fun onDestroy() {
        io.shutdown()
        super.onDestroy()
    }

    private fun openSecurity() {
        val open = { QuickLinks.openFromTile(this, QuickLinks.SECURITY) }
        if (isLocked) unlockAndRun(open) else open()
    }

    /**
     * Runs [block] on the tile's one I/O thread; after [onDestroy] (an
     * unlock answered late) on a thread of its own.
     */
    private fun background(block: () -> Unit) {
        try {
            io.execute(block)
        } catch (e: RejectedExecutionException) {
            Thread(block).start()
        }
    }

    private fun mainThread(block: () -> Unit) = android.os.Handler(mainLooper).post(block)

    /** Every stored setting; null when the store cannot be read (before the first unlock). */
    private fun settings(): Map<String, String>? = try {
        CaptureQueue.get(this).aiGet("settings:")
    } catch (e: Exception) {
        Log.w("PrivacyTile", "settings unreadable: ${e.javaClass.simpleName}")
        null
    }

    private fun write(on: Boolean) {
        try {
            CaptureQueue.get(this).aiPut(PrivacyPref.KEY, PrivacyPref.encode(on))
        } catch (e: Exception) {
            Log.w("PrivacyTile", "setting not saved: ${e.javaClass.simpleName}")
            show(settings()?.let { PrivacyPref.decode(it[PrivacyPref.KEY]) })
            return
        }
        show(on)
        MoneyWidget.refresh(this)
        runCatching { AiJobWorker.schedule(this, "widget", null) }
        AppLock.prefsChanged()
    }

    /** The tile's state; null: unavailable (the store cannot be read). */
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
