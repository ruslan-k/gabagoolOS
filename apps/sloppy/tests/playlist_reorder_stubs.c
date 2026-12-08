/* What apps/playlist.c links to but playlist_reorder_test.c never reaches:
 * each stops the test if it is called. No headers, so no prototypes to
 * match: the linker only needs the names. */
#include <stdio.h>
#include <stdlib.h>
#define STUB(f) void f(void); void f(void) { fprintf(stderr, "playlist_reorder_test: %s called\n", #f); abort(); }
STUB(action_userabort) STUB(audio_pending_track_skip_is_manual) STUB(audio_play) STUB(audio_resume) STUB(audio_stop)
STUB(check_rockboxdir) STUB(chunk_alloc) STUB(chunk_alloc_free) STUB(chunk_alloc_init) STUB(chunk_get_data)
STUB(chunk_put_data) STUB(core_alloc_ex) STUB(core_alloc_maximum) STUB(core_allocatable) STUB(core_free)
STUB(ft_build_playlist) STUB(ft_load) STUB(iso_decode_ex) STUB(open_utf8) STUB(panicf) STUB(read_line)
STUB(reload_directory) STUB(resume_directory) STUB(show_search_progress) STUB(splash_progress)
STUB(splash_progress_set_delay) STUB(splashf) STUB(status_save) STUB(talk_buffer_set_policy)
STUB(talk_force_enqueue_next) STUB(talk_id) STUB(talk_idarray) STUB(talk_number) STUB(tree_get_context)
STUB(tree_get_entries) STUB(tree_lock_cache) STUB(tree_unlock_cache) STUB(wps_playlist_percent_prepare)
STUB(yesno_pop) STUB(hostfs_driver_type) STUB(volume_drive)
char core_ctx[512], buflib_ops_locked[64];
