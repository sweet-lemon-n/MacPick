#include "libarchive_shim.h"
#include "archive.h"
#include <errno.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void mp_set_error(char **error, const char *format, ...) {
    if (error == NULL) return;
    va_list args;
    va_start(args, format);
    char *message = NULL;
    if (vasprintf(&message, format, args) < 0) {
        message = strdup("libarchive error");
    }
    va_end(args);
    *error = message;
}

static void mp_set_archive_error(char **error, struct archive *archive, const char *prefix) {
    const char *detail = archive_error_string(archive);
    if (detail == NULL) detail = "unknown libarchive error";
    mp_set_error(error, "%s%s", prefix, detail);
}

void mp_free_list(MPArchiveList *list) {
    if (list == NULL) return;
    if (list->entries != NULL) {
        for (int index = 0; index < list->count; index++) {
            free(list->entries[index].path);
        }
        free(list->entries);
    }
    list->entries = NULL;
    list->count = 0;
}

void mp_free_string(char *string) {
    free(string);
}

static const char *mp_entry_path(struct archive_entry *entry) {
    const char *utf8 = archive_entry_pathname_utf8(entry);
    if (utf8 != NULL && utf8[0] != '\0') return utf8;
    return archive_entry_pathname(entry);
}

int mp_archive_list(const char *path,
                    const char *header_charset,
                    MPArchiveList *out_list,
                    char **error) {
    if (out_list == NULL) return -1;
    out_list->entries = NULL;
    out_list->count = 0;
    if (error != NULL) *error = NULL;

    struct archive *archive = archive_read_new();
    if (archive == NULL) {
        mp_set_error(error, "无法创建 libarchive 读取器");
        return -1;
    }
    archive_read_support_filter_all(archive);
    archive_read_support_format_all(archive);
    if (header_charset != NULL && header_charset[0] != '\0') {
        char option[128];
        snprintf(option, sizeof(option), "hdrcharset=%s", header_charset);
        archive_read_set_options(archive, option);
    }
    if (archive_read_open_filename(archive, path, 10240) != ARCHIVE_OK) {
        mp_set_archive_error(error, archive, "无法打开压缩包：");
        archive_read_free(archive);
        return -1;
    }

    int capacity = 64;
    int count = 0;
    MPArchiveEntry *entries = calloc((size_t)capacity, sizeof(MPArchiveEntry));
    if (entries == NULL) {
        mp_set_error(error, "内存不足");
        archive_read_free(archive);
        return -1;
    }

    struct archive_entry *entry = NULL;
    int status = ARCHIVE_OK;
    while ((status = archive_read_next_header(archive, &entry)) == ARCHIVE_OK) {
        const char *entry_path = mp_entry_path(entry);
        if (entry_path == NULL || entry_path[0] == '\0') {
            archive_read_data_skip(archive);
            continue;
        }
        if (count == capacity) {
            capacity *= 2;
            MPArchiveEntry *grown = realloc(entries, (size_t)capacity * sizeof(MPArchiveEntry));
            if (grown == NULL) {
                mp_set_error(error, "内存不足");
                free(entries);
                archive_read_free(archive);
                return -1;
            }
            entries = grown;
        }
        mode_t mode = archive_entry_filetype(entry);
        int is_directory = mode == AE_IFDIR || entry_path[strlen(entry_path) - 1] == '/';
        entries[count].path = strdup(entry_path);
        entries[count].size = archive_entry_size(entry);
        entries[count].mtime = (int64_t)archive_entry_mtime(entry);
        entries[count].is_directory = is_directory;
        count++;
        archive_read_data_skip(archive);
    }
    if (status != ARCHIVE_EOF) {
        mp_set_archive_error(error, archive, "读取压缩包失败：");
        mp_free_list(&(MPArchiveList){ entries, count });
        archive_read_free(archive);
        return -1;
    }

    archive_read_close(archive);
    archive_read_free(archive);
    out_list->entries = entries;
    out_list->count = count;
    return 0;
}

static int mp_copy_data(struct archive *reader, struct archive *writer, char **error) {
    const void *buffer = NULL;
    size_t size = 0;
    la_int64_t offset = 0;
    for (;;) {
        int status = archive_read_data_block(reader, &buffer, &size, &offset);
        if (status == ARCHIVE_EOF) return 0;
        if (status < ARCHIVE_WARN) {
            mp_set_archive_error(error, reader, "读取条目数据失败：");
            return -1;
        }
        int write_status = archive_write_data_block(writer, buffer, size, offset);
        if (write_status < ARCHIVE_WARN) {
            mp_set_archive_error(error, writer, "写入条目数据失败：");
            return -1;
        }
    }
}

