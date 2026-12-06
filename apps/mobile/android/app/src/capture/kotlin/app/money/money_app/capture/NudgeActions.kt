package app.money.money_app.capture

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import app.money.money_app.Links
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicInteger

/** A tap on a notification's button, validated: what the receiver stores. */
data class NudgeTap(val kind: String, val tag: String, val action: String) {
    companion object {
        /** Null unless [kind] is a nudge kind, [tag] and [action] valid. */
        fun of(kind: String?, tag: String?, action: String?): NudgeTap? {
            if (kind == null || kind !in NudgeChannels.kinds) return null
            if (tag == null || !NudgeActions.validTag(tag)) return null
            if (action == null || !NudgeActions.validAction(action)) return null
            return NudgeTap(kind, tag, action)
        }
    }
}

/**
 * Nudge actions (decisions.md "Nudge actions"): a notification's buttons
 * are explicit, immutable broadcasts to the **non-exported**
 * [NudgeActionReceiver], so only the app's own notifications can act (a
 * `money://` link only ever opens a screen). The receiver stores the tap in
 * the encrypted store (one key per tap: an append never races another) and
 * schedules the `nudgeAction` light job, which applies it in Dart
 * (`nudge_actions.dart`) and cancels the nudge. Generic: every kind's
 * buttons (ask once, a bill paid, an undo) take this path.
 */
object NudgeActions {
    const val ACTION = "app.money.money_app.NUDGE_ACTION"

    /** The one component a button's intent names (explicit: no other app receives it). */
    val TARGET: String = NudgeActionReceiver::class.java.name
    const val EXTRA_ID = "id"
    const val EXTRA_KIND = "kind"
    const val EXTRA_TAG = "tag"
    const val EXTRA_ACTION = "action"

    /** Android shows at most three buttons. */
    const val MAX = 3
    const val MAX_LABEL = 24
    const val MAX_TAG = 200

    /** Dart's `NudgeActionInbox.prefix`. */
    const val KEY_PREFIX = "nudgeAction:"

    /** The light job that applies stored taps (Dart `JobKind.nudgeAction`). */
    const val JOB = "nudgeAction"

    /** Immutable: no one holding the intent can change what it asks. */
    const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

    private val actionId = Regex("^[a-z0-9:._-]{1,40}$")

    fun validAction(id: String): Boolean = actionId.matches(id)

    /** Dart's `NudgeAction.openId`: a button that opens the nudge's link like a tap. */
    const val OPEN = "open"

    /** Whether button [id] opens the notification's link instead of storing a tap. */
    fun opensLink(id: String): Boolean = id == OPEN

    /** What a button's intent does (the order [Notifier.post] follows). */
    enum class ButtonIntent {
        /** Its own link ([NudgeButton.route]): [linkIntent], an activity to [Links.TARGET]. */
        LINK,

        /** The notification's own link, as a tap ([OPEN]). */
        OPEN,

        /** A broadcast to [NudgeActionReceiver]: the tap is stored. */
        TAP,
    }

    /** A button's own link wins over its id; then "open"; else a stored tap. */
    fun intentFor(b: NudgeButton): ButtonIntent = when {
        b.route != null -> ButtonIntent.LINK
        opensLink(b.id) -> ButtonIntent.OPEN
        else -> ButtonIntent.TAP
    }

    fun validTag(tag: String): Boolean = tag.isNotEmpty() && tag.length <= MAX_TAG

    /**
     * A request code per button of notification [id]: distinct for its
     * [index], and for other notifications unless their ids differ by a
     * multiple of 2^30 (each button's data URI keeps them apart anyway).
     */
    fun requestCode(id: Int, index: Int): Int {
        require(index in 0 until MAX) { "index" }
        return id * 4 + index
    }

    /** The store key of a tap at [atMillis] ([n]: taps in the same millisecond). No payee in it. */
    fun key(atMillis: Long, n: Int): String = "$KEY_PREFIX${atMillis.toString().padStart(13, '0')}-$n"

    /**
     * Button [index] of [r]: an explicit broadcast (component set: no other
     * app can receive it) carrying the nudge's kind and tag and the button's
     * id. The data URI makes each button's intent distinct.
     */
    fun pendingIntent(context: Context, r: NudgeRequest, index: Int, b: NudgeButton): PendingIntent {
        val intent = Intent(ACTION)
            .setClassName(context, TARGET)
            .setData(Uri.parse("money-action://nudge/${r.id}/$index"))
            .putExtra(EXTRA_ID, r.id)
            .putExtra(EXTRA_KIND, r.kind)
            .putExtra(EXTRA_TAG, r.tag)
            .putExtra(EXTRA_ACTION, b.id)
        return PendingIntent.getBroadcast(context, requestCode(r.id, index), intent, FLAGS)
    }

    /**
     * Button [index] of [r] that opens [link] (Dart `NudgeAction.route`): the
     * one link intent ([Links.viewIntent], so app lock and the shell's route
     * handler apply as for a tap), immutable, with the button's own request
     * code. Its link keeps it apart from the notification's tap.
     */
    fun linkIntent(context: Context, r: NudgeRequest, index: Int, link: String): PendingIntent =
        PendingIntent.getActivity(context, requestCode(r.id, index), Links.viewIntent(context, link), FLAGS)

    private val seq = AtomicInteger()

    /** Stores [tap] for the `nudgeAction` job (encrypted, like every store value). */
    fun store(context: Context, tap: NudgeTap, atMillis: Long) {
        val json = JSONObject()
            .put("kind", tap.kind)
            .put("tag", tap.tag)
            .put("action", tap.action)
            .put("at", atMillis)
            .toString()
        CaptureQueue.get(context).aiPut(key(atMillis, seq.getAndIncrement() and 0xffff), json)
    }
}

/**
 * Receives a tap on a notification's button. Not exported (manifest): only
 * the app's own PendingIntents reach it. Stores the tap, removes the
 * notification at once (the job also cancels it, and any held copy, through
 * `NudgeCenter`), and schedules the `nudgeAction` job now; works with the
 * app closed. Logs no tag or action (they may name a payee).
 */
class NudgeActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != NudgeActions.ACTION) return
        val tap = NudgeTap.of(
            intent.getStringExtra(NudgeActions.EXTRA_KIND),
            intent.getStringExtra(NudgeActions.EXTRA_TAG),
            intent.getStringExtra(NudgeActions.EXTRA_ACTION),
        ) ?: return
        val id = intent.getIntExtra(NudgeActions.EXTRA_ID, 0)
        val app = context.applicationContext
        val pending = goAsync()
        Thread {
            try {
                val now = System.currentTimeMillis()
                NudgeActions.store(app, tap, now)
                Notifier.cancel(app, id)
                AiJobWorker.schedule(app, NudgeActions.JOB, now)
            } catch (e: Exception) {
                Log.w("MoneyNudge", "action not stored: ${e.javaClass.simpleName}")
            } finally {
                pending.finish()
            }
        }.start()
    }
}
