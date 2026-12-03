package app.money.money_app.quick

import android.app.Activity
import android.os.Bundle
import app.money.money_app.Links

/**
 * Where the launcher shortcuts ("Add payment", "Add cash", "Review") land.
 * The system (`ShortcutParser`) starts every static shortcut with NEW_TASK |
 * CLEAR_TASK | TASK_ON_HOME, which
 * aimed at MainActivity would throw away the running app (and whatever is
 * typed in a sheet). So a shortcut starts this invisible activity in its
 * own task, which hands the same link to MainActivity with the one link
 * intent ([Links.viewIntent]: warm, onNewIntent) and finishes. It does not
 * read the link: only checks it is one of ours, as MainActivity does. Not
 * exported: the launcher starts shortcuts as this package.
 */
class ShortcutActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) Links.from(intent)?.let { startActivity(Links.viewIntent(this, it)) }
        finish()
    }
}
