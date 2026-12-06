package app.money.money_app.capture

import app.money.money_app.R
import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import app.money.money_app.Links

/** One Android notification channel: what a kind of nudge posts on. */
data class NudgeChannel(val id: String, val name: String, val importance: Int)

/**
 * A channel per nudge kind (Dart `NudgeKind`, same names). New payments keep
 * the "transactions" channel they always used, so its system settings stay.
 */
object NudgeChannels {
    private val byKind = linkedMapOf(
        "newPayment" to NudgeChannel("transactions", "Transactions", NotificationManagerCompat.IMPORTANCE_DEFAULT),
        "askCategory" to NudgeChannel("ask", "Questions about payments", NotificationManagerCompat.IMPORTANCE_DEFAULT),
        // Takes the place of a payment's own notification once its reading
        // settled (T20): quiet, so the payment never sounds twice.
        "quickLabel" to NudgeChannel("labels", "Quick labels", NotificationManagerCompat.IMPORTANCE_LOW),
        "budget" to NudgeChannel("budget", "Budget alerts", NotificationManagerCompat.IMPORTANCE_DEFAULT),
        "digest" to NudgeChannel("digest", "Spending summary", NotificationManagerCompat.IMPORTANCE_LOW),
        "renewal" to NudgeChannel("renewals", "Renewals", NotificationManagerCompat.IMPORTANCE_DEFAULT),
        "billDue" to NudgeChannel("bills", "Card bills", NotificationManagerCompat.IMPORTANCE_HIGH),
        "unusual" to NudgeChannel("unusual", "Unusual charges", NotificationManagerCompat.IMPORTANCE_HIGH),
        "settled" to NudgeChannel("splits", "Splits settled", NotificationManagerCompat.IMPORTANCE_DEFAULT),
        "backup" to NudgeChannel("backup", "Backup reminders", NotificationManagerCompat.IMPORTANCE_LOW),
    )

    val kinds: Set<String> get() = byKind.keys

    fun forKind(kind: String): NudgeChannel? = byKind[kind]
}

/**
 * A button on a notification (Dart `NudgeAction`): what it does, its text,
 * and the `money://` link it opens instead, if any (T21: a quick label's
 * "Other…" opens the payment's category picker; no tap is stored).
 */
data class NudgeButton(val id: String, val label: String, val route: String? = null)

/**
 * One notification as `NudgeCenter` decided it (Dart `ShownNudge.toMap`),
 * validated: a known kind, bounded text, a link only when it is one of ours,
 * at most [NudgeActions.MAX] buttons with valid ids (only with a tag, which
 * a tap carries back).
 */
data class NudgeRequest(
    val id: Int,
    val kind: String,
    val channel: NudgeChannel,
    val title: String,
    val body: String,
    val lockScreen: String,
    val showDetails: Boolean,
    val high: Boolean,
    val route: String?,
    val tag: String? = null,
    val actions: List<NudgeButton> = emptyList(),
) {
    companion object {
        fun from(args: Map<*, *>): NudgeRequest {
            val kind = args["kind"] as? String ?: throw IllegalArgumentException("kind")
            val channel = NudgeChannels.forKind(kind) ?: throw IllegalArgumentException("unknown kind")
            val tag = (args["tag"] as? String)?.takeIf(NudgeActions::validTag)
            val actions = if (tag == null) emptyList() else (args["actions"] as? List<*>).orEmpty().mapNotNull {
                val a = it as? Map<*, *> ?: return@mapNotNull null
                val id = (a["id"] as? String)?.takeIf(NudgeActions::validAction) ?: return@mapNotNull null
                val label = (a["label"] as? String)?.take(NudgeActions.MAX_LABEL)?.takeIf { l -> l.isNotBlank() }
                    ?: return@mapNotNull null
                // A link that is not ours drops the button (it would act on nothing).
                val route = when (val l = a["route"]) {
                    null -> null
                    is String -> l.takeIf(Links::isAppLink) ?: return@mapNotNull null
                    else -> return@mapNotNull null
                }
                NudgeButton(id, label, route)
            }.take(NudgeActions.MAX)
            val title = (args["title"] as? String)?.take(80) ?: throw IllegalArgumentException("title")
            val body = (args["body"] as? String)?.take(200) ?: throw IllegalArgumentException("body")
            val lockScreen = (args["lockScreen"] as? String)?.take(80) ?: throw IllegalArgumentException("lockScreen")
            val id = (args["id"] as? Number)?.toInt() ?: throw IllegalArgumentException("id")
            return NudgeRequest(
                id = id,
                kind = kind,
                channel = channel,
                title = title,
                body = body,
                lockScreen = lockScreen,
                showDetails = args["showDetails"] == true,
                high = args["priority"] == "high",
                route = (args["route"] as? String)?.takeIf(Links::isAppLink),
                tag = tag,
                actions = actions,
            )
        }
    }
}

