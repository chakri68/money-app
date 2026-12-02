import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart';

import '../../app/amount.dart';
import '../../app/glass.dart';

/// Temporary: renders a sample food-delivery split from the domain engine so
/// the wiring can be checked on device. Replaced by the real split editor in P2.
class SplitsPage extends StatelessWidget {
  const SplitsPage({super.key});

  static const sampleOrder = Bill(
    participants: ['You', 'Asha', 'Ravi'],
    lines: [
      BillLine(
          id: 'paneer',
          description: 'Paneer tikka',
          amountMinor: 32000,
          taxRateBp: 500,
          weights: {'You': 1, 'Asha': 1}),
      BillLine(
          id: 'biryani',
          description: 'Veg biryani',
          amountMinor: 28000,
          taxRateBp: 500,
          weights: {'Ravi': 1}),
      BillLine(
          id: 'coke',
          description: 'Coke ×3',
          amountMinor: 18000,
          taxRateBp: 500,
          weights: {'You': 1, 'Asha': 1, 'Ravi': 1}),
    ],
    adjustments: [
      BillAdjustment(
          kind: AdjustmentKind.tax,
          label: 'GST 5%',
          amountMinor: 3900,
          onlyTaxRateBp: 500),
      BillAdjustment(
          kind: AdjustmentKind.deliveryFee, label: 'Delivery', amountMinor: 4000),
      BillAdjustment(
          kind: AdjustmentKind.platformFee,
          label: 'Platform fee',
          amountMinor: 1000,
          basis: AdjustmentBasis.equal),
      BillAdjustment(
          kind: AdjustmentKind.discount, label: 'Coupon', amountMinor: -10000),
      BillAdjustment(
          kind: AdjustmentKind.tip,
          label: 'Tip',
          amountMinor: 2000,
          basis: AdjustmentBasis.assigned,
          assignedTo: 'You'),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final result = splitBill(sampleOrder);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      children: [
        Text('Splits', style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Row(children: [
          Text('Sample order · ', style: t.bodyMedium),
          Amount(result.billTotalMinor, style: t.bodyMedium),
        ]),
        const SizedBox(height: 12),
        Glass(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            for (final p in sampleOrder.participants)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(p),
                trailing: Amount(result.shareOf(p), style: t.titleMedium),
              ),
          ]),
        ),
      ],
    );
  }
}
