#ifndef CRectoCbzShrink_h
#define CRectoCbzShrink_h

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Shrinks the CBZ comic at `src_path` into `dst_path`.
///
/// Returns 0 when `dst_path` holds a smaller rewrite of the archive, 1 when
/// `dst_path` holds the unchanged input, or a negative status code when the
/// source could not be read, parsed or written. The implementation lives in
/// the Blood `cbz_shrink` package (`Blood/CbzShrink`).
int32_t recto_cbz_shrink_path(
    const char *src_path,
    const char *dst_path,
    uint32_t max_edge,
    uint32_t jpeg_quality,
    uint64_t target_bytes
);

#ifdef __cplusplus
}
#endif

#endif /* CRectoCbzShrink_h */
