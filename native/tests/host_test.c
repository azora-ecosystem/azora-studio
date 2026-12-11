#define _DARWIN_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#include "../host/azora_studio_host.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static void complete(int64_t process, int status) {
    int result;
    const struct timespec interval = {0, 1000000};
    int attempts = 0;
    do {
        result = azs_process_poll(process);
        nanosleep(&interval, NULL);
        assert(++attempts < 10000 && "native child did not complete within probe deadline");
    } while (result == -1);
    assert(result == status);
}

static void template_probe(const char *base) {
    char source[4096], target[4096], asset[4096];
    snprintf(source, sizeof source, "%s/template", base);
    snprintf(target, sizeof target, "%s/Project with spaces", base);
    snprintf(asset, sizeof asset, "%s/template/texture.bin", base);
    int64_t template = azs_project_open(source, 1); assert(template);
    const char *scene = "{\"format\":\"azora-scene\",\"version\":2,\"entities\":[]}";
    int64_t buffer = azs_buffer_new(scene); assert(buffer);
    assert(azs_project_write(template, "scene.azscene", buffer));
    assert(!azs_project_from_template(target, source, ""));
    assert(access(target, F_OK) != 0);
    assert(azs_project_write(template, "src/main.az", buffer));
    assert(azs_buffer_close(buffer));
    assert(azs_project_close(template));
    const unsigned char texture[] = {0, 127, 255};
    FILE *file = fopen(asset, "wb"); assert(file);
    assert(fwrite(texture, 1, sizeof texture, file) == sizeof texture);
    assert(fclose(file) == 0);
    assert(azs_project_from_template(target, source, ""));
    assert(!azs_project_from_template(target, source, ""));
    int64_t created = azs_project_open(target, 0); assert(created);
    buffer = azs_project_read(created, "scene.azscene"); assert(buffer);
    assert(!strcmp(azs_buffer_text(buffer), scene));
    assert(azs_buffer_close(buffer));
    buffer = azs_project_read(created, "azora.azon"); assert(buffer);
    assert(strstr(azs_buffer_text(buffer), "Project with spaces"));
    assert(azs_buffer_close(buffer));
    assert(azs_project_close(created));
    snprintf(asset, sizeof asset, "%s/Project with spaces/texture.bin", base);
    file = fopen(asset, "rb"); assert(file);
    unsigned char copied[sizeof texture];
    assert(fread(copied, 1, sizeof copied, file) == sizeof copied);
    assert(!memcmp(copied, texture, sizeof texture));
    assert(fclose(file) == 0);

    template = azs_project_open(source, 0); assert(template);
    buffer = azs_buffer_new("func start() {}"); assert(buffer);
    assert(azs_project_make_dir(template, "game"));
    assert(azs_project_write(template, "game/thirdPerson.az", buffer));
    assert(azs_buffer_close(buffer));
    assert(azs_project_close(template));
    snprintf(target, sizeof target, "%s/Custom entry", base);
    const char *configured = "{\"project\":{\"entry\":\"thirdPerson.az\",\"src\":\"game\"}}";
    assert(!azs_project_from_template_with_entry(target, source, configured, "game/missing.az"));
    assert(azs_project_from_template_with_entry(target, source, configured, "game/thirdPerson.az"));
    created = azs_project_open(target, 0); assert(created);
    buffer = azs_project_read(created, "game/thirdPerson.az"); assert(buffer);
    assert(azs_buffer_close(buffer));
    assert(azs_project_close(created));
}

