# M6 progress / resume checkpoint

### Ogg covers: what the size actually means (`244827f`)

`read_vorbis_tags()` set `albumart.size` to "everything from the picture to the
end of the comment", so it covered the tags that followed the picture. It is now
the picture's own length, quoted for the consumer.

Getting there took four rounds of review, each one catching a real mistake:

1. The first attempt refused covers larger than `id3->path`. Wrong: that buffer
   holds a prefix of the comment, not the picture, and `sloppy_art.c` reads the
   picture from the file by offset. A 48 KiB cover worked before and would have
   been lost. Reverted (`1ce776c`).
2. The size was then re-quoted in base64 letters while `stb_start()` reads
   *physical* bytes from `albumart.pos`, page headers included. Restored.
3. The length was measured against the comment *including* the 23-byte tag name,
   so a picture could be announced whose tail was not in the file.
4. The residue test varied the JPEG's end, not the picture's start: with an
   empty description every variant began at the same byte. Fixed with `--desc`.

The lie fixtures were also wrong for a while -- with ~800 letters of comment, a
block declaring 32 bytes more than it holds still fits, so those cases passed
by being rejected for some other reason. They now declare past the comment.

`run-ogg-picture-consumer-test.sh` is the test that would have caught 2 and 3 on
its own: it extracts the consumer's own `stb_ogg_picture()` and decodes the
bytes the tags point at, rather than re-deriving the arithmetic.

