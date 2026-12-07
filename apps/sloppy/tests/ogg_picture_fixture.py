"""An Ogg file carrying a METADATA_BLOCK_PICTURE comment, from a real one.

Why: a large embedded cover does not fit in one Ogg page, so the tag reader
walks page headers in the middle of the comment.  This builds two files out of
a real encoder's stream: one whose picture block declares its real length, and
one that declares 32 bytes more than it carries (a truncated file).  The second
must not be announced as a cover.

The page writer is ogg_split_comment.py's, whose --selfcheck proves it
reproduces the input byte for byte.  Nothing here decodes audio; the tag
reader is the subject.
"""
import argparse, base64, struct, pathlib

POLY = 0x04C11DB7


def crc(buf):
    c = 0
    for b in buf:
        c ^= b << 24
        for _ in range(8):
            c = ((c << 1) ^ POLY) & 0xFFFFFFFF if c & 0x80000000 else (c << 1) & 0xFFFFFFFF
    return c


def read_pages(data):
    """[(seq, granule, serial, version, flags, segs, body, terminated)]"""
    at, out = 0, []
    while at + 27 <= len(data) and data[at:at + 4] == b'OggS':
        magic, ver, flags, gran, serial, seq, _crc, nseg = struct.unpack('<4sBBqIIIB', data[at:at + 27])
        segs = data[at + 27:at + 27 + nseg]
        body = data[at + 27 + nseg:at + 27 + nseg + sum(segs)]
        out.append((seq, gran, serial, ver, flags, segs, body, bool(segs) and segs[-1] < 255))
        at += 27 + nseg + sum(segs)
    return out


def lace(packet_lens, ends_on_page):
    """Segment table for a page body made of whole packets.

    A page holds one or more packets; each packet's own last segment is its
    remainder (<255), which is what terminates it. `ends_on_page[i]` says the
    page also ends that packet (no continuation into the next page).
    """
    segs = bytearray()
    for size, ends in zip(packet_lens, ends_on_page):
        left = size
        while left > 255:
            segs.append(255)
            left -= 255
        if left == 255:
            segs.append(255)      # exact multiple: 255 then 0 terminates it
            if ends:
                segs.append(0)
        elif ends:
            segs.append(left)
        else:
            # packet continues past this page: every byte is a full segment
            if left:
                raise ValueError('cannot continue a packet with %d spare bytes' % left)
    if len(segs) > 255:
        raise ValueError('more than 255 segments')
    return bytes(segs)


def page_flags(flags, continued):
    """Bit 0 says THIS page starts a packet that began on the previous page.

    It is set when the page's first segment continues a packet, i.e. when the
    previous page ended on a 255 segment — not because this page ends on one.
    """
    return (flags | 0x01) if continued else (flags & ~0x01)


def write_page(seq, gran, serial, ver, flags, payload, ends_packet, split_at=None,
               continued=False):
    """One page. `split_at` names the byte offsets where each packet ends
    inside `payload`; by default the last packet runs to the end.

    A page whose last segment is 255 does not finish its packet, so it must
    carry the continuation flag 0x01 — that is what the spec requires and what
    a fixture has to prove.
    """
    if split_at is None:
        split_at = [len(payload)]
    lens, starts = [], 0
    for end in split_at:
        lens.append(end - starts)
        starts = end
    # a single 'ends on this page' decision: the page ends the last packet
    ends = [True] * (len(lens) - 1) + [ends_packet]
    segs = lace(lens, ends)
    flags = page_flags(flags, continued)
    hdr = struct.pack('<4sBBqIIIB', b'OggS', ver, flags, gran, serial, seq, 0, len(segs))
    page = bytearray(hdr + segs + payload)
    page[22:26] = struct.pack('<I', crc(page))
    return bytes(page)


