package app.money.money_app.quick

import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Quick-settings tile "Add payment" (T5): opens [QuickLinks.ADD] through the
 * one link intent and collapses the shade ([QuickLinks.openFromTile]). On a
 * locked phone it asks to unlock first (the app lock, T15, gates the route
 * in Dart as for any link).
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

    private fun open() = QuickLinks.openFromTile(this, QuickLinks.ADD)
}
