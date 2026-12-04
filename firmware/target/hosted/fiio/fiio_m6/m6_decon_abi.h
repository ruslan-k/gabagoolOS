/* FiiO M6 vendor WIN_CONFIG wire layout.
 * Reconstructed from shipped /system/lib/libdisplay.so, not header arithmetic.
 * COLOR and immutable ION BUFFER output were verified with a physical camera.
 * Linear window 0 uses DMA channel 1 and RGBA8888=2, captured from native HWC.
 * DPP transforms, other enum values and the exact live kernel branch remain unverified.
 * Preserve natural 8-byte union alignment. Do not add packed to fit a size.
 */
#ifndef M6_DECON_ABI_H
#define M6_DECON_ABI_H
#include <stdint.h>
#include <stddef.h>
#include <sys/ioctl.h>

#define M6_MAX_DECON_WIN 7
#define M6_WIN_CONFIG_SLOTS 8
#define M6_IOCTL_WIN_CONFIG 0x458846d1UL
#define M6_IOC_DIR   ((M6_IOCTL_WIN_CONFIG >> 30) & 3)
#define M6_IOC_TYPE  ((M6_IOCTL_WIN_CONFIG >> 8) & 0xff)
#define M6_IOC_NR    (M6_IOCTL_WIN_CONFIG & 0xff)
#define M6_IOC_SIZE  ((M6_IOCTL_WIN_CONFIG >> 16) & 0x3fff)
_Static_assert(M6_IOC_DIR == 1, "WIN_CONFIG direction is WRITE");
_Static_assert(M6_IOC_TYPE == 'F', "WIN_CONFIG type is F");
_Static_assert(M6_IOC_NR == 209, "WIN_CONFIG number is 209");
_Static_assert(M6_IOC_SIZE == 1416, "WIN_CONFIG copied bytes");

enum m6_win_state { M6_WIN_DISABLED = 0, M6_WIN_COLOR, M6_WIN_BUFFER, M6_WIN_UPDATE };
enum m6_blending { M6_BLENDING_NONE = 0, M6_BLENDING_PREMULT, M6_BLENDING_COVERAGE, M6_BLENDING_MAX };
/* Legacy enum hypotheses: not acceptance evidence for BUFFER operation. */
enum m6_idma_type { M6_IDMA_G0 = 0, M6_IDMA_G1, M6_IDMA_VG0, M6_IDMA_VG1, M6_IDMA_VGR0, M6_IDMA_VGR1, M6_IDMA_WB };
enum m6_pixel_format {
    M6_FMT_ARGB_8888 = 0, M6_FMT_ABGR_8888, M6_FMT_RGBA_8888, M6_FMT_BGRA_8888,
    M6_FMT_XRGB_8888, M6_FMT_XBGR_8888, M6_FMT_RGBX_8888, M6_FMT_BGRX_8888,
    M6_FMT_RGBA_5551, M6_FMT_RGB_565,
};
struct m6_win_rect { int32_t x, y; uint32_t w, h; };
struct m6_frame { int32_t x, y; uint32_t w, h, f_w, f_h; };
/* This 32-byte boundary follows adjacent field accesses in the vendor ELF.
 * Do not import the incompatible 40-byte dpu/ struct or invent its semantics.
 * It is zero for COLOR; decode its BUFFER members before using them. */
struct m6_dpp_params { uint8_t opaque[32]; } __attribute__((aligned(8)));
struct m6_win_config {
    enum m6_win_state state;
    union {
        uint32_t color;
        struct {
            int32_t fd_idma[3];
            int32_t fence_fd;
            int32_t plane_alpha;
            enum m6_blending blending;
            enum m6_idma_type idma_type;
            enum m6_pixel_format format;
            struct m6_dpp_params dpp_parm;
            struct m6_win_rect block_area, transparent_area, opaque_area;
            struct m6_frame src;
        };
    };
    struct m6_frame dst;
    uint8_t protection, compression;
};
struct m6_win_config_data {
    int32_t fence;
    int32_t fd_odma;
    struct m6_win_config config[M6_WIN_CONFIG_SLOTS];
};
_Static_assert(sizeof(struct m6_frame) == 24, "vendor frame size");
_Static_assert(sizeof(struct m6_dpp_params) == 32, "opaque DPP span");
_Static_assert(_Alignof(struct m6_win_config) == 8, "vendor union alignment");
_Static_assert(sizeof(struct m6_win_config) == 176, "vendor array stride");
_Static_assert(sizeof(struct m6_win_config_data) == 1416, "vendor request bytes");
_Static_assert(offsetof(struct m6_win_config, state) == 0, "state");
_Static_assert(offsetof(struct m6_win_config, color) == 8, "vendor COLOR load at 0x5f5a");
_Static_assert(offsetof(struct m6_win_config, fd_idma) == 8, "fd_idma");
_Static_assert(offsetof(struct m6_win_config, fence_fd) == 20, "fence_fd");
_Static_assert(offsetof(struct m6_win_config, plane_alpha) == 24, "plane_alpha");
_Static_assert(offsetof(struct m6_win_config, blending) == 28, "blending");
_Static_assert(offsetof(struct m6_win_config, idma_type) == 32, "idma_type");
_Static_assert(offsetof(struct m6_win_config, format) == 36, "format");
_Static_assert(offsetof(struct m6_win_config, dpp_parm) == 40, "DPP start");
_Static_assert(offsetof(struct m6_win_config, block_area) == 72, "block span");
_Static_assert(offsetof(struct m6_win_config, transparent_area) == 88, "transparent span");
_Static_assert(offsetof(struct m6_win_config, opaque_area) == 104, "opaque span");
_Static_assert(offsetof(struct m6_win_config, src) == 120, "src");
_Static_assert(offsetof(struct m6_win_config, dst) == 144, "dst");
_Static_assert(offsetof(struct m6_win_config, protection) == 168, "protection");
_Static_assert(offsetof(struct m6_win_config, compression) == 169, "compression adjacent; semantics pending");
_Static_assert(offsetof(struct m6_win_config_data, config) == 8, "vendor array base");

/* ARM32 ION compat ABI: libion.so ion_alloc at 0xa4a/0xa50 uses 0xc0144900. */
struct m6_ion_alloc {
    uint32_t len;
    uint32_t align;
    uint32_t heap_id_mask;
    uint32_t flags;
    int32_t handle;
};
struct m6_ion_handle { int32_t handle; };
struct m6_ion_fd { int32_t handle; int32_t fd; };
#define M6_ION_IOC_ALLOC _IOWR('I', 0, struct m6_ion_alloc)
#define M6_ION_IOC_FREE  _IOWR('I', 1, struct m6_ion_handle)
#define M6_ION_IOC_SHARE _IOWR('I', 4, struct m6_ion_fd)
#define M6_ION_IOC_SYNC  _IOWR('I', 7, struct m6_ion_fd)
_Static_assert(sizeof(struct m6_ion_alloc) == 20, "ARM32 ION allocation bytes");
_Static_assert(M6_ION_IOC_ALLOC == 0xc0144900, "ARM32 ION allocation command");
#endif