int main(int argc, char **argv) {
    assert(argc == 3);
    assert(azs_abi_version() == 1);
    template_probe(argv[1]);
    char root[4096]; snprintf(root, sizeof root, "%s/project", argv[1]);
    int64_t project = azs_project_open(root, 1); assert(project);
    assert(!azs_project_open(root, 1)); // create never overwrites an existing project.
    int64_t buffer = azs_buffer_new("func main() { }\n"); assert(buffer);
    assert(azs_project_write(project, "src/main.az", buffer));
    int64_t listing = azs_project_list(project, "."); assert(listing);
    assert(strstr(azs_buffer_text(listing), "d src\n"));
    assert(azs_buffer_close(listing));
    listing = azs_project_list(project, "src"); assert(listing);
    assert(strstr(azs_buffer_text(listing), "f main.az\n"));
    assert(azs_buffer_close(listing));
    listing = azs_project_list(project, "."); assert(listing);
    assert(strstr(azs_buffer_text(listing), "d src\n"));
    assert(azs_buffer_close(listing));
    int64_t copy = azs_project_read(project, "src/main.az"); assert(copy);
    assert(!strcmp(azs_buffer_text(copy), "func main() { }\n"));
    assert(azs_buffer_byte(copy, -1) == -1);
    assert(azs_buffer_byte(copy, azs_buffer_size(copy)) == -1);
    int64_t unicode = azs_buffer_new("\xce\xb1" "B"); assert(unicode);
    int64_t search = azs_buffer_new("B"); assert(search);
    assert(azs_buffer_find(unicode, search, 0) == 2);
    assert(azs_buffer_find(unicode, search, 2) == 2);
    assert(azs_buffer_find(unicode, search, 3) == -1);
    assert(azs_buffer_close(search));
    int64_t edited = azs_buffer_splice_byte(unicode, 0, 2, 'A'); assert(edited);
    assert(!strcmp(azs_buffer_text(edited), "AB"));
    assert(!azs_buffer_splice_byte(unicode, 4, 0, 'A'));
    assert(!azs_buffer_splice_byte(unicode, 0, 0, 0));
    int64_t view = azs_buffer_slice(edited, 1, 2); assert(view);
    assert(!strcmp(azs_buffer_text(view), "B"));
    assert(azs_buffer_close(view));
    assert(azs_buffer_close(edited));
    assert(azs_buffer_close(unicode));
    // Two documents with full undo histories must leave room for the next edit.
    int64_t history[256];
    for (size_t i = 0; i < sizeof history / sizeof *history; ++i) {
        history[i] = azs_buffer_slice(copy, 0, 4);
        assert(history[i]);
    }
    for (size_t i = 0; i < sizeof history / sizeof *history; ++i) {
        assert(!strcmp(azs_buffer_text(history[i]), "func"));
        assert(azs_buffer_close(history[i]));
    }
    assert(!azs_project_write(project, "../escape.az", buffer));
    assert(!azs_project_read(project, "/etc/passwd"));
    char link[4096]; snprintf(link, sizeof link, "%s/project/src/link.az", argv[1]);
    assert(symlink("main.az", link) == 0);
    assert(!azs_project_read(project, "src/link.az"));
    assert(!azs_project_write(project, "src/link.az", buffer));
    assert(azs_buffer_close(copy));
    assert(!azs_buffer_close(copy));
    int64_t newer = azs_buffer_new("new"); assert(newer != copy);
    assert(azs_buffer_size(copy) == -1);
    assert(azs_buffer_size(newer + ((int64_t)1 << 40)) == -1);
    assert(azs_buffer_close(newer));
    assert(azs_buffer_close(buffer));
    assert(azs_project_close(project));
    assert(!azs_project_close(project));
    assert(azs_live_handles() == 0);
    // Never start script/JAR compilers through the installed service endpoint.
    char script[4096]; snprintf(script, sizeof script, "%s/compiler.sh", argv[1]);
    FILE *file = fopen(script, "w"); assert(file);
    assert(fputs("#!/bin/sh\nexit 0\n", file) >= 0);
    assert(fclose(file) == 0); assert(chmod(script, 0700) == 0);
    assert(!azs_process_start(script, "", "", ""));
    int64_t process = azs_process_start(argv[2], "", "output", ""); assert(process);
    complete(process, 7);
    assert(!strcmp(azs_process_output(process), "native output\n"));
    assert(azs_process_close(process));
    process = azs_process_start(argv[2], "", "flood", ""); assert(process);
    complete(process, 0);
    assert(strlen(azs_process_output(process)) == 1024 * 1024);
    assert(azs_process_close(process));
    process = azs_process_start(argv[2], "", "wait", ""); assert(process);
    assert(azs_process_cancel(process));
    assert(azs_process_poll(process) == 137);
    assert(azs_process_close(process));
    assert(azs_live_handles() == 0);
    puts("native host persistence/process/ownership probes passed");
    return 0;
}
