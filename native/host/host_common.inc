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
    #ifdef _WIN32
    DWORD pid;
    HANDLE child, output, job;
#else
    pid_t pid;
#endif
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
    Slot *page = (Slot *)calloc(SLOTS_PER_PAGE, sizeof *page);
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

int32_t azs_project_from_template(const char *root, const char *source, const char *manifest) {
    return azs_project_from_template_with_entry(root, source, manifest, "src/main.az");
}

const char *azs_error(void) { return last_error; }
int32_t azs_live_handles(void) {
    int count = 0;
    for (unsigned page = 0; page < slot_page_count; ++page)
        for (unsigned i = 0; i < SLOTS_PER_PAGE; ++i)
            if (slot_pages[page][i].kind != FREE) ++count;
    return count;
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
    slot->text = (char *)malloc(size + 1);
    if (!slot->text) { fail("out of memory"); release(slot); return 0; }
    memcpy(slot->text, text, size + 1); slot->size = size;
    return handle;
}
int64_t azs_buffer_allocate(int32_t size) {
    if (size < 0 || size > MAX_SOURCE) { fail("invalid buffer size"); return 0; }
    int64_t handle = allocate(BUFFER);
    if (!handle) return 0;
    Slot *slot = get(handle, BUFFER);
    slot->text = (char *)calloc((size_t)size + 1, 1);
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

void azs_diagnostic(int32_t offset, int32_t length, int32_t line, int32_t column, const char *message) {
    printf("diagnostic\t%d\t%d\t%d\t%d\t%s\n", offset, length, line, column, message);
}
void azs_symbol(int32_t offset, int32_t length, int32_t line, int32_t column) {
    printf("symbol\t%d\t%d\t%d\t%d\n", offset, length, line, column);
}
void azs_exit(int32_t status) { exit(status); }

