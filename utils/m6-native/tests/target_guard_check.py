#!/usr/bin/env python3
"""Fail when a target's header exists only under a machine guard it does not get.

M6 run: sloppy_art.c implemented its no-op handler and set the card root only
for HIBY_R1, so the M6 build compiled a version whose lookups reported I/O
errors that never happened.  A compile cannot show that; this can.
Selftest: a fixture header under a guard, checked with and without the define.
"""
import sys
from pathlib import Path

CARD_ROOT_GUARD = '#if defined(HIBY_R1) && !defined(SIMULATOR)'


def guarded_uses(text):
    """(line number, line) for every line under the old HIBY_R1-only guard."""
    out, inside = [], False
    for n, line in enumerate(text.splitlines(), 1):
        if line.strip() == CARD_ROOT_GUARD:
            inside = True
        elif inside and line.startswith('#if'):
            break                       # nested: the block below is conditional anyway
        elif inside and line.strip() == '#endif':
            inside = False
        elif inside and line.strip() and not line.strip().startswith('/*'):
            out.append((n, line.strip()))
    return out


def selftest():
    fixture = '''int a;
#if defined(HIBY_R1) && !defined(SIMULATOR)
static bool find_exists(const char *p) { return true; }
#endif
int b;
'''
    assert [n for n, _ in guarded_uses(fixture)] == [3], guarded_uses(fixture)
    assert guarded_uses('int a;\n') == []
    print('selftest ok')


def main(repo):
    src = repo / 'apps/sloppy/sloppy_art.c'
    uses = guarded_uses(src.read_text())
    for n, line in uses:
        print(f'{src}:{n}: {line}')
    return 1 if uses else 0


if __name__ == '__main__':
    if sys.argv[1:] == ['--selftest']:
        selftest()
        sys.exit(0)
    sys.exit(main(Path(sys.argv[1] if len(sys.argv) > 1 else '.')))
