/* gamma-hold: hold per-channel gamma multipliers on every output.
 *
 *   gamma-hold <r> <g> <b>      multipliers in [0,1], applied to identity ramps
 *
 * Speaks zwlr_gamma_control_manager_v1 (the same protocol wlsunset uses, so it
 * cannot run alongside wlsunset — one gamma client per output). Ramps revert
 * when this process exits, so it stays resident.
 *
 * Built by warm-layer.nix beside this file, which also generates the protocol
 * header included below and runs it as the gamma-hold user service. Why the
 * multipliers are what they are: subsystems/color-management/
 * 2026-08-21_lived-white-match.md, with the full derivation in
 * 2026-07-05_srgb-clamp-results.md, under the lived-white derivation.
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
#include <wayland-client.h>
#include "wlr-gamma-control-unstable-v1-client-protocol.h"

struct output {
    struct wl_output *wl_output;
    struct zwlr_gamma_control_v1 *control;
    uint32_t size;
    int failed;
    struct output *next;
};

static struct zwlr_gamma_control_manager_v1 *manager;
static struct output *outputs;
static double mult[3];

static void control_gamma_size(void *data, struct zwlr_gamma_control_v1 *c,
                               uint32_t size) {
    (void)c;
    ((struct output *)data)->size = size;
}

static void control_failed(void *data, struct zwlr_gamma_control_v1 *c) {
    (void)c;
    ((struct output *)data)->failed = 1;
    fprintf(stderr, "gamma control failed (another client active?)\n");
}

static const struct zwlr_gamma_control_v1_listener control_listener = {
    .gamma_size = control_gamma_size,
    .failed = control_failed,
};

static void registry_global(void *data, struct wl_registry *reg, uint32_t name,
                            const char *iface, uint32_t ver) {
    (void)data; (void)ver;
    if (strcmp(iface, wl_output_interface.name) == 0) {
        struct output *o = calloc(1, sizeof *o);
        o->wl_output = wl_registry_bind(reg, name, &wl_output_interface, 1);
        o->next = outputs;
        outputs = o;
    } else if (strcmp(iface, zwlr_gamma_control_manager_v1_interface.name) == 0) {
        manager = wl_registry_bind(reg, name,
                                   &zwlr_gamma_control_manager_v1_interface, 1);
    }
}

static void registry_global_remove(void *d, struct wl_registry *r, uint32_t n) {
    (void)d; (void)r; (void)n;
}

static const struct wl_registry_listener registry_listener = {
    .global = registry_global,
    .global_remove = registry_global_remove,
};

static int set_ramps(struct output *o) {
    size_t n = o->size;
    size_t bytes = n * 3 * sizeof(uint16_t);
    int fd = memfd_create("gamma-ramp", 0);
    if (fd < 0) return -1;
    if (ftruncate(fd, bytes) < 0) { close(fd); return -1; }
    uint16_t *table = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (table == MAP_FAILED) { close(fd); return -1; }
    for (int c = 0; c < 3; c++) {
        for (size_t i = 0; i < n; i++) {
            double v = (double)i / (double)(n - 1) * mult[c];
            if (v > 1.0) v = 1.0;
            table[c * n + i] = (uint16_t)(v * 65535.0 + 0.5);
        }
    }
    munmap(table, bytes);
    zwlr_gamma_control_v1_set_gamma(o->control, fd);
    close(fd);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: gamma-hold <r> <g> <b>\n");
        return 1;
    }
    for (int i = 0; i < 3; i++) mult[i] = atof(argv[i + 1]);

    struct wl_display *display = wl_display_connect(NULL);
    if (!display) { fprintf(stderr, "no wayland display\n"); return 1; }
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    wl_display_roundtrip(display);
    if (!manager) { fprintf(stderr, "no zwlr_gamma_control_manager_v1\n"); return 1; }

    for (struct output *o = outputs; o; o = o->next) {
        o->control = zwlr_gamma_control_manager_v1_get_gamma_control(
            manager, o->wl_output);
        zwlr_gamma_control_v1_add_listener(o->control, &control_listener, o);
    }
    wl_display_roundtrip(display);

    int applied = 0;
    for (struct output *o = outputs; o; o = o->next) {
        if (o->failed || o->size == 0) continue;
        if (set_ramps(o) == 0) applied++;
    }
    if (!applied) { fprintf(stderr, "no output accepted ramps\n"); return 1; }
    wl_display_flush(display);
    fprintf(stderr, "gamma-hold: %.4f %.4f %.4f on %d output(s)\n",
            mult[0], mult[1], mult[2], applied);

    while (wl_display_dispatch(display) != -1) { }
    return 0;
}
