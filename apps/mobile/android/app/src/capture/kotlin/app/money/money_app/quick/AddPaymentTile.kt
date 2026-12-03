package app.money.money_app.quick

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import app.money.money_app.Links

/**
 * Quick-settings tile "Add payment" (T5): opens [QuickLinks.ADD] through the
 * one link intent and collapses the shade. On a locked phone it asks to
 * unlock first (the app lock, T15, gates the route in Dart as for any link).
 */
class AddPaymentTile : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        qsTile?.apply {
            // An action, not a toggle.
            state = Tile.STATE_INACTIVE
            updateTile()
        }
    }

    override fun onClick() {
        super.onClick()
        if (isLocked) unlockAndRun(::open) else open()
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun open() {
        val intent = Links.viewIntent(this, QuickLinks.ADD)
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(
                PendingIntent.getActivity(
                    this,
                    QuickLinks.requestCode(QuickLinks.ADD),
                    intent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }
}
