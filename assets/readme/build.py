"""Builds the README artwork in this folder from the app's own brand.

Colours are the app's tokens (`apps/mobile/lib/app/theme.dart`, dark theme),
the mark is the launcher icon's `m` monogram (`docs/design/philosophy.md` §3),
and all text is outlined from the fonts the app bundles (Manrope, Geist), so
GitHub shows it exactly as designed without loading any font.

    uv run --with fonttools --with uharfbuzz python assets/readme/build.py

The sample message is synthetic (see fixtures/README.md).
"""

from pathlib import Path

import uharfbuzz as hb
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[2]
OUT = Path(__file__).resolve().parent
FONTS = ROOT / 'apps/mobile/assets/fonts'

# App tokens (dark theme).
BG = '#151915'
CARD = '#202720'
RAISED = '#2A342B'
BORDER = '#465247'
TEXT = '#F6F4EC'
MUTED = '#AAB5A9'
FAINT = '#7A8679'
PEAR = '#DDF58A'
INK = '#202A20'
LILAC = '#BDB1E1'
NEGATIVE = '#FFADA1'


class Face:
    """One font at one weight: shaped by HarfBuzz, outlined by fontTools."""

    def __init__(self, path: Path, weight: int):
        data = path.read_bytes()
        self.hb_font = hb.Font(hb.Face(data))
        self.hb_font.set_variations({'wght': weight})
        self.tt = instantiateVariableFont(TTFont(path), {'wght': weight})
        self.glyphs = self.tt.getGlyphSet()
        self.order = self.tt.getGlyphOrder()
        self.upem = self.tt['head'].unitsPerEm

    def width(self, text: str, size: float) -> float:
        buf = self._shape(text)
        return sum(p.x_advance for p in buf.glyph_positions) * size / self.upem

    def _shape(self, text: str):
        buf = hb.Buffer()
        buf.add_str(text)
        buf.guess_segment_properties()
        hb.shape(self.hb_font, buf, {'kern': True, 'liga': True})
        return buf

    def path(self, text: str, size: float, x: float, y: float, anchor: str = 'start') -> str:
        """SVG path data for [text] with its baseline at [y]."""
        if anchor == 'middle':
            x -= self.width(text, size) / 2
        elif anchor == 'end':
            x -= self.width(text, size)
        buf = self._shape(text)
        scale = size / self.upem
        pen = SVGPathPen(self.glyphs, ntos=lambda v: f"{v:.1f}".rstrip("0").rstrip("."))
        cx = 0
        for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
            name = self.order[info.codepoint]
            gx = x + (cx + pos.x_offset) * scale
            gy = y - pos.y_offset * scale
            self.glyphs[name].draw(TransformPen(pen, (scale, 0, 0, -scale, gx, gy)))
            cx += pos.x_advance
        return pen.getCommands()


manrope_800 = Face(FONTS / 'manrope/Manrope-Variable.ttf', 800)
manrope_700 = Face(FONTS / 'manrope/Manrope-Variable.ttf', 700)
manrope_500 = Face(FONTS / 'manrope/Manrope-Variable.ttf', 500)
geist_400 = Face(FONTS / 'geist/Geist-Variable.ttf', 400)
geist_500 = Face(FONTS / 'geist/Geist-Variable.ttf', 500)
geist_600 = Face(FONTS / 'geist/Geist-Variable.ttf', 600)


def text(face: Face, s: str, size: float, x: float, y: float, fill: str, anchor: str = 'start') -> str:
    return f'<path fill="{fill}" d="{face.path(s, size, x, y, anchor)}"/>'


def monogram(x: float, y: float, size: float) -> str:
    """The launcher icon: ink `m` on a pear tile, from the 140-unit artboard."""
    s = size / 140
    return (
        f'<g transform="translate({x} {y}) scale({s:.4f})">'
        f'<rect width="140" height="140" rx="34" fill="{PEAR}"/>'
        f'<path d="M34 95 V60 C34 37 67 37 70 60 V95 M70 60 C73 37 106 37 106 60 V95" '
        f'fill="none" stroke="{INK}" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>'
        '</g>'
    )


def check(x: float, y: float, colour: str) -> str:
    return (f'<path d="M{x} {y} l5 5 l10 -11" fill="none" stroke="{colour}" '
            'stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>')


def chip(face: Face, label: str, x: float, y: float, h: float = 44, size: float = 18) -> tuple[str, float]:
    """A pill with a pear dot; returns the markup and its width."""
    w = face.width(label, size) + 58
    out = (f'<rect x="{x}" y="{y}" width="{w:.1f}" height="{h}" rx="{h / 2}" fill="{CARD}" stroke="{BORDER}"/>'
           f'<circle cx="{x + 24}" cy="{y + h / 2}" r="5" fill="{PEAR}"/>'
           + text(face, label, size, x + 40, y + h / 2 + size * 0.36, TEXT))
    return out, w


