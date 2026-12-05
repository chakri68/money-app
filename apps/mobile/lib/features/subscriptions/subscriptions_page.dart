import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/insights.dart' show categoryOfKey, daysBetween;
import '../../app/money_source.dart';
import '../../app/money_view.dart';
import '../../app/payee_memory.dart';
import '../../app/settings_frame.dart';
import '../../app/snapshot.dart';
import '../../app/subscriptions.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../activity/txn_row.dart' show CategoryBadge;

/// Opens a payment's sheet (the route opener's, with its sources).
typedef OpenPayment = Future<void> Function(BuildContext context, Txn txn);

/// Opens the Subscriptions page over [context] (`money://subscriptions`: a
/// renewal heads-up, Upcoming's "See all", Settings).
Future<void> showSubscriptions(
  BuildContext context, {
  required MoneyModel money,
  required PayeeActions payees,
  required OpenPayment openPayment,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => SubscriptionsPage(money: money, payees: payees, openPayment: openPayment),
  ),
);

/// The Subscriptions page (T10): what renews when, from the insights the
/// job saved (`MoneySnapshot.subscriptions`); it follows [money]. "Not a
/// subscription" is one payee-memory write through [payees].
class SubscriptionsPage extends StatelessWidget {
  const SubscriptionsPage({super.key, required this.money, required this.payees, required this.openPayment});
  final MoneyModel money;
  final PayeeActions payees;
  final OpenPayment openPayment;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: money,
    builder: (context, _) => switch (money.snapshot) {
      final data? => SubscriptionsView(data: data, payees: payees, openPayment: openPayment),
      null => const SettingsFrame(title: 'Subscriptions', children: []),
    },
  );
}

/// The Subscriptions page over one snapshot.
class SubscriptionsView extends StatefulWidget {
  const SubscriptionsView({super.key, required this.data, required this.payees, required this.openPayment});
  final MoneySnapshot data;
  final PayeeActions payees;
  final OpenPayment openPayment;

  @override
  State<SubscriptionsView> createState() => _SubscriptionsViewState();
}

class _SubscriptionsViewState extends State<SubscriptionsView> {
  var _showStopped = false;
  var _showHidden = false;

