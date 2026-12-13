#define _DARWIN_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#define _XOPEN_SOURCE 700
#include "azora_studio_host.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <ftw.h>
#include <limits.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/resource.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#ifdef __APPLE__
#include <crt_externs.h>
#else
extern char **environ;
#endif

enum {
    SLOT_INDEX_BITS = 16,
    SLOTS_PER_PAGE = 128,
    MAX_SLOT_PAGES = (1 << SLOT_INDEX_BITS) / SLOTS_PER_PAGE,
    MAX_SOURCE = 16 * 1024 * 1024,
    MAX_OUTPUT = 1024 * 1024
};
enum Kind { FREE, PROJECT, BUFFER, PROCESS };
typedef struct {
    enum Kind kind;
    uint32_t generation;
    char *text;
    size_t size, capacity;
    int fd;
    pid_t pid;
    int status, done, independent;
} Slot;
/* Pages keep Slot pointers valid while a buffer edit allocates another handle. */
static Slot *slot_pages[MAX_SLOT_PAGES];
static unsigned slot_page_count;
static char last_error[256];
static unsigned temp_sequence;

static int fail(const char *message) {
    snprintf(last_error, sizeof last_error, "%s", message);
    return 0;
}
static int system_fail(const char *message) {
    snprintf(last_error, sizeof last_error, "%s: %s", message, strerror(errno));
    return 0;
}
static Slot *get(int64_t handle, enum Kind kind) {
    uint64_t id = (uint64_t)handle;
    unsigned index = (unsigned)(id & ((1u << SLOT_INDEX_BITS) - 1));
    unsigned page = index / SLOTS_PER_PAGE;
    uint64_t generation = id >> SLOT_INDEX_BITS;
    Slot *slot = page < slot_page_count ? &slot_pages[page][index % SLOTS_PER_PAGE] : NULL;
    if (handle <= 0 || !slot || slot->kind != kind || slot->generation != generation) {
        fail("invalid, stale or closed native handle");
        return NULL;
    }
    return slot;
}
static int64_t claim_slot(Slot *slot, unsigned index, enum Kind kind) {
    uint32_t generation = slot->generation + 1;
    *slot = (Slot){ .kind = kind, .generation = generation, .fd = -1 };
    return (int64_t)(((uint64_t)generation << SLOT_INDEX_BITS) | index);
}
static int64_t allocate(enum Kind kind) {
    for (unsigned page = 0; page < slot_page_count; ++page) {
        for (unsigned i = 0; i < SLOTS_PER_PAGE; ++i) {
            Slot *slot = &slot_pages[page][i];
            /* A slot whose generation would wrap is retired. */
            if (slot->kind == FREE && slot->generation < UINT32_MAX)
                return claim_slot(slot, page * SLOTS_PER_PAGE + i, kind);
        }
    }
    if (slot_page_count == MAX_SLOT_PAGES) return fail("native handle capacity exhausted");
    Slot *page = calloc(SLOTS_PER_PAGE, sizeof *page);
    if (!page) return fail("out of memory");
    unsigned index = slot_page_count * SLOTS_PER_PAGE;
    slot_pages[slot_page_count++] = page;
    return claim_slot(page, index, kind);
}
static void release(Slot *slot) {
    if (slot->fd >= 0) close(slot->fd);
    free(slot->text);
    slot->text = NULL;
    slot->fd = -1;
    slot->kind = FREE;
}

int32_t azs_abi_version(void) { return 1; }
const char *azs_environment(const char *name) {
    const char *value = getenv(name);
    return value ? value : "";
}
int32_t azs_environment_int(const char *name) {
    const char *text = getenv(name);
    if (!text || !*text) return 0;
    char *end;
    errno = 0;
    long value = strtol(text, &end, 10);
    return errno || *end || value < 0 || value > INT32_MAX ? 0 : (int32_t)value;
}
double azs_monotonic_seconds(void) {
    struct timespec time;
    if (clock_gettime(CLOCK_MONOTONIC, &time) < 0) return 0;
    return (double)time.tv_sec + (double)time.tv_nsec / 1000000000.0;
}
double azs_wall_seconds(void) {
    struct timespec time;
    if (clock_gettime(CLOCK_REALTIME, &time) < 0) return 0;
    return (double)time.tv_sec + (double)time.tv_nsec / 1000000000.0;
}
int32_t azs_set_environment(const char *name, const char *value) {
    if (!name || !*name || !value) { fail("invalid environment variable"); return 0; }
    if (setenv(name, value, 1) < 0) { system_fail("set environment variable"); return 0; }
    return 1;
}
static int copy_file(const char *from, const char *to, mode_t mode) {
    int in = open(from, O_RDONLY);
    if (in < 0) return 0;
    int out = open(to, O_WRONLY | O_CREAT | O_TRUNC, mode & 0777);
    if (out < 0) { close(in); return 0; }
    char bytes[65536];
    int ok = 1;
    for (;;) {
        ssize_t count = read(in, bytes, sizeof bytes);
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) { ok = 0; break; }
        if (count == 0) break;
        for (ssize_t written = 0; written < count;) {
            ssize_t step = write(out, bytes + written, (size_t)(count - written));
            if (step < 0 && errno == EINTR) continue;
            if (step < 0) { ok = 0; break; }
            written += step;
        }
        if (!ok) break;
    }
    close(in);
    if (close(out) < 0) ok = 0;
    return ok;
}
static int copy_tree(const char *from, const char *to, int depth) {
    if (depth > 32) return 0;
    if (mkdir(to, 0755) < 0 && errno != EEXIST) return 0;
    DIR *dir = opendir(from);
    if (!dir) return 0;
    int ok = 1;
    struct dirent *entry;
    while (ok && (entry = readdir(dir))) {
        const char *name = entry->d_name;
        // Hidden entries (., .., .build, .azora-build, .DS_Store) and build output stay behind.
        if (name[0] == '.' || strcmp(name, "build") == 0) continue;
        char source[PATH_MAX], target[PATH_MAX];
        if (snprintf(source, sizeof source, "%s/%s", from, name) >= (int)sizeof source ||
            snprintf(target, sizeof target, "%s/%s", to, name) >= (int)sizeof target) { ok = 0; break; }
        struct stat info;
        if (lstat(source, &info) < 0 || S_ISLNK(info.st_mode)) { ok = 0; break; }
        if (S_ISDIR(info.st_mode)) ok = copy_tree(source, target, depth + 1);
        else if (S_ISREG(info.st_mode)) ok = copy_file(source, target, info.st_mode);
    }
    closedir(dir);
    return ok;
}
int32_t azs_copy_tree(const char *from, const char *to) {
    if (!from || from[0] != '/' || !to || to[0] != '/') { fail("copy needs absolute paths"); return 0; }
    if (!copy_tree(from, to, 0)) { system_fail("copy template"); return 0; }
    return 1;
}