int mp_archive_extract(const char *path,
                       const char *exact_path,
                       const char *prefix,
                       const char *dest_dir,
                       const char *header_charset,
                       char **error) {
    if (error != NULL) *error = NULL;
    if (path == NULL || dest_dir == NULL || (exact_path == NULL && prefix == NULL)) {
        mp_set_error(error, "参数无效");
        return -1;
    }
    size_t prefix_len = prefix == NULL ? 0 : strlen(prefix);

    struct archive *reader = archive_read_new();
    struct archive *writer = archive_write_disk_new();
    if (reader == NULL || writer == NULL) {
        if (reader != NULL) archive_read_free(reader);
        if (writer != NULL) archive_write_free(writer);
        mp_set_error(error, "无法创建解压引擎");
        return -1;
    }
    archive_read_support_filter_all(reader);
    archive_read_support_format_all(reader);
    if (header_charset != NULL && header_charset[0] != '\0') {
        char option[128];
        snprintf(option, sizeof(option), "hdrcharset=%s", header_charset);
        archive_read_set_options(reader, option);
    }
    int options = ARCHIVE_EXTRACT_TIME | ARCHIVE_EXTRACT_PERM |
                  ARCHIVE_EXTRACT_SECURE_SYMLINKS | ARCHIVE_EXTRACT_SECURE_NODOTDOT |
                  ARCHIVE_EXTRACT_SECURE_NOABSOLUTEPATHS | ARCHIVE_EXTRACT_ACL |
                  ARCHIVE_EXTRACT_XATTR;
    archive_write_disk_set_options(writer, options);
    archive_write_disk_set_standard_lookup(writer);

    if (archive_read_open_filename(reader, path, 10240) != ARCHIVE_OK) {
        mp_set_archive_error(error, reader, "无法打开压缩包：");
        archive_read_free(reader);
        archive_write_free(writer);
        return -1;
    }

    int extracted = 0;
    struct archive_entry *entry = NULL;
    int status = ARCHIVE_OK;
    while ((status = archive_read_next_header(reader, &entry)) == ARCHIVE_OK) {
        const char *entry_path = mp_entry_path(entry);
        if (entry_path == NULL) {
            archive_read_data_skip(reader);
            continue;
        }
        int matches = 0;
        if (exact_path != NULL && strcmp(entry_path, exact_path) == 0) {
            matches = 1;
        } else if (prefix != NULL) {
            if (strncmp(entry_path, prefix, prefix_len) == 0 &&
                (entry_path[prefix_len] == '\0' || entry_path[prefix_len] == '/')) {
                matches = 1;
            }
        }
        if (!matches) {
            archive_read_data_skip(reader);
            continue;
        }

        char *target = NULL;
        if (asprintf(&target, "%s/%s", dest_dir, entry_path) < 0 || target == NULL) {
            mp_set_error(error, "无法构造输出路径");
            archive_read_free(reader);
            archive_write_free(writer);
            return -1;
        }
        archive_entry_set_pathname(entry, target);
        free(target);

        int header_status = archive_write_header(writer, entry);
        if (header_status < ARCHIVE_WARN) {
            mp_set_archive_error(error, writer, "创建文件失败：");
            archive_read_free(reader);
            archive_write_free(writer);
            return -1;
        }
        if (archive_entry_size(entry) > 0) {
            if (mp_copy_data(reader, writer, error) < 0) {
                archive_read_free(reader);
                archive_write_free(writer);
                return -1;
            }
        } else {
            archive_read_data_skip(reader);
        }
        int finish_status = archive_write_finish_entry(writer);
        if (finish_status < ARCHIVE_WARN) {
            mp_set_archive_error(error, writer, "完成文件写入失败：");
            archive_read_free(reader);
            archive_write_free(writer);
            return -1;
        }
        extracted++;
    }
    if (status != ARCHIVE_EOF) {
        mp_set_archive_error(error, reader, "读取压缩包失败：");
        archive_read_free(reader);
        archive_write_free(writer);
        return -1;
    }

    archive_read_close(reader);
    archive_read_free(reader);
    archive_write_close(writer);
    archive_write_free(writer);
    if (extracted == 0) {
        mp_set_error(error, "压缩包中没有匹配的条目");
        return -1;
    }
    return extracted;
}
