/***************************************************************************
 * PCM output for the FiiO M6 straight into the ALSA character device.
 *
 * The M6 image has no usable dynamic ALSA binding: linking pcm-alsa.c pulls
 * libasound.so.2 and the musl loader then dies (SIGSEGV, SEGV_ACCERR) before
 * main() ever runs. The kernel side works fine through the raw ALSA ABI on
 * /dev/snd/pcmC0D0p, so talk to that and keep the player free of sound libs.
 *
 * The kernel packs snd_pcm_hw_params differently from the vanilla 3.18 uapi:
 * it accepts exactly 604 bytes (INFO takes 288). Hand-built constraint sets are
 * rejected with EINVAL, so the setup comes from SNDRV_PCM_IOCTL_HW_REFINE and
 * only the format and access masks are narrowed before HW_PARAMS. Without
 * SW_PARAMS the stream never auto-starts and every write fails with EBADFD.
 ****************************************************************************/
#include "autoconf.h"

#include <fcntl.h>
#include <unistd.h>
#include <string.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <pthread.h>
#include <time.h>
#include <sys/ioctl.h>

#include "system.h"
#include "debug.h"
#include "kernel.h"
#include "panic.h"

#include "pcm.h"
#include "pcm-internal.h"
#include "pcm_mixer.h"
#include "pcm_sampr.h"
#include "audiohw.h"
#include "pcm-alsa.h"
#include "logf.h"

#ifndef M6_PCM_DEVICE
#define M6_PCM_DEVICE "/dev/snd/pcmC0D0p"
#endif

#define M6_CHANNELS 2
#define M6_OUT_RATE 48000

/* Subset of the Linux 3.18 sound/asound.h ABI. The kernel encodes this
 * structure's size into the ioctl request, so every field must match exactly:
 * 800 bytes, not the 228 that a hand-written layout produced (that gave ENOTTY). */
#define M6_MASK_BITS 256
#define M6_MASK_WORDS (M6_MASK_BITS / 32)

struct m6_mask {
    unsigned int bits[M6_MASK_WORDS];
};

struct m6_interval {
    unsigned int min, max;
    unsigned int openmin:1, openmax:1, integer:1, empty:1;
};

struct m6_hw_params {
    unsigned int flags;
    struct m6_mask masks[3];        /* ACCESS..SUBFORMAT */
    struct m6_mask mres[5];
    struct m6_interval intervals[12]; /* SAMPLE_BITS(8)..TICK_TIME(19) */
    struct m6_interval ires[9];
    unsigned int rmask, cmask, info, msbits, rate_num, rate_den;
    unsigned long fifo_size;
    unsigned char reserved[64];
};

struct m6_sw_params {
    int tstamp_mode;
    unsigned int period_step, sleep_min;
    unsigned long avail_min, xfer_align, start_threshold, stop_threshold,
                  silence_threshold, silence_size, boundary;
    unsigned char reserved[64];
};

struct m6_xferi {
    long result;
    const void *buf;
    unsigned long frames;
};

#define M6_IOCTL_HW_REFINE     _IOWR('A', 0x10, struct m6_hw_params)
#define M6_IOCTL_HW_PARAMS     _IOWR('A', 0x11, struct m6_hw_params)
#define M6_IOCTL_SW_PARAMS     _IOWR('A', 0x13, struct m6_sw_params)
#define M6_IOCTL_PREPARE       _IO('A', 0x40)
#define M6_IOCTL_START         _IO('A', 0x42)
#define M6_IOCTL_DRAIN         _IO('A', 0x44)
#define M6_IOCTL_WRITEI_FRAMES _IOW('A', 0x50, struct m6_xferi)

#define M6_MASK_ACCESS      0   /* verified against the kernel: word 1 of the reply */
#define M6_MASK_FORMAT      1   /* word 9 of the reply */
#define M6_MASK_CHANNELS    2   /* param 10 - SAMPLE_BITS 8 */
#define M6_MASK_RATE        3   /* param 11 - SAMPLE_BITS 8 */
#define M6_MASK_PERIOD_SIZE 5   /* param 13 - SAMPLE_BITS 8 */
#define M6_MASK_PERIODS     7   /* param 15 - SAMPLE_BITS 8 */
#define M6_MASK_BUFFER_SIZE 10  /* param 18 - SAMPLE_BITS 8 */
#define M6_FIRST_INTERVAL   0   /* the two constants above are already array indices */
#define M6_FMT_S16_LE       2
#define M6_ACCESS_RW_INTERLEAVED 3

