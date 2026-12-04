#include <assert.h>
#include "sloppy_ota.h"

int main(void)
{
    struct sl_ota_status st;
    sl_ota_boot();
    sl_ota_scan();
    sl_ota_status(&st);
    assert(st.state == SL_OTA_NONE && !st.key && !sl_ota_busy());
    assert(!sl_ota_install() && !sl_ota_download());
    assert(sl_ota_upload_begin(123) == 403);
    assert(!sl_ota_upload_write("x", 1));
    assert(sl_ota_swap() != SL_OTA_OK && sl_ota_revert() != SL_OTA_OK);
    return 0;
}
