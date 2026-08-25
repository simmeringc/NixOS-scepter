"""Read config.kdl the way the keybind cheatsheet reads it, and fail on what it hides.

THE CHEATSHEET FAILS SILENTLY AND SUBTRACTIVELY. It never errors and never renders an
empty panel: it renders your binds, correctly, under a heading you did not write. The one
symptom is a section looking shorter than you remember, in a panel nobody audits, and the
cache that would let you check it after the fact is memory-only. So the failure survives
until someone goes looking for a key that is sitting one heading away.

It has now happened twice. A sentence quoting a CLI message invented a section called
`Function not found.`; a wrapped comment in the Brave migration invented one called `__`
and filed seven binds under it (Open Fastmail, Open Charts, App Launcher, both clipboard
walks, clipboard history, the eyedropper). Both were written by people who had read the
warning at the top of `binds{}` and did not think it applied to them, which is the useful
thing to know about this class of bug: the rule is remembered, the wrap is not foreseen.

WHAT THIS IS. The plugin's niri branch is about sixty lines of JS in its `Main.qml` --
a category regex, a bind regex, and a brace counter. That is small enough to reimplement
exactly, so this reimplements it. The regexes below are COPIED from the plugin, not
written to match it; a divergence here is a bug here, and the fix is to re-copy them.

THE RULE IT ENFORCES needs no list of section names and so can never go stale: a real
section header carries a HASH (`// #"Windows"`), and every phantom this repo has produced
came from a comment whose quote had no hash in front of it. So a quote-first comment
WITHOUT a hash is the error, whatever it says. Binds landing before any header at all are
the second error, because they render ungrouped.

WHERE IT DOES NOT REACH. `~/.config/niri/config.kdl` is an out-of-store symlink to the
working tree, so a live edit takes effect in niri with no rebuild -- and therefore with no
build-time check either. That is why this ships as a CLI as well as a build step: after
editing binds, run it against the live file before `plugin:keybind-cheatsheet refresh`.
"""

import argparse
import json
import re
import sys

# Copied verbatim from the plugin's Main.qml. Do not "improve" these: their job is to be
# wrong in exactly the ways the plugin is wrong, so this predicts the panel rather than
# describing an ideal parser.
CATEGORY_RE = re.compile(r'//\s*#?"([^"]+)"')
BIND_RE = re.compile(r'^"?([A-Za-z0-9_+]+)"?\s*((?:[a-z\-]+=(?:"[^"]*"|[1-9][0-9]*|true|false)\s*)*)\{(.*)$')
# Ours, not the plugin's: the hash is what separates a header from an accident.
DECLARED_RE = re.compile(r'//\s*#"')
TITLE_RE = re.compile(r'hotkey-overlay-title="([^"]*)"')


def parse(text):
    """(sections, binds, problems) exactly as the panel would group them."""
    sections, binds, problems = [], [], []
    in_binds, depth, category = False, 0, ""

    for number, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        if line.startswith("/-"):  # KDL block comment, skipped by the plugin too
            continue

        if not in_binds:
            # Any block whose trimmed line starts with "binds" and opens a brace. niri
            # 26.04's `recent-windows` node carries a second one, and the plugin reads it
            # by accident of this test, so this reads it too.
            if line.startswith("binds") and "{" in line:
                in_binds, depth = True, 1
            continue

        if line.startswith("//"):
            match = CATEGORY_RE.search(line)
            if match:
                category = match.group(1)
                declared = bool(DECLARED_RE.search(line))
                sections.append({"name": category, "line": number, "declared": declared})
                if not declared:
                    problems.append({
                        "kind": "phantom-section",
                        "line": number,
                        "name": category,
                        "text": line,
                    })
            continue

        if not line:
            continue

        match = BIND_RE.match(line)
        if match:
            title = TITLE_RE.search(match.group(2))
            binds.append({
                "line": number,
                "key": match.group(1),
                "title": title.group(1) if title else "",
                "section": category,
            })
            if category == "":
                problems.append({
                    "kind": "ungrouped-bind",
                    "line": number,
                    "name": match.group(1),
                    "text": line,
                })
        else:
            depth += line.count("{") - line.count("}")
            if depth <= 0:
                in_binds = False

    return sections, binds, problems


def report(sections, binds, problems, path):
    counts = {}
    for bind in binds:
        counts[bind["section"]] = counts.get(bind["section"], 0) + 1

    out = ["cheatsheet sections parsed from %s" % path, ""]
    # Deduped by name because the PANEL merges by name: one header can be declared in two
    # blocks (Focus & Move is, in `binds{}` and in the nested `recent-windows` one) and
    # renders as a single section. Listing it twice would read as a duplication bug.
    seen = []
    for section in sections:
        if section["declared"] and section["name"] not in seen:
            seen.append(section["name"])
    for name in seen:
        out.append("  %3d  %s" % (counts.get(name, 0), name))
    out.append("")
    out.append("  %d binds in %d sections" % (len(binds), len(seen)))

    if problems:
        out.append("")
        out.append("PROBLEMS")
        for problem in problems:
            if problem["kind"] == "phantom-section":
                swallowed = [b for b in binds if b["section"] == problem["name"]]
                out.append("  line %d: a comment with no hash before its quote becomes the section"
                           " %r," % (problem["line"], problem["name"]))
                out.append("           taking the %d bind(s) after it out of the section they belong to."
                           % len(swallowed))
                for bind in swallowed:
                    out.append("             %-26s %s" % (bind["key"], bind["title"]))
                out.append("           %s" % problem["text"])
                out.append("           Fix: backticks, or move the quote off the front of the line.")
            else:
                out.append("  line %d: %s renders ungrouped -- no section header above it."
                           % (problem["line"], problem["name"]))
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("config", help="a niri config.kdl")
    ap.add_argument("--json", action="store_true", help="machine-readable output")
    args = ap.parse_args()

    try:
        with open(args.config, encoding="utf-8") as handle:
            text = handle.read()
    except OSError as exc:
        print("cannot read %s: %s" % (args.config, exc), file=sys.stderr)
        return 2

    sections, binds, problems = parse(text)

    if not binds:
        # No binds at all means the file is not what we think it is, or the block test
        # stopped matching. Silence here would read as "all clear", which is the exact
        # failure this script exists to stop.
        print("no binds parsed from %s -- the parser or the config has changed shape"
              % args.config, file=sys.stderr)
        return 2

    if args.json:
        json.dump({"sections": sections, "binds": binds, "problems": problems},
                  sys.stdout, indent=2)
        print()
    else:
        print(report(sections, binds, problems, args.config))

    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
