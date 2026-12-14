#ifndef MACPICK_LIBARCHIVE_SHIM_H
#define MACPICK_LIBARCHIVE_SHIM_H

#include <stddef.h>
#include <stdint.h>
#include <time.h>
#include <sys/types.h>

typedef struct MPArchiveEntry {
    char *path;
    int64_t size;
    int64_t mtime;
    int is_directory;
} MPArchiveEntry;

typedef struct MPArchiveList {
    MPArchiveEntry *entries;
    int count;
} MPArchiveList;

/// Reads the archive's entry metadata. Returns 0 on success, -1 on failure.
/// On failure, *error receives a malloc'd message that must be freed with mp_free_string.
int mp_archive_list(const char *path,
                    const char *header_charset,
                    MPArchiveList *out_list,
                    char **error);

/// Extracts one exact entry, or every entry under `prefix` when prefix is non-NULL.
/// Output is written below dest_dir using the archive's own paths.
/// Returns the number of entries extracted, or -1 on failure.
int mp_archive_extract(const char *path,
                       const char *exact_path,
                       const char *prefix,
                       const char *dest_dir,
                       const char *header_charset,
                       char **error);

void mp_free_list(MPArchiveList *list);
void mp_free_string(char *string);

#endif
