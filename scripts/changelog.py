#!/usr/bin/env python3
"""One changelog, three places: GitHub releases, the website, Google Play.

CHANGELOG.md (repo root) is the source. This script reads it and writes:

  notes VERSION       the GitHub release body for VERSION (markdown, stdout)
  whatsnew VERSION    Play's "What's new" for VERSION (plain text, <= 500 chars)
  html OUT            the website page (thingsintheory.com/money/changes/)
  check               CHANGELOG.md is well formed, plus this script's own tests

notes and whatsnew fail (exit 1) if VERSION has no section, or if it is still
"(unreleased)": date it before tagging. Standard library only.
"""

from __future__ import annotations

import html
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CHANGELOG = ROOT / "CHANGELOG.md"
TESTER_MARK = "— from tester feedback"
PLAY_LIMIT = 500
CHANGES_URL = "https://thingsintheory.com/money/changes/"
PLAY_MORE = "• And more: " + CHANGES_URL
HEADING = re.compile(r"^## (\d+\.\d+\.\d+) \(([^)]+)\)\s*$")
DATE = re.compile(r"^\d{1,2} (January|February|March|April|May|June|July|August|"
                  r"September|October|November|December) \d{4}$")


class Entry:
    def __init__(self, text: str):
        text = text.strip()
        self.from_testers = text.endswith(TESTER_MARK)
        if self.from_testers:
            text = text[: -len(TESTER_MARK)].rstrip()
        self.text = text


class Release:
    def __init__(self, version: str, when: str):
        self.version = version
        self.when = when  # a date like "22 December 2026", or "unreleased"
        self.entries: list[Entry] = []

    @property
    def unreleased(self) -> bool:
        return self.when == "unreleased"


def parse(text: str) -> list[Release]:
    releases: list[Release] = []
    in_comment = False
    for n, line in enumerate(text.splitlines(), 1):
        if "<!--" in line:
            in_comment = True
        if in_comment:
            if "-->" in line:
                in_comment = False
            continue
        m = HEADING.match(line)
        if m:
            releases.append(Release(m.group(1), m.group(2)))
        elif line.startswith("## "):
            raise ValueError(f"line {n}: a version heading must look like '## 1.2.3 (22 December 2026)': {line!r}")
        elif line.startswith("- ") and releases:
            releases[-1].entries.append(Entry(line[2:]))
        elif line.strip() and releases:
            raise ValueError(f"line {n}: inside a version, only '- ' lines are allowed: {line!r}")
    return releases


def load() -> list[Release]:
    return parse(CHANGELOG.read_text(encoding="utf-8"))


def find(releases: list[Release], version: str, *, shipping: bool) -> Release:
    version = version.removeprefix("v")
    version = re.split(r"[-+]", version)[0]
    for r in releases:
        if r.version == version:
            if shipping and r.unreleased:
                raise SystemExit(f"CHANGELOG.md: {version} is still '(unreleased)'. Give it its date "
                                 f"('## {version} (22 December 2026)') before tagging.")
            if not r.entries:
                raise SystemExit(f"CHANGELOG.md: {version} has no entries.")
            return r
    raise SystemExit(f"CHANGELOG.md has no section for {version}. Add '## {version} (<date>)' "
                     f"with its changes before tagging.")


# GitHub ---------------------------------------------------------------------

def notes(r: Release) -> str:
    lines = [f"- {e.text}" + (f" {TESTER_MARK}" if e.from_testers else "") for e in r.entries]
    lines += ["", f"Every version's changes: {CHANGES_URL}"]
    return "\n".join(lines) + "\n"


# Google Play ----------------------------------------------------------------

def _cut(text: str, limit: int) -> str:
    """text, at most limit characters, cut at a space (never mid-word)."""
    if len(text) <= limit:
        return text
    head = text[: limit - 1]
    if " " in head:
        head = head[: head.rindex(" ")]
    return head.rstrip(" ,.:;—-") + "…"


def whatsnew(r: Release, limit: int = PLAY_LIMIT) -> str:
    """Whole bullets while they fit; if some don't, a last line points to the page."""
    bullets = [_strip_markdown(f"• {e.text}") for e in r.entries]
    full = "\n".join(bullets)
    if len(full) <= limit:
        return full
    kept: list[str] = []
    for b in bullets:
        if len("\n".join(kept + [b, PLAY_MORE])) > limit:
            break
        kept.append(b)
    if not kept:  # one very long first line: cut it at a word
        return _cut(bullets[0], limit)
    return "\n".join(kept + [PLAY_MORE])


def _strip_markdown(text: str) -> str:
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    return text.replace("**", "").replace("`", "")


# Website --------------------------------------------------------------------

def _inline(text: str) -> str:
    out = html.escape(text, quote=False)
    out = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)",
                 lambda m: f'<a href="{m.group(2)}">{m.group(1)}</a>', out)
    out = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", out)
    return out


PAGE_HEAD = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>What's changed · money. · things in theory</title>
<meta name="description" content="Every version of money., newest first, and the changes that came from the people testing it.">
<link rel="canonical" href="https://thingsintheory.com/money/changes/">
<meta name="color-scheme" content="light dark">
<link rel="icon" href="/favicon.ico" sizes="48x48">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<script src="/theme.js"></script>
<link rel="stylesheet" href="/styles.css">
</head>
<body>
<!-- Made by scripts/changelog.py in the money repo from its CHANGELOG.md. Edit that, not this. -->
<main class="policy tester changes">
  <p class="policy-back"><a href="/">things in theory</a></p>
  <header class="tester-hero">
    <svg class="tester-m" viewBox="0 0 108 108" aria-hidden="true"><path d="M30.74,70.96 V48.35 C30.74,33.49 52.06,33.49 54,48.35 V70.96 M54,48.35 C55.94,33.49 77.26,33.49 77.26,48.35 V70.96"/></svg>
    <p class="tester-kicker">What's changed</p>
    <h1 class="tester-word">money.</h1>
    <p class="tester-thanks">Better because people tested it.</p>
    <p class="tester-sub">Every version, newest first.</p>
  </header>

  <p>Thank you to everyone testing money. This is how it gets better: you test it, you tell us what's wrong or missing, we fix it, and you get the update. Then round again.</p>
  <p class="policy-note">Changes marked <span class="changes-tag">From testers</span> came from your feedback. The same notes are on <a href="https://github.com/chakri68/money-app/releases">GitHub</a> and in Google Play's "What's new".</p>