static int remove_entry(const char *path, const struct stat *info, int type, struct FTW *walk) {
    (void)info; (void)type; (void)walk;
    return remove(path);
}

static int publish_directory(const char *stage, const char *target) {
#ifdef __APPLE__
    return renamex_np(stage, target, RENAME_EXCL) == 0;
#else
    if (mkdir(target, 0700) < 0) return 0;
    if (rename(stage, target) == 0) return 1;
    int error = errno;
    rmdir(target);
    errno = error;
    return 0;
#endif
}

static int template_manifest(const char *stage, const char *name, const char *configured) {
    char path[PATH_MAX];
    if (snprintf(path, sizeof path, "%s/azora.azon", stage) >= (int)sizeof path)
        return fail("project manifest path is too long");
    FILE *manifest = fopen(path, configured && *configured ? "w" : "wx");
    if (!manifest) return errno == EEXIST ? 1 : system_fail("create project manifest");
    if (configured && *configured) {
        int written = fputs(configured, manifest) != EOF && fputc('\n', manifest) != EOF;
        return fclose(manifest) == 0 && written ? 1 : system_fail("write project manifest");
    }
    fputs("{\"project\":{\"name\":\"", manifest);
    for (const unsigned char *p = (const unsigned char *)name; *p; ++p) {
        if (*p < 32) { fprintf(manifest, "\\u%04x", *p); continue; }
        if (*p == '"' || *p == '\\') fputc('\\', manifest);
        fputc(*p, manifest);
    }
    fputs("\",\"version\":\"0.1.0\",\"entry\":\"main.az\",\"src\":\"src\",\"targets\":[\"llvm\"]}}\n", manifest);
    int written = !ferror(manifest);
    return fclose(manifest) == 0 && written ? 1 : system_fail("write project manifest");
}

int32_t azs_project_from_template_with_entry(const char *root, const char *source, const char *manifest, const char *entry_path) {
    if (!root || root[0] != '/' || !source || source[0] != '/')
        return fail("project and template need absolute paths");
    const char *name = strrchr(root, '/') + 1;
    if (!*name || !strcmp(name, ".") || !strcmp(name, "..")) return fail("invalid project name");
    struct stat info;
    if (lstat(root, &info) == 0) return fail("a file or project already exists at this location");
    if (errno != ENOENT) return system_fail("check project location");

    char stage[PATH_MAX];
    if (snprintf(stage, sizeof stage, "%.*s.azora-project-XXXXXX", (int)(name - root), root) >= (int)sizeof stage)
        return fail("project path is too long");
    if (!mkdtemp(stage)) return system_fail("prepare project folder");
    int ok = copy_tree(source, stage, 0);
    if (!ok) system_fail("copy project template");
    if (ok) {
        int64_t project = azs_project_open(stage, 0);
        int64_t entry = project ? azs_project_read(project, entry_path) : 0;
        if (entry) azs_buffer_close(entry);
        if (project) azs_project_close(project);
        ok = entry != 0 && template_manifest(stage, name, manifest);
    }
    if (ok) {
        ok = publish_directory(stage, root);
        if (!ok) system_fail("publish project folder");
    }
    if (!ok) nftw(stage, remove_entry, 16, FTW_DEPTH | FTW_PHYS);
    return ok;
}

int32_t azs_project_from_template(const char *root, const char *source, const char *manifest) {
    return azs_project_from_template_with_entry(root, source, manifest, "src/main.az");
}
int64_t azs_peak_memory_bytes(void) {
    struct rusage usage;
    if (getrusage(RUSAGE_SELF, &usage) < 0) return -1;
#ifdef __APPLE__
    return (int64_t)usage.ru_maxrss;
#else
    return (int64_t)usage.ru_maxrss * 1024;
#endif
}
const char *azs_error(void) { return last_error; }
int32_t azs_live_handles(void) {
    int count = 0;
    for (unsigned page = 0; page < slot_page_count; ++page)
        for (unsigned i = 0; i < SLOTS_PER_PAGE; ++i)
            if (slot_pages[page][i].kind != FREE) ++count;
    return count;
}

