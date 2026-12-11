/* A miss is cached only when the album really has no cover to show: a decode
 * that failed for a reason the next try could outlive (no memory, no thread,
 * an unreadable source, thumbnails that would not write) is not cached, or
 * the album would keep its blank cover until its files changed. */
static bool art_retry_wanted(bool out_of_memory, bool not_an_image,
                             bool read_failed, bool write_failed)
{
    return out_of_memory || not_an_image || read_failed || write_failed;
}
