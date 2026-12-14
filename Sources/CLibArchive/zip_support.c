#include "zip_support.h"
#include <stdlib.h>
#include <string.h>
#include <zlib.h>

struct MPDeflater {
    z_stream stream;
    int initialized;
};

static void set_zip_error(char **error, const char *message) {
    if (error == NULL) return;
    *error = strdup(message);
}

MPDeflater *mp_deflater_new(int level, char **error) {
    if (error != NULL) *error = NULL;
    MPDeflater *deflater = calloc(1, sizeof(MPDeflater));
    if (deflater == NULL) {
        set_zip_error(error, "内存不足");
        return NULL;
    }
    int status = deflateInit2(&deflater->stream, level, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY);
    if (status != Z_OK) {
        set_zip_error(error, "无法初始化 DEFLATE 压缩器");
        free(deflater);
        return NULL;
    }
    deflater->initialized = 1;
    return deflater;
}

void mp_deflater_free(MPDeflater *deflater) {
    if (deflater == NULL) return;
    if (deflater->initialized) deflateEnd(&deflater->stream);
    free(deflater);
}

int mp_deflater_step(MPDeflater *deflater,
                     const void *input,
                     size_t input_length,
                     void *output,
                     size_t output_capacity,
                     size_t *consumed,
                     size_t *produced,
                     int finish,
                     char **error) {
    if (error != NULL) *error = NULL;
    if (deflater == NULL || output == NULL || consumed == NULL || produced == NULL) {
        set_zip_error(error, "压缩器参数无效");
        return -1;
    }
    deflater->stream.next_in = (Bytef *)input;
    deflater->stream.avail_in = (uInt)input_length;
    deflater->stream.next_out = (Bytef *)output;
    deflater->stream.avail_out = (uInt)output_capacity;
    int status = deflate(&deflater->stream, finish ? Z_FINISH : Z_NO_FLUSH);
    *consumed = input_length - deflater->stream.avail_in;
    *produced = output_capacity - deflater->stream.avail_out;
    if (status == Z_STREAM_END) return 0;
    if (status == Z_OK || status == Z_BUF_ERROR) return 1;
    set_zip_error(error, "DEFLATE 压缩失败");
    return -1;
}

uint32_t mp_zip_crc32(uint32_t crc, const void *data, size_t length) {
    return (uint32_t)crc32(crc, (const Bytef *)data, (uInt)length);
}