static void m6_mask_set(struct m6_mask *m, unsigned int bit)
{
    m->bits[bit / 32] |= 1u << (bit % 32);
}

static int dsp_fd = -1;
static unsigned int stream_rate = M6_OUT_RATE;  /* what the device actually runs at */
static unsigned int period_frames;
static unsigned long frames_since_start;
static pthread_mutex_t pcm_mtx;
static unsigned int xruns;
static unsigned long frames_written;
static const char *playback_dev = M6_PCM_DEVICE;

static void sleep_ms(long ms)
{
    struct timespec ts = { ms / 1000, (ms % 1000) * 1000000L };
    nanosleep(&ts, NULL);
}

static int m6_open(const char *path)
{
    int fd = open(path, O_WRONLY | O_CLOEXEC);
    fprintf(stderr, "M6 pcm: open %s fd=%d errno=%d\n", path, fd, errno);
    if (fd < 0)
        return -1;


    struct m6_hw_params p;
    /* Ask for the whole closed range so the kernel fills in what it can do;
     * a zeroed struct is an empty range and comes back EINVAL. */
    memset(&p, 0xff, sizeof p);
    for (int i = 0; i < 12; i++)
    {
        p.intervals[i].min = 0;
        p.intervals[i].max = 0xffffffffu;
        p.intervals[i].openmin = p.intervals[i].openmax = 0;
        p.intervals[i].integer = p.intervals[i].empty = 0;
    }

    if (ioctl(fd, M6_IOCTL_HW_REFINE, &p) < 0)
    {
        fprintf(stderr, "M6 pcm: HW_REFINE failed: %d\n", errno);
        close(fd);
        return -1;
    }
    fprintf(stderr, "M6 pcm: refine fmt=%08x acc=%08x ch=%u-%u rate=%u-%u psize=%u-%u\n",
            p.masks[M6_MASK_FORMAT].bits[0], p.masks[M6_MASK_ACCESS].bits[0],
            p.intervals[M6_MASK_CHANNELS - M6_FIRST_INTERVAL].min,
            p.intervals[M6_MASK_CHANNELS - M6_FIRST_INTERVAL].max,
            p.intervals[M6_MASK_RATE - M6_FIRST_INTERVAL].min,
            p.intervals[M6_MASK_RATE - M6_FIRST_INTERVAL].max,
            p.intervals[M6_MASK_PERIOD_SIZE - M6_FIRST_INTERVAL].min,
            p.intervals[M6_MASK_PERIOD_SIZE - M6_FIRST_INTERVAL].max);

    /* Keep only what the writer thread emits; everything else stays open. */
    memset(p.masks[M6_MASK_FORMAT].bits, 0, sizeof p.masks[M6_MASK_FORMAT].bits);
    memset(p.masks[M6_MASK_ACCESS].bits, 0, sizeof p.masks[M6_MASK_ACCESS].bits);
    m6_mask_set(&p.masks[M6_MASK_FORMAT], M6_FMT_S16_LE);
    m6_mask_set(&p.masks[M6_MASK_ACCESS], M6_ACCESS_RW_INTERLEAVED);

    if (ioctl(fd, M6_IOCTL_HW_PARAMS, &p) < 0)
    {
        fprintf(stderr, "M6 pcm: HW_PARAMS failed: %d\n", errno);
        close(fd);
        return -1;
    }

    stream_rate = p.intervals[M6_MASK_RATE - M6_FIRST_INTERVAL].min;
    period_frames = p.intervals[M6_MASK_PERIOD_SIZE - M6_FIRST_INTERVAL].min;
    unsigned long buffer_frames = p.intervals[M6_MASK_BUFFER_SIZE - M6_FIRST_INTERVAL].min;
    if (!stream_rate || !period_frames || !buffer_frames)
    {
        fprintf(stderr, "M6 pcm: unusable setup rate=%u period=%u buffer=%lu\n",
                stream_rate, period_frames, buffer_frames);
        close(fd);
        return -1;
    }

    /* Without these the kernel never starts the stream on its own. */
    struct m6_sw_params sw;
    memset(&sw, 0, sizeof sw);
    sw.start_threshold = buffer_frames / 2;
    sw.stop_threshold = buffer_frames;
    sw.avail_min = period_frames;
    sw.xfer_align = period_frames;
    sw.boundary = buffer_frames * 4;
    if (ioctl(fd, M6_IOCTL_SW_PARAMS, &sw) < 0)
        fprintf(stderr, "M6 pcm: SW_PARAMS failed: %d\n", errno);

    if (ioctl(fd, M6_IOCTL_PREPARE, 0) < 0)
        logf("M6 pcm: PREPARE failed: %s", strerror(errno));

    fprintf(stderr, "M6 pcm: ready rate=%u period=%u buffer=%lu\n",
            stream_rate, period_frames, buffer_frames);

    return fd;
}

