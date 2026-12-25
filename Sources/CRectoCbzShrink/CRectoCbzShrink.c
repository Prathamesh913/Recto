#include "CRectoCbzShrink.h"

#include <stddef.h>
#include <string.h>

extern int32_t recto_cbz_shrink(
    const uint8_t *src_ptr,
    size_t src_len,
    const uint8_t *dst_ptr,
    size_t dst_len,
    uint32_t max_edge,
    uint32_t quality,
    uint64_t target_bytes
);

int32_t recto_cbz_shrink_path(
    const char *src_path,
    const char *dst_path,
    uint32_t max_edge,
    uint32_t jpeg_quality,
    uint64_t target_bytes
) {
    if (src_path == NULL || dst_path == NULL) {
        return -1;
    }
    return recto_cbz_shrink(
        (const uint8_t *)src_path,
        strlen(src_path),
        (const uint8_t *)dst_path,
        strlen(dst_path),
        max_edge,
        jpeg_quality,
        target_bytes
    );
}
