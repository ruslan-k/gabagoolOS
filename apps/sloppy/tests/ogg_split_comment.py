#!/usr/bin/env python3
"""Make a valid Ogg Vorbis file whose comment packet spans several pages.

Why: a comment packet does not have to fit in one page. Rockbox's
ogg_file_read() continues into the next page by itself, but read_vorbis_tags()
also compared each comment length against the bytes left in the *current* page
(`len > file.packet_remaining`) and dropped the whole tag set — so an Ogg file
whose tags crossed a page boundary lost its tags, which is exactly what a large
METADATA_BLOCK_PICTURE does.

How: take a normal file, keep its identification header and audio packets, and
rewrite only the comment packet, splitting it across pages.

Correctness guard: `--selfcheck` rebuilds the input from its own pages and
requires a byte-for-byte match. It is run before every conversion, so a mistake
in the segment lacing or the CRC cannot produce a silently invalid fixture.
(A page can hold several packets, so the lacing is done over the whole page
body, not over one packet.)

    python3 ogg_split_comment.py IN.ogg --selfcheck
    python3 ogg_split_comment.py IN.ogg OUT.ogg --cut 3000
"""
import struct
import sys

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


def main():
    args = sys.argv[1:]
    src = args[0]
    data = open(src, 'rb').read()
    pages = read_pages(data)

    if selfcheck(pages) != data:
        print('%s: the page writer does not reproduce this file — refusing' % src)
        return 1

    if '--selfcheck' in args:
        print('selfcheck %s: identical (%d pages, %d bytes)' % (src, len(pages), len(data)))
        return 0

    out_path = args[1]
    cut = int(args[args.index('--cut') + 1]) if '--cut' in args else 3000

    # The three header packets are: identification on page 0, comment and setup
    # on page 1 (ffmpeg's layout; verified above by --selfcheck).
    page1 = pages[1]
    body = page1[6]
    ends, acc = [], 0
    for s in page1[5]:
        acc += s
        if s < 255:
            ends.append(acc)
    comment_pkt, setup_pkt = body[:ends[0]], body[ends[0]:ends[1]]

    # Rebuild the comment packet from the parsed fields (not by copying raw
    # bytes): vendor, then encoder/title/artist. ffprobe must still show the
    # artist afterwards, which is the test's own oracle for a valid fixture.
    off = 11 + struct.unpack('<I', comment_pkt[7:11])[0]
    count = struct.unpack('<I', comment_pkt[off:off + 4])[0]
    off += 4
    fields = []
    for _ in range(count):
        flen = struct.unpack('<I', comment_pkt[off:off + 4])[0]
        fields.append(comment_pkt[off + 4:off + 4 + flen])
        off += 4 + flen
    vendor = comment_pkt[11:11 + struct.unpack('<I', comment_pkt[7:11])[0]]
    assert count == 3, 'fixture source layout changed: %d comments' % count
    artist = b'ARTIST=After the page'

    split_at = 255 * (cut // 255)
    prefix_len = 7 + 4 + len(vendor) + 4 + 4 + len(fields[0])
    if '--cross' in args:
        # --cross: the TITLE value itself straddles the page boundary, which is
        # the layout that made the old `len > packet_remaining` guard drop every
        # tag. The ARTIST length stays on the boundary for the loop-exit case.
        title = b'TITLE=' + b'T' * (split_at - prefix_len)      # ends ~4 bytes later
    else:
        # TITLE ends exactly on the boundary: the ARTIST length field starts
        # the next page, which is the layout the old loop exit gave up on.
        title = b'TITLE=' + b'T' * (split_at - prefix_len - 4 - len('TITLE='))
    packet = (b'\x03vorbis' + struct.pack('<I', len(vendor)) + vendor
              + struct.pack('<I', 3)
              + struct.pack('<I', len(fields[0])) + fields[0]
              + struct.pack('<I', len(title)) + title
              + struct.pack('<I', len(artist)) + artist
              + b'\x01')

    serial, ver = page1[2], page1[3]
    head = pages[0]
    out = bytearray(write_page(0, head[1], head[2], head[3], head[4], head[6], True))

    packet_pages = 1 + max(0, -(-len(packet) // (255 * 255)))
    seq = 1
    split = split_at
    rest = packet[split:]
    out += write_page(seq, 0, serial, ver, page1[4], packet[:split], False)
    seq += 1
    # every page after a page that ended on a 255 segment continues the packet
    while len(rest) > 255 * 255:
        out += write_page(seq, 0, serial, ver, 0x00, rest[:255 * 255], False,
                          continued=True)
        rest = rest[255 * 255:]
        seq += 1
    # the last comment page also carries the setup packet
    out += write_page(seq, page1[1], serial, ver, 0x00, rest + setup_pkt, True,
                      split_at=[len(rest), len(rest) + len(setup_pkt)],
                      continued=True)
    seq += 1

    for seq_, gran, ser, v, flags, segs, body, terminated in pages[2:]:
        out += write_page(seq, gran, ser, v, flags, body, terminated)
        seq += 1

    open(out_path, 'wb').write(out)
    print('%s: title %d bytes, comment packet %d bytes (first fragment %d, '
          'so the packet spans more than one page)'
          % (out_path, len(title), len(packet), 255 * (cut // 255)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