int64_t azs_project_open(const char *root, int32_t create) {
    if (!root || *root != '/') { fail("an absolute project directory is required"); return 0; }
    if (create && mkdir(root, 0700) < 0) {
        system_fail("create project"); return 0;
    }
    struct stat info;
    if (lstat(root, &info) < 0) { system_fail("open project"); return 0; }
    if (!S_ISDIR(info.st_mode)) { fail("project root must be a directory, not a symlink"); return 0; }
    int fd = open(root, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    if (fd < 0) { system_fail("open project directory"); return 0; }
    int64_t handle = allocate(PROJECT);
    if (!handle) { close(fd); return 0; }
    Slot *slot = get(handle, PROJECT);
    slot->fd = fd;
    slot->text = realpath(root, NULL);
    if (!slot->text) { system_fail("canonical project directory"); release(slot); return 0; }
    if (create && mkdirat(fd, "src", 0700) < 0 && errno != EEXIST) {
        system_fail("create source directory"); release(slot); return 0;
    }
    return handle;
}
int32_t azs_project_close(int64_t handle) {
    Slot *slot = get(handle, PROJECT);
    if (!slot) return 0;
    release(slot); return 1;
}

int64_t azs_buffer_new(const char *text) {
    if (!text) { fail("source text is required"); return 0; }
    size_t size = strlen(text);
    if (size > MAX_SOURCE) { fail("source exceeds 16 MiB limit"); return 0; }
    int64_t handle = allocate(BUFFER);
    if (!handle) return 0;
    Slot *slot = get(handle, BUFFER);
    slot->text = malloc(size + 1);
    if (!slot->text) { fail("out of memory"); release(slot); return 0; }
    memcpy(slot->text, text, size + 1); slot->size = size;
    return handle;
}
int64_t azs_buffer_allocate(int32_t size) {
    if (size < 0 || size > MAX_SOURCE) { fail("invalid buffer size"); return 0; }
    int64_t handle = allocate(BUFFER);
    if (!handle) return 0;
    Slot *slot = get(handle, BUFFER);
    slot->text = calloc((size_t)size + 1, 1);
    if (!slot->text) { fail("out of memory"); release(slot); return 0; }
    slot->size = (size_t)size; return handle;
}
int32_t azs_buffer_set_byte(int64_t handle, int32_t offset, int32_t value) {
    Slot *slot = get(handle, BUFFER);
    if (!slot) return 0;
    if (offset < 0 || (size_t)offset >= slot->size || value < 0 || value > 255)
        return fail("invalid buffer byte store");
    slot->text[offset] = (char)value; return 1;
}
int64_t azs_buffer_splice_byte(int64_t handle, int32_t offset, int32_t remove, int32_t value) {
    Slot *source = get(handle, BUFFER);
    if (!source) return 0;
    if (offset < 0 || remove < 0 || (size_t)offset > source->size ||
        (size_t)remove > source->size - (size_t)offset || value < -1 || value == 0 || value > 127) {
        fail("invalid source edit range"); return 0;
    }
    size_t added = value < 0 ? 0 : 1;
    size_t size = source->size - (size_t)remove + added;
    if (size > MAX_SOURCE) { fail("edited source exceeds 16 MiB limit"); return 0; }
    int64_t next = azs_buffer_allocate((int32_t)size);
    if (!next) return 0;
    Slot *target = get(next, BUFFER);
    memcpy(target->text, source->text, (size_t)offset);
    if (added) target->text[offset] = (char)value;
    size_t tail = source->size - (size_t)offset - (size_t)remove;
    memcpy(target->text + offset + added, source->text + offset + remove, tail);
    return next;
}
int64_t azs_buffer_slice(int64_t handle, int32_t start, int32_t end) {
    Slot *source = get(handle, BUFFER);
    if (!source) return 0;
    if (start < 0 || end < start || (size_t)end > source->size) {
        fail("invalid source view range"); return 0;
    }
    int64_t slice = azs_buffer_allocate(end - start);
    if (!slice) return 0;
    Slot *target = get(slice, BUFFER);
    memcpy(target->text, source->text + start, (size_t)(end - start));
    return slice;
}
int32_t azs_buffer_truncate(int64_t handle, int32_t size) {
    Slot *source = get(handle, BUFFER);
    if (!source) return 0;
    if (size < 0 || (size_t)size > source->size) return fail("invalid buffer truncate size");
    source->size = (size_t)size; source->text[size] = 0; return 1;
}
int64_t azs_buffer_clone(int64_t handle) {
    Slot *slot = get(handle, BUFFER);
    return slot ? azs_buffer_new(slot->text) : 0;
}
int32_t azs_buffer_close(int64_t handle) {
    Slot *slot = get(handle, BUFFER);
    if (!slot) return 0;
    release(slot); return 1;
}
int32_t azs_buffer_size(int64_t handle) {
    Slot *slot = get(handle, BUFFER);
    return slot ? (int32_t)slot->size : -1;
}
int32_t azs_buffer_byte(int64_t handle, int32_t offset) {
    Slot *slot = get(handle, BUFFER);
    if (!slot) return -1;
    if (offset < 0 || (size_t)offset >= slot->size) return -1;
    return (unsigned char)slot->text[offset];
}
int32_t azs_buffer_find(int64_t handle, int64_t needle, int32_t start) {
    Slot *source = get(handle, BUFFER), *pattern = get(needle, BUFFER);
    if (!source || !pattern || !pattern->size || start < 0 || (size_t)start >= source->size) return -1;
    const char *match = strstr(source->text + start, pattern->text);
    return match ? (int32_t)(match - source->text) : -1;
}
const char *azs_buffer_text(int64_t handle) {
    Slot *slot = get(handle, BUFFER);
    return slot ? slot->text : "";
}

/* Walk each parent component through directory descriptors. Refuse .., empty
 * components, absolute paths and symlinks, including a replaced project path. */
static int parent_fd(Slot *project, const char *relative, char name[NAME_MAX + 1]) {
    if (!relative || !*relative || *relative == '/' || strlen(relative) >= PATH_MAX) {
        fail("invalid relative project path"); return -1;
    }
    char path[PATH_MAX]; strcpy(path, relative);
    int directory = dup(project->fd);
    if (directory < 0) { system_fail("duplicate project directory"); return -1; }
    char *segment = path;
    for (;;) {
        char *slash = strchr(segment, '/');
        if (slash) *slash = 0;
        size_t size = strlen(segment);
        if (!size || size > NAME_MAX || !strcmp(segment, ".") || !strcmp(segment, "..")) {
            close(directory); fail("invalid relative project path"); return -1;
        }
        if (!slash) { strcpy(name, segment); return directory; }
        int next = openat(directory, segment, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
        close(directory);
        if (next < 0) { system_fail("open source parent"); return -1; }
        directory = next; segment = slash + 1;
    }
}
int64_t azs_project_file_stamp(int64_t handle, const char *relative) {
    Slot *project = get(handle, PROJECT);
    if (!project) return 0;
    char name[NAME_MAX + 1];
    int parent = parent_fd(project, relative, name);
    if (parent < 0) return 0;
    struct stat info;
    int found = fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0 && S_ISREG(info.st_mode);
    close(parent);
    if (!found) return 0;
#ifdef __APPLE__
    const struct timespec changed = info.st_ctimespec, modified = info.st_mtimespec;
#else
    const struct timespec changed = info.st_ctim, modified = info.st_mtim;
#endif
    const uint64_t fields[] = {info.st_dev, info.st_ino, info.st_size,
                               changed.tv_sec, changed.tv_nsec, modified.tv_sec, modified.tv_nsec};
    uint64_t stamp = UINT64_C(14695981039346656037);
    for (size_t i = 0; i < sizeof fields / sizeof fields[0]; ++i)
        stamp = (stamp ^ fields[i]) * UINT64_C(1099511628211);
    stamp &= INT64_MAX;
    return stamp ? (int64_t)stamp : 1;
}

int64_t azs_project_read(int64_t handle, const char *relative) {
    Slot *project = get(handle, PROJECT);
    if (!project) return 0;
    char name[NAME_MAX + 1]; int parent = parent_fd(project, relative, name);
    if (parent < 0) return 0;
    int fd = openat(parent, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    close(parent);
    if (fd < 0) { system_fail("open source"); return 0; }
    struct stat info;
    if (fstat(fd, &info) < 0 || !S_ISREG(info.st_mode) || info.st_size < 0 || info.st_size > MAX_SOURCE) {
        close(fd); fail("source must be a regular file of at most 16 MiB"); return 0;
    }
    size_t size = (size_t)info.st_size;
    char *text = malloc(size + 1);
    if (!text) { close(fd); fail("out of memory"); return 0; }
    size_t offset = 0;
    while (offset < size) {
        ssize_t count = read(fd, text + offset, size - offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) { free(text); close(fd); fail("source changed while being read"); return 0; }
        offset += (size_t)count;
    }
    close(fd); text[size] = 0;
    if (memchr(text, 0, size)) { free(text); fail("embedded NUL is not valid source text"); return 0; }
    int64_t result = azs_buffer_new(text); free(text); return result;
}
int32_t azs_project_write(int64_t handle, const char *relative, int64_t buffer) {
    Slot *project = get(handle, PROJECT), *source = get(buffer, BUFFER);
    if (!project || !source) return 0;
    char name[NAME_MAX + 1]; int parent = parent_fd(project, relative, name);
    if (parent < 0) return 0;
    struct stat target;
    if (fstatat(parent, name, &target, AT_SYMLINK_NOFOLLOW) == 0 && !S_ISREG(target.st_mode)) {
        close(parent); return fail("save target must be a regular file, not a symlink");
    }
    char temporary[NAME_MAX + 1];
    snprintf(temporary, sizeof temporary, ".azora-save-%ld-%u", (long)getpid(), ++temp_sequence);
    int fd = openat(parent, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
    if (fd < 0) { close(parent); return system_fail("create atomic save"); }
    size_t offset = 0; int ok = 1;
    while (offset < source->size) {
        ssize_t count = write(fd, source->text + offset, source->size - offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) { ok = system_fail("write source"); break; }
        offset += (size_t)count;
    }
    if (ok && fsync(fd) < 0) ok = system_fail("sync source");
    if (close(fd) < 0 && ok) ok = system_fail("close source");
    if (ok && renameat(parent, temporary, parent, name) < 0) ok = system_fail("commit source");
    if (ok && fsync(parent) < 0) ok = system_fail("sync project directory");
    if (!ok) unlinkat(parent, temporary, 0);
    close(parent); return ok;
}

/* Opens a project directory for listing: the root for "" or ".", otherwise a
 * relative path walked one segment at a time, refusing symlinks. */
static int directory_fd(Slot *project, const char *relative) {
    if (!relative || !*relative || !strcmp(relative, ".")) {
        /* A duplicated descriptor would share the directory's read position. */
        int root = openat(project->fd, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
        if (root < 0) system_fail("open project directory");
        return root;
    }
    char name[NAME_MAX + 1]; int parent = parent_fd(project, relative, name);
    if (parent < 0) return -1;
    int fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    close(parent);
    if (fd < 0) system_fail("open project directory");
    return fd;
}
static int compare_entries(const void *a, const void *b) {
    const char *left = *(const char *const *)a, *right = *(const char *const *)b;
    if (left[0] != right[0]) return left[0] == 'd' ? -1 : 1;
    return strcasecmp(left + 2, right + 2);
}
int64_t azs_project_list(int64_t handle, const char *relative) {
    Slot *project = get(handle, PROJECT);
    if (!project) return 0;
    int fd = directory_fd(project, relative);
    if (fd < 0) return 0;
    DIR *directory = fdopendir(fd);
    if (!directory) { close(fd); system_fail("list project directory"); return 0; }
    char **entries = NULL; size_t count = 0, capacity = 0, bytes = 1;
    struct dirent *entry;
    while ((entry = readdir(directory))) {
        if (entry->d_name[0] == '.') continue; /* hidden files, `.` and `..` */
        struct stat info;
        if (fstatat(dirfd(directory), entry->d_name, &info, AT_SYMLINK_NOFOLLOW) < 0) continue;
        if (!S_ISDIR(info.st_mode) && !S_ISREG(info.st_mode)) continue;
        if (count == capacity) {
            capacity = capacity ? capacity * 2 : 32;
            char **grown = realloc(entries, capacity * sizeof *entries);
            if (!grown) break;
            entries = grown;
        }
        size_t length = strlen(entry->d_name);
        entries[count] = malloc(length + 3);
        if (!entries[count]) break;
        entries[count][0] = S_ISDIR(info.st_mode) ? 'd' : 'f';
        entries[count][1] = ' ';
        memcpy(entries[count] + 2, entry->d_name, length + 1);
        bytes += length + 3;
        ++count;
    }
    closedir(directory);
    qsort(entries, count, sizeof *entries, compare_entries);
    char *text = malloc(bytes);
    if (!text) { for (size_t i = 0; i < count; ++i) free(entries[i]); free(entries); fail("out of memory"); return 0; }
    size_t offset = 0;
    for (size_t i = 0; i < count; ++i) {
        size_t length = strlen(entries[i]);
        memcpy(text + offset, entries[i], length);
        offset += length;
        text[offset++] = '\n';
        free(entries[i]);
    }
    text[offset] = 0;
    free(entries);
    int64_t result = azs_buffer_new(text); free(text); return result;
}
int32_t azs_project_make_dir(int64_t handle, const char *relative) {
    Slot *project = get(handle, PROJECT);
    if (!project) return 0;
    char name[NAME_MAX + 1]; int parent = parent_fd(project, relative, name);
    if (parent < 0) return 0;
    int ok = mkdirat(parent, name, 0700) == 0 || errno == EEXIST;
    if (!ok) system_fail("create project directory");
    close(parent); return ok;
}

static int native_program(const char *program) {
    if (!program || *program != '/') return fail("select an absolute native executable path");
    int fd = open(program, O_RDONLY | O_NOFOLLOW);
    if (fd < 0) return system_fail("open native executable");
    unsigned char magic[4]; struct stat info;
    int ok = fstat(fd, &info) == 0 && S_ISREG(info.st_mode) && read(fd, magic, 4) == 4;
    close(fd);
    if (!ok) return fail("native executable is unreadable");
    int elf = !memcmp(magic, "\177ELF", 4);
    int macho = (!memcmp(magic, "\xcf\xfa\xed\xfe", 4) || !memcmp(magic, "\xce\xfa\xed\xfe", 4) ||
                 !memcmp(magic, "\xfe\xed\xfa\xcf", 4) || !memcmp(magic, "\xfe\xed\xfa\xce", 4) ||
                 !memcmp(magic, "\xca\xfe\xba\xbe", 4) || !memcmp(magic, "\xbe\xba\xfe\xca", 4));
    if (!elf && !macho) return fail("Studio requires a native compiler/tool; script and JAR bootstraps are development-only");
    return access(program, X_OK) == 0 ? 1 : system_fail("native tool is not executable");
}

static int studio_file(const char *bundle, const char *relative, int mode) {
    char path[PATH_MAX];
    struct stat info;
    return snprintf(path, sizeof path, "%s/Contents/%s", bundle, relative) < (int)sizeof path &&
        lstat(path, &info) == 0 && S_ISREG(info.st_mode) && access(path, mode) == 0;
}

int64_t azs_studio_version(const char *bundle) {
    struct stat info;
    if (!bundle || *bundle != '/' || lstat(bundle, &info) < 0 || !S_ISDIR(info.st_mode)) return 0;
    if (!studio_file(bundle, "Info.plist", R_OK) ||
        !studio_file(bundle, "MacOS/azora-studio", X_OK) ||
        !studio_file(bundle, "MacOS/libazora_runtime.dylib", R_OK) ||
        !studio_file(bundle, "Resources/shaders/scene.metallib", R_OK) ||
        !studio_file(bundle, "Resources/studio/theme.azon", R_OK) ||
        !studio_file(bundle, "Resources/toolchain/azora", X_OK) ||
        !studio_file(bundle, "Resources/toolchain/std/core.az", R_OK) ||
        !studio_file(bundle, "Resources/toolchain/engine/workspace.azon", R_OK) ||
        !studio_file(bundle, "Resources/toolchain/engine/tools/build.sh", R_OK) ||
        !studio_file(bundle, "Resources/toolchain/engine/native/macos/libazora_runtime.dylib", R_OK)) return 0;
    char path[PATH_MAX];
    if (snprintf(path, sizeof path, "%s/Contents/Resources/studio-version", bundle) >= (int)sizeof path) return 0;
    int fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return 0;
    char version[65];
    ssize_t size = fstat(fd, &info) == 0 && S_ISREG(info.st_mode) ? read(fd, version, sizeof version) : -1;
    close(fd);
    if (size <= 0 || size >= (ssize_t)sizeof version || version[0] < '0' || version[0] > '9') return 0;
    if (version[size - 1] == '\n') size--;
    for (ssize_t i = 0; i < size; ++i) {
        const char c = version[i];
        if (!(c == '.' || c == '-' || c == '+' || (c >= '0' && c <= '9') ||
              (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))) return 0;
    }
    version[size] = 0;
    return azs_buffer_new(version);
}

int32_t azs_studio_build(const char *bundle) {
    char path[PATH_MAX], number[16];
    if (!bundle || *bundle != '/' ||
        snprintf(path, sizeof path, "%s/Contents/Resources/studio-build", bundle) >= (int)sizeof path) return 0;
    int fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return 0;
    struct stat info;
    ssize_t count = fstat(fd, &info) == 0 && S_ISREG(info.st_mode) ? read(fd, number, sizeof number - 1) : -1;
    close(fd);
    if (count <= 0 || count >= (ssize_t)sizeof number - 1 || number[0] < '1' || number[0] > '9') return 0;
    if (number[count - 1] == '\n') count--;
    number[count] = 0;
    char *end;
    errno = 0;
    long build = strtol(number, &end, 10);
    return errno || *end || build > INT32_MAX ? 0 : (int32_t)build;
}

int32_t azs_studio_install(const char *bundle, const char *library) {
    if (!library || *library != '/') return fail("Choose an absolute Studio library path");
    int64_t manifest = azs_studio_version(bundle);
    if (!manifest) return fail("Choose a complete Azora Studio version package");
    char target[PATH_MAX], stage[PATH_MAX], version[65];
    snprintf(version, sizeof version, "%s", azs_buffer_text(manifest));
    int length = snprintf(target, sizeof target, "%s/Azora Studio %s.app", library, version);
    azs_buffer_close(manifest);
    if (length >= (int)sizeof target ||
        snprintf(stage, sizeof stage, "%s/.azora-install-XXXXXX", library) >= (int)sizeof stage)
        return fail("Studio library path is too long");
    struct stat info;
    if (lstat(target, &info) == 0) return fail("This Studio version is already in the library");
    if (errno != ENOENT) return system_fail("check Studio installation");
    if (!mkdtemp(stage)) return system_fail("prepare Studio installation");
    int ok = copy_tree(bundle, stage, 0);
    if (!ok) system_fail("copy Studio package");
    if (ok) {
        manifest = azs_studio_version(stage);
        ok = manifest && strcmp(azs_buffer_text(manifest), version) == 0;
        if (manifest) azs_buffer_close(manifest);
        if (!ok) fail("The installed package is incomplete or has changed");
    }
    if (ok && !publish_directory(stage, target)) ok = system_fail("publish Studio installation");
    if (!ok) nftw(stage, remove_entry, 16, FTW_DEPTH | FTW_PHYS);
    return ok;
}

int64_t azs_release_stage(const char *library) {
    char path[PATH_MAX];
    if (!library || *library != '/' ||
        snprintf(path, sizeof path, "%s/.azora-download-XXXXXX", library) >= (int)sizeof path)
        return fail("Invalid Studio library directory");
    if (!mkdtemp(path)) return system_fail("prepare Studio download");
    int64_t buffer = azs_buffer_new(path);
    if (!buffer) rmdir(path);
    return buffer;
}

static int release_stage_path(const char *stage) {
    if (!stage || *stage != '/') return 0;
    const char *name = strrchr(stage, '/') + 1;
    return strlen(name) == sizeof ".azora-download-XXXXXX" - 1 && !strncmp(name, ".azora-download-", 16);
}

int32_t azs_release_publish(const char *stage, const char *version, int32_t build) {
    if (!release_stage_path(stage) || !version || !*version || strchr(version, '/') || build <= 0)
        return fail("Invalid Studio download staging path");
    char source[PATH_MAX], target[PATH_MAX], lock_path[PATH_MAX];
    int prefix = (int)(strrchr(stage, '/') - stage);
    if (snprintf(source, sizeof source, "%s/Azora Studio %s.app", stage, version) >= (int)sizeof source ||
        snprintf(target, sizeof target, "%.*s/Azora Studio %s.app", prefix, stage, version) >= (int)sizeof target ||
        snprintf(lock_path, sizeof lock_path, "%.*s/.azora-install.lock", prefix, stage) >= (int)sizeof lock_path)
        return fail("Studio installation path is too long");
    int64_t marker = azs_studio_version(source);
    int valid = marker && !strcmp(azs_buffer_text(marker), version);
    if (marker) azs_buffer_close(marker);
    if (!valid || azs_studio_build(source) != build) return fail("Downloaded Studio does not match the selected build");
    int lock = open(lock_path, O_CREAT | O_RDWR | O_NOFOLLOW, 0600);
    if (lock < 0) return system_fail("open Studio installation lock");
    struct flock write_lock = {.l_type = F_WRLCK, .l_whence = SEEK_SET};
    int result = 0;
    if (fcntl(lock, F_SETLKW, &write_lock) < 0) {
        system_fail("lock Studio installation");
    } else if (publish_directory(source, target)) {
        result = 1;
    } else if (errno != EEXIST && errno != ENOTEMPTY) {
        system_fail("publish Studio installation");
    } else {
        int64_t existing = azs_studio_version(target);
        int compatible = existing && !strcmp(azs_buffer_text(existing), version);
        if (existing) azs_buffer_close(existing);
        if (!compatible) fail("A different application occupies this Studio installation path");
        else if (azs_studio_build(target) >= build) fail("This Studio build is already installed or has been superseded");
        else {
#ifdef __APPLE__
            if (renamex_np(source, target, RENAME_SWAP) == 0) result = 1;
            else system_fail("replace Studio installation");
#else
            fail("Studio release updates are available on macOS");
#endif
        }
    }
    close(lock);
    return result;
}

void azs_release_discard(const char *stage) {
    if (release_stage_path(stage)) nftw(stage, remove_entry, 16, FTW_DEPTH | FTW_PHYS);
}

static int64_t start_process(const char *program, const char *directory, const char *const arguments[], size_t count) {
    if (!native_program(program)) return 0;
    int64_t handle = allocate(PROCESS);
    if (!handle) return 0;
    Slot *process = get(handle, PROCESS);
    process->capacity = MAX_OUTPUT + 1; process->text = calloc(process->capacity, 1);
    if (!process->text) { fail("out of memory"); release(process); return 0; }
    int pipefd[2];
    if (pipe(pipefd) < 0) { system_fail("create process pipe"); release(process); return 0; }
    pid_t pid = fork();
    if (pid < 0) { close(pipefd[0]); close(pipefd[1]); system_fail("start process"); release(process); return 0; }
    if (pid == 0) {
        if (setpgid(0, 0) < 0) _exit(126);
        close(pipefd[0]);
        if (dup2(pipefd[1], STDOUT_FILENO) < 0 || dup2(pipefd[1], STDERR_FILENO) < 0) _exit(126);
        close(pipefd[1]);
        for (unsigned page = 0; page < slot_page_count; ++page)
            for (unsigned i = 0; i < SLOTS_PER_PAGE; ++i) {
                Slot *slot = &slot_pages[page][i];
                if (slot->kind != FREE && slot->fd >= 0) close(slot->fd);
            }
        if (directory && *directory && chdir(directory) < 0) _exit(126);
        char *args[10] = {(char *)program};
        size_t at = 1;
        for (size_t i = 0; i < count; ++i) {
            if (arguments[i] && *arguments[i]) args[at++] = (char *)arguments[i];
        }
        execv(program, args); _exit(127);
    }
    close(pipefd[1]); setpgid(pid, pid);
    if (fcntl(pipefd[0], F_SETFL, O_NONBLOCK) < 0) {
        kill(-pid, SIGKILL); waitpid(pid, NULL, 0); close(pipefd[0]);
        system_fail("configure process output"); release(process); return 0;
    }
    process->fd = pipefd[0]; process->pid = pid; return handle;
}
int64_t azs_process_start(const char *program, const char *directory, const char *first, const char *second) {
    const char *arguments[] = {first, second};
    return start_process(program, directory, arguments, 2);
}

int64_t azs_release_process_start(const char *script, const char *action, const char *url,
                                  const char *library, const char *version, const char *digest, const char *team) {
    if (!script || *script != '/' || access(script, R_OK) < 0) return fail("Azora release installer is missing");
    const char *arguments[] = {script, action, url, library, version, digest, team};
    return start_process("/bin/bash", NULL, arguments, 7);
}

/* Studio inherits the Launcher's log and can keep editing after Launcher closes. */
static int64_t start_studio(const char *program, char **environment) {
    if (!native_program(program)) return 0;
    int64_t handle = allocate(PROCESS);
    if (!handle) return 0;
    Slot *process = get(handle, PROCESS);
    char *args[] = {(char *)program, NULL};
    int result = posix_spawn(&process->pid, program, NULL, NULL, args, environment);
    if (result != 0) {
        release(process);
        errno = result;
        system_fail("open Studio");
        return 0;
    }
    process->independent = 1;
    return handle;
}

static char **studio_environment(void) {
#ifdef __APPLE__
    return *_NSGetEnviron();
#else
    return environ;
#endif
}

int64_t azs_studio_start(const char *program) {
    return start_studio(program, studio_environment());
}

int32_t azs_process_pid(int64_t handle) {
    Slot *process = get(handle, PROCESS);
    return process && !process->done ? process->pid : 0;
}

int64_t azs_engine_process_start(const char *compiler, const char *project, const char *action) {
    if (!native_program(compiler)) return 0;
    if (!action || (strcmp(action, "inspect") && strcmp(action, "build") && strcmp(action, "run"))) {
        fail("unsupported Engine project action"); return 0;
    }
    const char *engine = getenv("AZORA_ENGINE_HOME");
    char script[PATH_MAX];
    if (!engine || *engine != '/' ||
        snprintf(script, sizeof script, "%s/tools/build.sh", engine) >= (int)sizeof script) {
        fail("Select an Azora Engine toolchain"); return 0;
    }
    if (access(script, R_OK) < 0) { system_fail("open Engine build tool"); return 0; }
    if (!azs_set_environment("AZORA_COMPILER_BIN", compiler)) return 0;
    const char *arguments[] = {script, project, action};
    return start_process("/bin/bash", project, arguments, 3);
}

/* Only the child targets Android. Inspection, local Run and Play In Editor
 * continue to inherit the desktop toolchain. Pass the selected serial as
 * one argument, never as shell text. An empty serial builds without adb. */
int64_t azs_android_process_start(const char *compiler, const char *project, const char *serial) {
    if (!native_program(compiler)) return 0;
    const char *engine = getenv("AZORA_ENGINE_HOME");
    char script[PATH_MAX], device[512];
    if (!engine || *engine != '/' ||
        snprintf(script, sizeof script, "%s/tools/build.sh", engine) >= (int)sizeof script ||
        access(script, R_OK) < 0) return fail("Select an Android-capable Azora Engine toolchain");
    if (!serial || snprintf(device, sizeof device, "ANDROID_SERIAL=%s", serial) >= (int)sizeof device)
        return fail("Invalid Android serial");
    const char *arguments[] = {"AZORA_TARGET=android", "AZORA_RENDERER=vulkan", device,
                               "/bin/bash", script, project, *serial ? "run" : "build", compiler};
    return start_process("/usr/bin/env", project, arguments, 8);
}

int64_t azs_shader_process_start(const char *project) {
    const char *engine = getenv("AZORA_ENGINE_HOME");
    char script[PATH_MAX];
    if (!engine || *engine != '/' ||
        snprintf(script, sizeof script, "%s/tools/shader-cook.sh", engine) >= (int)sizeof script) {
        fail("Select an Azora Engine toolchain"); return 0;
    }
    if (!project || *project != '/') {
        fail("Invalid project directory"); return 0;
    }
    if (access(script, R_OK) < 0) { system_fail("open Engine shader tool"); return 0; }
    const char *arguments[] = {script, "--studio", project};
    return start_process("/bin/bash", project, arguments, 3);
}

static void drain(Slot *process) {
    if (process->fd < 0) return;
    char bytes[4096];
    size_t drained = 0;
    for (;;) {
        ssize_t count = read(process->fd, bytes, sizeof bytes);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) break;
        size_t copy = (size_t)count;
        if (copy > MAX_OUTPUT - process->size) copy = MAX_OUTPUT - process->size;
        memcpy(process->text + process->size, bytes, copy);
        process->size += copy; process->text[process->size] = 0;
        /* Continue draining after truncation so the child never blocks. */
        drained += (size_t)count;
        /* A continuously writing child must not monopolize the editor frame. */
        if (drained >= 65536) break;
    }
}
int32_t azs_process_poll(int64_t handle) {
    Slot *process = get(handle, PROCESS);
    if (!process) return -3;
    drain(process);
    if (!process->done) {
        int status; pid_t result = waitpid(process->pid, &status, WNOHANG);
        if (result < 0 && errno != EINTR) { system_fail("wait for process"); return -3; }
        if (result == 0 || result < 0) return -1;
        process->status = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
        process->done = 1; drain(process);
    }
    return process->status;
}
const char *azs_process_output(int64_t handle) {
    Slot *process = get(handle, PROCESS);
    return process && process->text ? process->text : "";
}
int32_t azs_process_cancel(int64_t handle) {
    Slot *process = get(handle, PROCESS);
    if (!process) return 0;
    if (!process->done) {
        /* A child can finish or fail its group setup between start and cancel.
         * Never block waitpid after an unsuccessful group signal. The direct
         * child remains ours and is the safe fallback target. */
        if (kill(-process->pid, SIGKILL) < 0 && kill(process->pid, SIGKILL) < 0 && errno != ESRCH)
            return system_fail("signal process cancellation");
        int status; pid_t result;
        do { result = waitpid(process->pid, &status, 0); } while (result < 0 && errno == EINTR);
        if (result < 0) return system_fail("cancel process");
        process->done = 1; process->status = 128 + SIGKILL; drain(process);
    }
    return 1;
}
int32_t azs_process_close(int64_t handle) {
    Slot *process = get(handle, PROCESS);
    if (!process) return 0;
    if (!process->done && !process->independent && !azs_process_cancel(handle)) return 0;
    release(process); return 1;
}
void azs_diagnostic(int32_t offset, int32_t length, int32_t line, int32_t column, const char *message) {
    printf("diagnostic\t%d\t%d\t%d\t%d\t%s\n", offset, length, line, column, message);
}
void azs_symbol(int32_t offset, int32_t length, int32_t line, int32_t column) {
    printf("symbol\t%d\t%d\t%d\t%d\n", offset, length, line, column);
}
void azs_exit(int32_t status) { exit(status); }
void azs_wait_tick(void) {
    const struct timespec tick = {0, 1000000};
    nanosleep(&tick, NULL);
}