static double now_secs(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

static void *writer_thread(void *arg)
{
    const void *addr;
    size_t size;
    bool pacing = false;      /* false = next write restarts the clock */
    double wall_start = 0;
    (void)arg;

    while (pcm_playing)
    {
        pcm_play_lock();
        bool more = pcm_play_dma_complete_callback(PCM_DMAST_OK, &addr, &size);
        pcm_play_unlock();

        if (!more || size == 0)
        {
            sleep_ms(1);
            pacing = false;
            continue;
        }

        struct m6_xferi x;
        x.buf = addr;
        x.frames = size / (M6_CHANNELS * 2);

        if (ioctl(dsp_fd, M6_IOCTL_WRITEI_FRAMES, &x) < 0)
        {
            xruns++;
            /* an underrun leaves the stream suspended; restart it */
            ioctl(dsp_fd, M6_IOCTL_PREPARE, 0);
            sleep_ms(5);
            pacing = false;
            continue;
        }
        frames_written += x.result;

        /* The device runs its own clock; feed it at playback pace so the
         * 32-frame hardware period does not overflow into an underrun. */
        if (!pacing)
        {
            wall_start = now_secs();
            frames_since_start = 0;
            pacing = true;
        }
        frames_since_start += x.result;
        double ahead = frames_since_start / (double)stream_rate - (now_secs() - wall_start);
        if (ahead > 0.004)
            sleep_ms((long)(ahead * 1000));
    }
    return NULL;
}

void pcm_alsa_set_playback_device(const char *device)
{
    playback_dev = device;
}

void pcm_play_dma_init(void)
{
    logf("PCM DMA Init");

    audiohw_preinit();

    pthread_mutexattr_t attr;
    pthread_mutexattr_init(&attr);
    pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&pcm_mtx, &attr);

    /* pcm-alsa used to take ALSA names here ("hw:0,0"); this path speaks to
     * a device node only, so anything else falls back to the default. */
    const char *dev = playback_dev;
    if (!dev || dev[0] != '/')
        dev = M6_PCM_DEVICE;

    dsp_fd = m6_open(dev);
    if (dsp_fd < 0)
    {
        logf("M6 pcm: cannot open %s: %s", dev, strerror(errno));
        return; /* the player runs, just silent */
    }

    pthread_t th;
    if (pthread_create(&th, NULL, writer_thread, NULL) == 0)
        pthread_detach(th);
    else
    {
        logf("M6 pcm: writer thread failed");
        close(dsp_fd);
        dsp_fd = -1;
    }
}

void pcm_play_lock(void) { pthread_mutex_lock(&pcm_mtx); }
void pcm_play_unlock(void) { pthread_mutex_unlock(&pcm_mtx); }

void pcm_dma_apply_settings(void) { }

void pcm_play_dma_start(const void *addr, size_t size)
{
    /* The software-volume path already moved this into its double buffer. */
    (void)addr;
    (void)size;
}

void pcm_play_dma_stop(void) { }

void pcm_play_dma_postinit(void)
{
    audiohw_postinit();

#ifdef AUDIOHW_NEEDS_INITIAL_UNMUTE
    audiohw_mute(false);
#endif
}

unsigned int pcm_alsa_get_rate(void) { return frames_written ? M6_OUT_RATE : 0; }
unsigned int pcm_alsa_get_xruns(void) { return xruns; }