def selfcheck(pages):
    """Rebuild every page from its own fields; the input must come back."""
    out = bytearray()
    for seq, gran, serial, ver, flags, segs, body, terminated in pages:
        # packet boundaries inside the body, from the source's own table
        ends, acc = [], 0
        for s in segs:
            acc += s
            if s < 255:
                ends.append(acc)
        out += write_page(seq, gran, serial, ver, flags, body, terminated,
                          split_at=ends, continued=bool(flags & 0x01))
    return bytes(out)



def picture_block(jpeg, lie):
    """A FLAC PICTURE block: every field big-endian, the JPEG last.

    Layout: type, MIME length + MIME, description length + text, width,
    height, depth, colours, then the picture's own length and the bytes.
    The first three of those sixteen are zero, so a fixture that got the
    byte order wrong still looked shaped -- the declared length is the first
    field that would give it away.
    """
    mime = b"image/jpeg"
    desc = b""
    declared = len(jpeg) + lie
    return b"".join((
        struct.pack(">I", 3),               # front cover
        struct.pack(">I", len(mime)), mime,
        struct.pack(">I", len(desc)), desc,
        struct.pack(">I", 160),             # width
        struct.pack(">I", 120),             # height
        struct.pack(">I", 24),              # colour depth
        struct.pack(">I", 0),               # indexed colours
        struct.pack(">I", declared), jpeg,
    ))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src"); ap.add_argument("dst")
    ap.add_argument("--jpeg", required=True)
    ap.add_argument("--max-jpeg", type=int, default=680,
                    help="cap the JPEG so the command fits id3->path (1024 on the M6)")
    ap.add_argument("--lie", type=int, default=0)
    ap.add_argument("--pages", type=int, default=4)
    a = ap.parse_args()

    # The identification and comment packets are re-written, not copied, so
    # the page writer does not reproduce the input byte for byte; only its
    # own lacing and CRC are used.  --selfcheck on a plain file proves those.
    data = pathlib.Path(a.src).read_bytes()
    pages = read_pages(data)

    seq0, gran, serial, ver, flags, segs, body, term = pages[0]
    ends, acc = [], 0
    for s in segs:
        acc += s
        if s < 255:
            ends.append(acc)
    ident = body

    jpeg = pathlib.Path(a.jpeg).read_bytes()
    # METADATA_BLOCK_PICTURE= plus the base64 of the block must fit the
    # reader's command buffer, or the picture is cut and never announced
    if len(jpeg) > a.max_jpeg:
        raise SystemExit("%s: picture is %d bytes, over --max-jpeg %d; the "
                         "reader would cut it" % (a.jpeg, len(jpeg), a.max_jpeg))
    pic = picture_block(jpeg, a.lie)
    vendor = b"test"
    comments = [b"TITLE=" + b"T" * 40,
                b"METADATA_BLOCK_PICTURE=" + base64.b64encode(pic)]
    pkt = b"\x03vorbis" + struct.pack("<I", len(vendor)) + vendor
    pkt += struct.pack("<I", len(comments))
    for c in comments:
        pkt += struct.pack("<I", len(c)) + c
    pkt += b"\x01"                      # the packet's end bit

    out = [write_page(seq0, gran, serial, ver, flags, ident, True, split_at=ends)]
    # a page that continues a packet must be a whole number of 255-byte
    # segments; the last page carries the remainder and the end bit
    per = ((len(pkt) + a.pages * 255 - 1) // (a.pages * 255)) * 255
    a.pages = -(-len(pkt) // per)
    for i in range(a.pages):
        chunk = pkt[i * per:(i + 1) * per]
        last = i == a.pages - 1
        out.append(write_page(1 + i, 0, serial, ver, 0, chunk, last, continued=i > 0))
    pathlib.Path(a.dst).write_bytes(b"".join(out))
    print("%s: picture %d bytes, declared %d, %d packet bytes over %d pages"
          % (a.dst, len(jpeg), len(jpeg) + a.lie, len(pkt), a.pages))


main()