def hero() -> str:
    W, H = 1200, 440
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" '
        'role="img" aria-labelledby="title desc">',
        '<title id="title">the money app.</title>',
        '<desc id="desc">The app icon, a lowercase m on a pear tile, above the name "the money app." '
        'and the tagline "Money, minus the noise.": private personal finance for Android that reads '
        'bank SMS on the phone, with no internet permission.</desc>',
        f'<rect width="{W}" height="{H}" rx="28" fill="{BG}"/>',
        # The m's arches, very faint, as the backdrop.
        f'<path d="M-40 520 V250 C-40 40 300 40 330 250 V520 M330 250 C360 40 700 40 700 250 V520" '
        f'fill="none" stroke="{CARD}" stroke-width="60" stroke-linecap="round" transform="translate(250 -40) scale(1)" opacity="0.9"/>',
        monogram(W / 2 - 52, 48, 104),
    ]
    # Wordmark: "the money app" in paper, the period in pear.
    size = 82
    word, dot = 'the money app', '.'
    ww = manrope_800.width(word, size) + manrope_800.width(dot, size)
    x0 = W / 2 - ww / 2
    parts.append(text(manrope_800, word, size, x0, 250, TEXT))
    parts.append(text(manrope_800, dot, size, x0 + manrope_800.width(word, size), 250, PEAR))
    parts.append(text(manrope_500, 'Money, minus the noise.', 28, W / 2, 298, MUTED, 'middle'))
    # Chips, centred as a row.
    labels = ['Reads bank SMS', 'On-device AI, checked by code', 'No internet permission']
    widths = [geist_500.width(l, 18) + 58 for l in labels]
    gap = 14
    x = W / 2 - (sum(widths) + gap * (len(labels) - 1)) / 2
    for label in labels:
        markup, w = chip(geist_500, label, x, 340)
        parts.append(markup)
        x += w + gap
    parts.append('</svg>')
    return '\n'.join(parts)


def how_it_works() -> str:
    W, H = 1200, 384
    cw, ch, top = 328, 250, 96
    xs = [56, 436, 816]
    p = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" '
        'role="img" aria-labelledby="title desc">',
        '<title id="title">How a payment is read</title>',
        '<desc id="desc">A bank SMS is read on the phone by the local model; code checks every field '
        'against the message; the result is one transaction in the ledger. The sample message is synthetic.</desc>',
        f'<rect width="{W}" height="{H}" rx="28" fill="{BG}"/>',
        text(manrope_700, 'How a payment is read', 30, 56, 62, TEXT),
        text(geist_400, 'All on the phone. Sample message is made up.', 18, W - 56, 62, FAINT, 'end'),
    ]
    # Step labels with numbers.
    steps = [('1', 'A bank SMS arrives', PEAR), ('2', 'Read and checked', LILAC), ('3', 'One transaction', PEAR)]
    for (n, label, c), x in zip(steps, xs):
        p.append(f'<rect x="{x}" y="{top}" width="{cw}" height="{ch}" rx="22" fill="{CARD}" stroke="{BORDER}"/>')
        p.append(f'<circle cx="{x + 34}" cy="{top + 36}" r="14" fill="{c}"/>')
        p.append(text(geist_600, n, 16, x + 34, top + 42, INK, 'middle'))
        p.append(text(geist_600, label, 19, x + 58, top + 43, TEXT))
    # Arrows between cards, in the gaps.
    for a, b in ((xs[0] + cw, xs[1]), (xs[1] + cw, xs[2])):
        y = top + ch / 2
        p.append(f'<path d="M{a + 12} {y} H{b - 14}" stroke="{BORDER}" stroke-width="3" stroke-linecap="round"/>')
        p.append(f'<path d="M{b - 22} {y - 8} l8 8 l-8 8" fill="none" stroke="{MUTED}" '
                 'stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>')
    # 1: the SMS as a message bubble.
    x = xs[0]
    p.append(f'<rect x="{x + 22}" y="{top + 72}" width="{cw - 44}" height="150" rx="18" fill="{RAISED}"/>')
    p.append(text(geist_500, 'AX-HDFCBK', 14, x + 40, top + 100, FAINT))
    sms = ['Rs.450.00 debited from', 'HDFC Bank Card XX1234 to', 'zomato.payu@hdfcbank on', '01-12-26. UPI Ref', '612345678901.']
    for i, line in enumerate(sms):
        p.append(text(geist_400, line, 17, x + 40, top + 128 + i * 21, TEXT))
    # 2: fields, each with a check.
    x = xs[1]
    rows = [('Amount', '450.00'), ('Account', 'XX1234'), ('Payee', 'zomato.payu@…'), ('Reference', '…5678901')]
    for i, (k, v) in enumerate(rows):
        y = top + 92 + i * 34
        p.append(check(x + 28, y - 8, LILAC))
        p.append(text(geist_400, k, 17, x + 54, y, MUTED))
        p.append(text(geist_500, v, 17, x + cw - 26, y, TEXT, 'end'))
    p.append(f'<rect x="{x + 22}" y="{top + 206}" width="{cw - 44}" height="30" rx="15" fill="{LILAC}" opacity="0.16"/>')
    p.append(text(geist_500, 'Model reads it · code checks it', 15, x + cw / 2, top + 226, LILAC, 'middle'))
    # 3: the ledger row.
    x = xs[2]
    p.append(f'<rect x="{x + 22}" y="{top + 72}" width="{cw - 44}" height="96" rx="18" fill="{RAISED}"/>')
    p.append(f'<circle cx="{x + 62}" cy="{top + 120}" r="20" fill="{PEAR}"/>')
    p.append(text(manrope_800, 'Z', 18, x + 62, top + 126.5, INK, 'middle'))
    p.append(text(geist_600, 'Zomato', 19, x + 94, top + 114, TEXT))
    p.append(text(geist_400, 'Food · Card ••1234', 15, x + 94, top + 138, MUTED))
    p.append(text(geist_600, '−₹450', 19, x + cw - 38, top + 126, TEXT, 'end'))
    p.append(text(geist_400, 'SMS, statement row and receipt', 15, x + 26, top + 200, MUTED))
    p.append(text(geist_400, 'merge into this one payment.', 15, x + 26, top + 222, MUTED))
    p.append('</svg>')
    return '\n'.join(p)


if __name__ == '__main__':
    (OUT / 'hero.svg').write_text(hero() + '\n')
    (OUT / 'how-it-works.svg').write_text(how_it_works() + '\n')
    print('wrote', OUT / 'hero.svg', OUT / 'how-it-works.svg')