  Future<void> _notOne(Subscription s) async {
    final messenger = ScaffoldMessenger.of(context);
    await widget.payees.setNotSubscription(s.payee, not: true);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${s.title} is no longer listed as a subscription.'),
          action: SnackBarAction(label: 'Undo', onPressed: () => widget.payees.setNotSubscription(s.payee, not: false)),
        ),
      );
  }

  void _open(Subscription s) {
    final txn = widget.data.txns.where((t) => t.id != null && t.id == s.lastId).firstOrNull;
    if (txn != null) widget.openPayment(context, txn);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final subs = widget.data.subscriptions;
    final now = widget.data.asOf;
    Widget row(Subscription s) => _SubscriptionRow(
      s,
      key: ValueKey('subscription-${s.recurrence.payeeKey}-${s.cadence.name}'),
      now: now,
      onTap: () => _open(s),
      onNotOne: () => _notOne(s),
    );
    return SettingsFrame(
      title: 'Subscriptions',
      children: [
        const SizedBox(height: Space.lg),
        if (subs.isEmpty && !widget.data.recurrencesSaved)
          const StateCard(
            key: ValueKey('subscriptions-looking'),
            icon: Icons.autorenew,
            tone: StateTone.muted,
            title: 'Looking for subscriptions…',
            detail: 'Your payments are being checked for plans that renew. This page fills in when that is done.',
          )
        else if (subs.isEmpty)
          const StateCard(
            icon: Icons.autorenew,
            tone: StateTone.muted,
            title: 'No subscriptions found yet',
            detail:
                'Plans that charge the same amount every month, quarter or year show here after three payments '
                '(two for a yearly plan), with when each renews. To find them sooner, import older messages: '
                'Settings, Messages, Track from.',
          )
        else ...[
          Surface(
            key: const ValueKey('subscriptions-total'),
            padding: const EdgeInsets.all(Space.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('On subscriptions', style: labelStyle(context)),
                const SizedBox(height: Space.xs),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Amount(
                          subs.monthlyMinor,
                          compact: true,
                          style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.xs),
                    Text('a month', style: t.titleSmall?.copyWith(color: c.muted)),
                  ],
                ),
                const SizedBox(height: Space.xs),
                Text(
                  subs.live.isEmpty
                      ? 'None renewing now'
                      : '${subs.live.length} renewing · next ${subs.live.first.title} '
                            '${relativeDay(subs.live.first.nextAt, now)}',
                  style: t.bodySmall?.copyWith(color: c.muted),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (subs.live.isNotEmpty) ...[
            const SectionHeading('Renewing'),
            Surface(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
              child: RowGroup(indent: 52, children: [for (final s in subs.live) row(s)]),
            ),
          ],
          if (subs.stopped.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            Surface(
              key: const ValueKey('subscriptions-stopped'),
              padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    key: const ValueKey('subscriptions-stopped-toggle'),
                    borderRadius: BorderRadius.circular(Radii.tile),
                    onTap: () => setState(() => _showStopped = !_showStopped),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.md),
                      child: Row(
                        children: [
                          Expanded(child: Text('Stopped', style: t.titleSmall)),
                          Text('${subs.stopped.length}', style: t.bodyMedium?.copyWith(color: c.muted)),
                          const SizedBox(width: Space.xs),
                          Icon(_showStopped ? Icons.expand_less : Icons.expand_more, color: c.muted),
                        ],
                      ),
                    ),
                  ),
                  if (_showStopped) ...[
                    Divider(height: 1, color: c.border),
                    RowGroup(indent: 52, children: [for (final s in subs.stopped) row(s)]),
                  ],
                ],
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.lg, Space.xs, 0),
            child: Text(
              'Found from payments that repeat at a steady price. Not a subscription? Tap the three dots on its '
              'row and choose Not a subscription. Renewal heads-ups come two days before (Settings, Notifications).',
              style: t.bodySmall?.copyWith(color: c.muted),
            ),
          ),
        ],
        if (subs.hidden.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Surface(
            key: const ValueKey('subscriptions-hidden'),
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  key: const ValueKey('subscriptions-hidden-toggle'),
                  borderRadius: BorderRadius.circular(Radii.tile),
                  onTap: () => setState(() => _showHidden = !_showHidden),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.md),
                    child: Row(
                      children: [
                        Expanded(child: Text('Not subscriptions', style: t.titleSmall)),
                        Text('${subs.hidden.length}', style: t.bodyMedium?.copyWith(color: c.muted)),
                        const SizedBox(width: Space.xs),
                        Icon(_showHidden ? Icons.expand_less : Icons.expand_more, color: c.muted),
                      ],
                    ),
                  ),
                ),
                if (_showHidden) ...[
                  Divider(height: 1, color: c.border),
                  for (final s in subs.hidden)
                    Padding(
                      key: ValueKey('subscription-hidden-${s.recurrence.payeeKey}-${s.cadence.name}'),
                      padding: const EdgeInsets.symmetric(vertical: Space.sm),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s.title, style: t.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                                Text(
                                  '${inr(s.amountMinor)} ${cadencePer(s.cadence)}',
                                  style: t.bodySmall?.copyWith(color: c.muted),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => widget.payees.setNotSubscription(s.payee, not: false),
                            child: const Text('Show again'),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SubscriptionRow extends StatelessWidget {
  const _SubscriptionRow(this.s, {super.key, required this.now, required this.onTap, required this.onNotOne});
  final Subscription s;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback onNotOne;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final muted = t.bodySmall?.copyWith(color: c.muted);
    final when = s.stopped
        ? 'Last paid ${dayMonth(s.recurrence.lastAt)}'
        : daysBetween(now, s.nextAt) < 0
        ? 'Was due ${dayMonth(s.nextAt)}'
        : 'Next ${dayMonth(s.nextAt)} · ${relativeDay(s.nextAt, now)}';
    final up = s.priceRoseAsOf(now) && !s.stopped;
    final row = Padding(
      padding: EdgeInsets.only(top: Space.md, bottom: up ? Space.sm : Space.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CategoryBadge(categoryOfKey(s.recurrence.category), size: 40),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.title, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: Space.xxs),
                Text(
                  '${cadenceLabel(s.cadence)}${s.mandate ? ' · AutoPay' : ''}',
                  style: muted,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(when, style: muted, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          Amount(s.amountMinor, paiseIfAny: true, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          PopupMenuButton<void>(
            tooltip: 'More',
            icon: Icon(Icons.more_vert, color: c.muted, size: 20),
            padding: EdgeInsets.zero,
            itemBuilder: (_) => [PopupMenuItem(onTap: onNotOne, child: const Text('Not a subscription'))],
          ),
        ],
      ),
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.tile),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row,
          // The price rise under the row, from the text's edge to the card's.
          if (up)
            Padding(
              padding: const EdgeInsets.only(left: 40 + Space.md, bottom: Space.md),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _PriceUp(from: s.previousMinor!, to: s.amountMinor),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Price went up ₹499 → ₹649" on a soft red pill.
class _PriceUp extends StatelessWidget {
  const _PriceUp({required this.from, required this.to});
  final int from;
  final int to;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final style = t.labelSmall?.copyWith(color: c.onNegativeSoft, fontWeight: FontWeight.w600);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xxs),
      decoration: BoxDecoration(color: c.negativeSoft, borderRadius: BorderRadius.circular(Radii.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.trending_up, size: 14, color: c.onNegativeSoft),
          const SizedBox(width: Space.xs),
          Flexible(
            child: Text('Price went up ', style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Amount(from, paiseIfAny: true, style: style),
          Text(' → ', style: style),
          Amount(to, paiseIfAny: true, style: style),
        ],
      ),
    );
  }
}

/// Settings' way to the Subscriptions page.
class SubscriptionsSettingsSection extends StatelessWidget {
  const SubscriptionsSettingsSection({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading('Subscriptions'),
        Surface(
          key: const ValueKey('settings-subscriptions'),
          onTap: onOpen,
          padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Renewals and prices', style: t.titleSmall),
                    const SizedBox(height: Space.xxs),
                    Text('What renews when, and what it costs a month', style: t.bodySmall?.copyWith(color: c.muted)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: c.muted),
            ],
          ),
        ),
      ],
    );
  }
}
