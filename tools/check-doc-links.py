#!/usr/bin/env python3
"""Fail if a relative link in the M6 documentation points at nothing.

Only local targets are checked; http(s) links are left to the network, and
anchors are ignored because GitHub resolves them at render time.
"""
import os
import re
import sys

LINK = re.compile(r"\[[^\]]*\]\(([^)\s]+)\)")
ROOTS = ["README.md", "CHANGELOG.md", "NOTICE.md", "docs/m6"]


def markdown_files():
    for root in ROOTS:
        if os.path.isfile(root):
            yield root
        else:
            for dirpath, _, names in os.walk(root):
                for name in names:
                    if name.endswith(".md"):
                        yield os.path.join(dirpath, name)


def main():
    broken = []
    for path in markdown_files():
        text = open(path, encoding="utf-8").read()
        for match in LINK.finditer(text):
            target = match.group(1)
            if "://" in target or target.startswith("mailto:") or target.startswith("#"):
                continue
            local = target.split("#")[0]
            if not local:
                continue
            resolved = os.path.normpath(os.path.join(os.path.dirname(path), local))
            if not os.path.exists(resolved):
                broken.append((path, target))
    for path, target in broken:
        print(f"{path}: {target}", file=sys.stderr)
    print(f"doc links: {len(broken)} broken")
    return 1 if broken else 0


if __name__ == "__main__":
    sys.exit(main())