/**
 * The only place that posts notifications (F3). Dart's `NudgeCenter`
 * decides what to show; this posts it on its kind's channel, with the
 * redacted lock-screen version, a tap that opens its `money://` link, and
 * its buttons, each an explicit broadcast to the app's own non-exported
 * [NudgeActionReceiver] (never a link: [NudgeActions]).
 */
object Notifier {
    fun cancel(context: Context, id: Int) {
        NotificationManagerCompat.from(context).cancel(id)
    }

    /** The ids of the app's notifications on screen now (T20: a quick label replaces only one still shown). */
    fun active(context: Context): List<Int>? =
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) null
        else context.getSystemService(NotificationManager::class.java).activeNotifications.map { it.id }

    private fun ensureChannel(context: Context, c: NudgeChannel) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(NotificationManager::class.java)
            if (nm.getNotificationChannel(c.id) == null) {
                nm.createNotificationChannel(NotificationChannel(c.id, c.name, c.importance))
            }
        }
    }

    fun canNotify(context: Context): Boolean =
        NotificationManagerCompat.from(context).areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < 33 ||
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED)

    fun post(context: Context, r: NudgeRequest) {
        if (!canNotify(context)) return
        ensureChannel(context, r.channel)
        // The one link intent (Links.viewIntent), else the app as launched.
        val open = if (r.route != null) {
            Links.viewIntent(context, r.route)
        } else {
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.addFlags(Links.OPEN_FLAGS)
        }
        // One request code per notification, so each keeps its own link.
        val tap = open?.let {
            PendingIntent.getActivity(
                context,
                r.id,
                it,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }
        // The lock screen shows only this, unless the user chose details.
        val public = NotificationCompat.Builder(context, r.channel.id)
            .setSmallIcon(R.drawable.ic_stat_money)
            .setContentTitle(r.lockScreen)
            .build()
        val b = NotificationCompat.Builder(context, r.channel.id)
            .setSmallIcon(R.drawable.ic_stat_money)
            .setContentTitle(r.title)
            .setContentText(r.body)
            // Expanded: every line of the body (a digest's lines); collapsed:
            // the title and the first line.
            .setStyle(NotificationCompat.BigTextStyle().bigText(r.body))
            .setVisibility(
                if (r.showDetails) NotificationCompat.VISIBILITY_PUBLIC else NotificationCompat.VISIBILITY_PRIVATE,
            )
            .setPublicVersion(public)
            .setPriority(if (r.high) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_DEFAULT)
            .setContentIntent(tap)
            .setAutoCancel(true)
        r.actions.forEachIndexed { i, a ->
            // A button with a link opens it; "Open" opens the nudge's own
            // link, as a tap on it does (no tap stored either way); every
            // other button reaches the receiver.
            val intent = when (NudgeActions.intentFor(a)) {
                NudgeActions.ButtonIntent.LINK -> NudgeActions.linkIntent(context, r, i, a.route!!)
                NudgeActions.ButtonIntent.OPEN -> tap
                NudgeActions.ButtonIntent.TAP -> NudgeActions.pendingIntent(context, r, i, a)
            }
            if (intent != null) b.addAction(0, a.label, intent)
        }
        val n = b.build()
        try {
            NotificationManagerCompat.from(context).notify(r.id, n)
        } catch (_: SecurityException) {
        }
    }
}
