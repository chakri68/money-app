/// The picture "Split on WhatsApp" sends (F6; owner, 2026-12-24): the
/// payment, who owes what and, with the owner's UPI id, a UPI QR to scan
/// (UPI apps refuse person-to-person pay links with an amount; scanning a
/// QR is the way they offer). Drawn offscreen with `dart:ui`, nothing
/// shown; the colours and fonts are the app's ([AppColors], [AppFonts]).
library;

import 'dart:typed_data' show Uint8List;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:qr/qr.dart';

import 'reminders.dart' show SplitCard, SplitReminder;
import 'theme.dart';

/// [card] as a PNG, [width] pixels wide, in [colors] (the QR stays dark on
/// light, in [qrColors], whatever the theme: scanners need it).
Future<Uint8List> drawSplitCard(
  SplitCard card, {
  required AppColors colors,
  AppColors qrColors = AppColors.light,
  double width = 1080,
}) async {
  const pad = 72.0;
  final inner = width - 2 * pad;
  final paints = <void Function(Canvas, double)>[];
  var y = pad;

  TextPainter text(String s, double size, Color color, {String font = AppFonts.body, FontWeight weight = FontWeight.w400, double? max}) =>
      TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(fontFamily: font, fontSize: size, color: color, fontWeight: weight, height: 1.25),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 3,
        ellipsis: '…',
      )..layout(maxWidth: max ?? inner);

  void line(TextPainter p, {double gap = 0, bool right = false}) {
    final at = y;
    paints.add((c, _) => p.paint(c, Offset(right ? width - pad - p.width : pad, at)));
    y += p.height + gap;
  }

  void row(String left, String right, {Color? color, FontWeight weight = FontWeight.w500}) {
    final r = text(right, 40, color ?? colors.text, font: AppFonts.display, weight: FontWeight.w600);
    final l = text(left, 40, color ?? colors.text, weight: weight, max: inner - r.width - 32);
    final at = y;
    paints.add((c, _) {
      l.paint(c, Offset(pad, at));
      r.paint(c, Offset(width - pad - r.width, at));
    });
    y += (l.height > r.height ? l.height : r.height) + 22;
  }

  void rule({double gap = 36}) {
    final at = y;
    paints.add((c, _) => c.drawRect(Rect.fromLTWH(pad, at, inner, 2), Paint()..color = colors.border));
    y += 2 + gap;
  }

  line(text('Split', 32, colors.muted, weight: FontWeight.w500), gap: 8);
  line(text(card.title, 60, colors.text, font: AppFonts.display, weight: FontWeight.w700), gap: 10);
  line(text(_date(card.at), 32, colors.muted), gap: 36);
  line(text(SplitReminder.rupees(card.totalMinor), 104, colors.text, font: AppFonts.display, weight: FontWeight.w700), gap: 4);
  line(text('Split ${card.ways} ways', 34, colors.muted), gap: 40);
  rule();
  for (final (name, minor) in card.owing) {
    row(name, SplitReminder.rupees(minor));
  }
  if (card.yourMinor > 0) row('You', SplitReminder.rupees(card.yourMinor), color: colors.muted, weight: FontWeight.w400);

  if (card.qr case final link?) {
    y += 14;
    rule(gap: 48);
    const box = 520.0;
    const quiet = 36.0;
    final qr = QrImage(QrCode(payload: QrPayload.fromString(link.toString()), errorCorrectLevel: QrErrorCorrectLevel.medium));
    final left = (width - box) / 2;
    final top = y;
    paints.add((c, _) {
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(left, top, box, box), const Radius.circular(28)),
        Paint()..color = qrColors.card,
      );
      // Whole-pixel modules, centred, no anti-aliasing: no seams.
      final n = qr.moduleCount;
      final cell = ((box - 2 * quiet) / n).floorToDouble();
      final x0 = (left + (box - cell * n) / 2).roundToDouble();
      final y0 = (top + (box - cell * n) / 2).roundToDouble();
      final dark = Paint()
        ..color = qrColors.text
        ..isAntiAlias = false;
      for (var r = 0; r < n; r++) {
        for (var col = 0; col < n; col++) {
          if (qr.isDark(r, col)) c.drawRect(Rect.fromLTWH(x0 + col * cell, y0 + r * cell, cell, cell), dark);
        }
      }
    });
    y += box + 32;
    final pay = card.payTo!;
    final ask = switch (card.qrAmountMinor) {
      null => 'Type in what you owe',
      final a when card.owing.length > 1 => '${SplitReminder.rupees(a)} each',
      final a => SplitReminder.rupees(a),
    };
    for (final (s, size, color, w) in [
      ('Scan to pay ${pay.name ?? 'me'} · $ask', 36.0, colors.text, FontWeight.w600),
      ('UPI ID ${pay.vpa}', 32.0, colors.muted, FontWeight.w400),
    ]) {
      final p = text(s, size, color, weight: w);
      final at = y;
      paints.add((c, _) => p.paint(c, Offset((width - p.width) / 2, at)));
      y += p.height + 8;
    }
  }
  y += pad - 8;

  final height = y;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = colors.card);
  for (final p in paints) {
    p(canvas, width);
  }
  final image = await recorder.endRecording().toImage(width.round(), height.ceil());
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Mon, 21 Dec 2026".
String _date(DateTime at) => '${_days[at.weekday - 1]}, ${at.day} ${_months[at.month - 1]} ${at.year}';