"""

PAGE_FOOT = """
  <p class="tester-signoff">Keep it coming.<span>Chakradhar, things in theory</span></p>
</main>
</body>
</html>
"""


def page(releases: list[Release]) -> str:
    parts = [PAGE_HEAD]
    for r in releases:
        if not r.entries:
            continue
        label = ('<span class="changes-next">Coming next</span>' if r.unreleased else "")
        when = "Being built now" if r.unreleased else html.escape(r.when)
        parts.append(f'\n  <section class="changes-version" id="v{r.version}">\n'
                     f'    <h2>{r.version}{label}</h2>\n'
                     f'    <p class="policy-date">{when}</p>\n'
                     f'    <ul class="changes-list">\n')
        for e in r.entries:
            tag = ' <span class="changes-tag">From testers</span>' if e.from_testers else ""
            parts.append(f"      <li>{_inline(e.text)}{tag}</li>\n")
        parts.append("    </ul>\n  </section>\n")
    parts.append(PAGE_FOOT)
    return "".join(parts)


# Checks ---------------------------------------------------------------------

def self_test() -> None:
    sample = parse("# x\n\n<!--\n## not a heading\n-->\n\n## 2.0.0 (unreleased)\n\n"
                   f"- New thing. {TESTER_MARK}\n- Other **thing** [here](https://e.x/a?b=1&c=2).\n\n"
                   "## 1.9.0 (1 January 2027)\n\n- Old <thing>.\n")
    assert [r.version for r in sample] == ["2.0.0", "1.9.0"], "versions"
    assert sample[0].unreleased and not sample[1].unreleased, "unreleased"
    assert sample[0].entries[0].from_testers and sample[0].entries[0].text == "New thing.", "marker"
    assert not sample[0].entries[1].from_testers, "no marker"
    assert find(sample, "v1.9.0-rc1", shipping=True).version == "1.9.0", "tag with a suffix"
    for bad in ("2.0.0", "3.0.0"):
        try:
            find(sample, bad, shipping=True)
        except SystemExit:
            pass
        else:
            raise AssertionError(f"{bad} should be refused")
    assert notes(sample[0]).startswith(f"- New thing. {TESTER_MARK}\n- Other"), "notes"
    assert whatsnew(sample[0]) == "• New thing.\n• Other thing here.", "whatsnew"
    built = page(sample)
    assert "&lt;thing&gt;" in built and 'href="https://e.x/a?b=1&amp;c=2"' in built, "escaping"
    assert built.count("From testers</span></li>") == 1 and "Coming next" in built, "tags"
    many = Release("1.0.0", "1 January 2027")
    many.entries = [Entry(f"Change number {i} has quite a few words in it, to fill the space.") for i in range(20)]
    w = whatsnew(many)
    assert len(w) <= PLAY_LIMIT and w.endswith(PLAY_MORE) and "number 0 " in w, "trimmed to whole lines"
    one = Release("1.0.0", "1 January 2027")
    one.entries = [Entry("word " * 200)]
    w = whatsnew(one)
    assert len(w) <= PLAY_LIMIT and w.endswith("word…"), "cut at a word"


def check() -> None:
    self_test()
    releases = load()
    if not releases:
        raise SystemExit("CHANGELOG.md has no versions")
    seen = set()
    for i, r in enumerate(releases):
        if r.version in seen:
            raise SystemExit(f"CHANGELOG.md: {r.version} appears twice")
        seen.add(r.version)
        if r.unreleased and i != 0:
            raise SystemExit(f"CHANGELOG.md: only the newest version can be unreleased ({r.version})")
        if not r.unreleased and not DATE.match(r.when):
            raise SystemExit(f"CHANGELOG.md: {r.version}'s date must look like '22 December 2026', got {r.when!r}")
        if not r.entries:
            raise SystemExit(f"CHANGELOG.md: {r.version} has no entries")
        if len(whatsnew(r)) > PLAY_LIMIT:
            raise SystemExit(f"CHANGELOG.md: {r.version}'s Play text is too long")
    print(f"CHANGELOG.md: {len(releases)} versions, newest {releases[0].version} ({releases[0].when}). OK")


def main(argv: list[str]) -> None:
    usage = "usage: changelog.py notes VERSION | whatsnew VERSION | html OUT | check"
    if not argv:
        raise SystemExit(usage)
    cmd, args = argv[0], argv[1:]
    try:
        if cmd == "check" and not args:
            check()
        elif cmd == "notes" and len(args) == 1:
            sys.stdout.write(notes(find(load(), args[0], shipping=True)))
        elif cmd == "whatsnew" and len(args) == 1:
            sys.stdout.write(whatsnew(find(load(), args[0], shipping=True)))
        elif cmd == "html" and len(args) == 1:
            out = Path(args[0])
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_text(page(load()), encoding="utf-8")
            print(f"wrote {out}")
        else:
            raise SystemExit(usage)
    except ValueError as e:
        raise SystemExit(f"CHANGELOG.md: {e}")


if __name__ == "__main__":
    main(sys.argv[1:])
