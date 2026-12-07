"""An Ogg page whose stream version is not 0 must be refused.

Ogg's first page header byte after "OggS" is the stream structure version, and
the specification defines exactly one value: 0.  The reader checked the capture
pattern and then used everything behind it, so a file claiming version 1 was
parsed as if it were version 0.  Nothing in the wild does that, which is exactly
why the check is worth having: it is the difference between "this is Ogg" and
"this is an Ogg layout I understand".

Uses the page writer from ogg_split_comment.py, whose --selfcheck proves it
reproduces a real encoder's stream byte for byte.
"""
import argparse, pathlib, struct, sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from ogg_split_comment import write_page


def build(version):
    """One ident page for a Vorbis stream, with the given structure version."""
    ident = struct.pack('<B4sBBIIIIIB', 1, b'vorbis', 0, 2, 44100, 0, 128000, 0, 0, 1)
    packet = b'\x01vorbis' + ident
    body = packet
    page = write_page(0, 0, 0x1234, version, 0x02, body, True)
    return page


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('out')
    ap.add_argument('--version', type=int, default=0)
    a = ap.parse_args()
    data = build(a.version)
    pathlib.Path(a.out).write_bytes(data)
    print('wrote %s, %d bytes, version %d' % (a.out, len(data), data[4]))
