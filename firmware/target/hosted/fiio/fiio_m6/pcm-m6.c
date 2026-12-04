/***************************************************************************
 * PCM output for the FiiO M6 straight into the ALSA character device.
 *
 * The M6 image has no usable dynamic ALSA binding: linking pcm-alsa.c pulls
 * libasound.so.2 and the musl loader then dies (SIGSEGV, SEGV_ACCERR) before
 * main() ever runs. The kernel side works fine through the raw ALSA ABI on
 * /dev/snd/pcmC0D0p, so talk to that and keep the player free of sound libs.
 *
 * Mirrors pcm-alsa.c: a writer thread pulls scaled frames from the
 * software-volume path and hands them to the device.
 ****************************************************************************/
#include "autoconf.h"

#include <fcntl.h>
#include <unistd.h>
#include <string.h>
#include <errno.h>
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

/* subset of sound/asound.h needed here */
#define M6_IOCTL_HW_PARAMS     _IOWR('A', 0x11, struct m6_hw_params)
#define M6_IOCTL_PREPARE       _IO('A', 0x40)
#define M6_IOCTL_WRITEI_FRAMES _IOW('A', 0x50, struct m6_xferi)

struct m6_xferi {
    unsigned long result;
    const void *buf;
    unsigned long frames;
};

struct m6_hw_params {
    unsigned int flags;
    unsigned int masks[3];
    unsigned int rate_min, rate_max;
    unsigned int channels_min, channels_max;
    unsigned int buffer_size_min, buffer_size_max, buffer_bytes_max;
    unsigned int period_bytes_min, period_bytes_max;
    unsigned int periods_min, periods_max;
    unsigned int period_size_min, period_size_max;
    unsigned int fifo_size;
    unsigned char reserved[64];
};

static int dsp_fd = -1;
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
    if (fd < 0)
        return -1;

    struct m6_hw_params p;
    memset(&p, 0, sizeof p);
    if (ioctl(fd, M6_IOCTL_HW_PARAMS, &p) < 0)
        logf("M6 pcm: HW_PARAMS failed: %s", strerror(errno));
    else
        logf("M6 pcm: %s rate=%u-%u ch=%u-%u buffer_max=%u period_max=%u",
             path, p.rate_min, p.rate_max, p.channels_min, p.channels_max,
             p.buffer_size_max, p.period_size_max);

    if (ioctl(fd, M6_IOCTL_PREPARE, 0) < 0)
        logf("M6 pcm: PREPARE failed: %s", strerror(errno));

    return fd;
}

static void *writer_thread(void *arg)
{
    const void *addr;
    size_t size;
    (void)arg;

    while (pcm_playing)
    {
        pcm_play_lock();
        bool more = pcm_play_dma_complete_callback(PCM_DMAST_OK, &addr, &size);
        pcm_play_unlock();

        if (!more || size == 0)
        {
            sleep_ms(1);
            continue;
        }

        struct m6_xferi x;
        x.buf = addr;
        x.frames = size / (M6_CHANNELS * 2);

        if (ioctl(dsp_fd, M6_IOCTL_WRITEI_FRAMES, &x) < 0)
        {
            xruns++;
            ioctl(dsp_fd, M6_IOCTL_PREPARE, 0);
            sleep_ms(5);
            continue;
        }
        frames_written += x.result;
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
