#ifndef MACPICK_ZIP_SUPPORT_H
#define MACPICK_ZIP_SUPPORT_H

#include <stddef.h>
#include <stdint.h>

typedef struct MPDeflater MPDeflater;

MPDeflater *mp_deflater_new(int level, char **error);
void mp_deflater_free(MPDeflater *deflater);

/// Feeds bytes to a raw DEFLATE stream.
/// Returns 0 at the end of the stream, 1 when more calls are needed, -1 on failure.
int mp_deflater_step(MPDeflater *deflater,
                     const void *input,
                     size_t input_length,
                     void *output,
                     size_t output_capacity,
                     size_t *consumed,
                     size_t *produced,
                     int finish,
                     char **error);

uint32_t mp_zip_crc32(uint32_t crc, const void *data, size_t length);

#endif
