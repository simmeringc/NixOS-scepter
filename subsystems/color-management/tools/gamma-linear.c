/* gamma-hold: hold per-channel gamma multipliers on every output.
 *
 *   gamma-hold <r> <g> <b> [NAME:r:g:b ...]
 *
 * The first triple is the default for every output; NAME:r:g:b overrides one
 * output by its connector name (DP-3, HDMI-A-2). Names come from wl_output
 * version 4 - on an older server no names exist and every output gets the
 * default, which degrades exactly the right way.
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
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
#include <wayland-client.h>
#include "wlr-gamma-control-unstable-v1-client-protocol.h"

struct override {
    char name[64];
    double m[3];
    struct override *next;
};

struct output {
    struct wl_output *wl_output;
    struct zwlr_gamma_control_v1 *control;
    char name[64];
    uint32_t size;
    int failed;
    int held;               /* ramps applied at least once */
    double held_m[3];       /* what was last applied, to skip no-op reapplies */
    struct output *next;
};

static struct zwlr_gamma_control_manager_v1 *manager;
static struct output *outputs;
static struct override *overrides;
static double mult[3];
static int applied;

static const double *resolve(const struct output *o) {
    for (const struct override *v = overrides; v; v = v->next)
        if (o->name[0] && strcmp(v->name, o->name) == 0)
            return v->m;
    return mult;
}


/* ---- ADDED: the panel's measured tone response (RESPONSE_KNOTS from the clamp patch),
   so the ramp can be built by scaling LINEAR LIGHT instead of the encoded code. ---- */
static const double KX[11] = {0.0,0.101960784,0.2,0.301960784,0.4,0.501960784,0.6,
                              0.701960784,0.8,0.901960784,1.0};
static const double KY[11] = {0.0,0.006987761,0.027170667,0.068063603,0.130404839,
                              0.219041342,0.326326581,0.464979875,0.619212816,
                              0.804614719,1.0};
static double panel_decode(double s) {
    if (s <= 0.0) return 0.0;
    if (s >= 1.0) return 1.0;
    double xs[10], ys[10], h[9], dl[9], m2[10];
    for (int i = 0; i < 10; i++) { xs[i] = log(KX[i+1]); ys[i] = log(KY[i+1]); }
    for (int i = 0; i < 9; i++) { h[i] = xs[i+1]-xs[i]; dl[i] = (ys[i+1]-ys[i])/h[i]; }
    m2[0] = dl[0]; m2[9] = dl[8];
    for (int i = 1; i < 9; i++) {
        if (dl[i-1]*dl[i] <= 0.0) m2[i] = 0.0;
        else { double w1 = 2*h[i]+h[i-1], w2 = h[i]+2*h[i-1];
               m2[i] = (w1+w2)/(w1/dl[i-1]+w2/dl[i]); }
    }
    double x = log(s);
    if (x <= xs[0]) return exp(ys[0] + m2[0]*(x-xs[0]));
    int lo = 0, hi = 9;
    while (hi-lo > 1) { int mid=(lo+hi)/2; if (xs[mid] <= x) lo=mid; else hi=mid; }
    double hs = xs[hi]-xs[lo], t = (x-xs[lo])/hs, t2 = t*t, t3 = t2*t;
    return exp((2*t3-3*t2+1)*ys[lo] + (t3-2*t2+t)*hs*m2[lo]
             + (-2*t3+3*t2)*ys[hi] + (t3-t2)*hs*m2[hi]);
}
static double panel_encode(double l) {
    if (l <= 0.0) return 0.0;
    if (l >= 1.0) return 1.0;
    double lo = 0.0, hi = 1.0;
    for (int i = 0; i < 40; i++) {
        double mid = 0.5*(lo+hi);
        if (panel_decode(mid) < l) lo = mid; else hi = mid;
    }
    return 0.5*(lo+hi);
}

static int set_ramps(struct output *o, const double *m) {
    size_t n = o->size;
    size_t bytes = n * 3 * sizeof(uint16_t);
    int fd = memfd_create("gamma-ramp", 0);
    if (fd < 0) return -1;
    if (ftruncate(fd, bytes) < 0) { close(fd); return -1; }
    uint16_t *table = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (table == MAP_FAILED) { close(fd); return -1; }
    for (int c = 0; c < 3; c++) {
        for (size_t i = 0; i < n; i++) {
            /* CHANGED: scale linear light, not the encoded code. m[c] is still the
               encoded multiplier, so white lands on exactly the same value it did
               before -- panel_decode(1.0)*panel_decode(m[c]) re-encodes to m[c]. */
            double e = (double)i / (double)(n - 1);
            double v = panel_encode(panel_decode(e) * panel_decode(m[c]));
            if (v > 1.0) v = 1.0;
            table[c * n + i] = (uint16_t)(v * 65535.0 + 0.5);
        }
    }
    munmap(table, bytes);
    zwlr_gamma_control_v1_set_gamma(o->control, fd);
    close(fd);
    return 0;
}

/* Apply whatever this output should hold, if it is ready and not already
 * holding exactly that. Called from the gamma_size event (initial and mode
 * changes - a resize needs a re-apply anyway) and from the name event (the
 * name can arrive after the size, and an override only resolves once the
 * name is known). */
static void try_apply(struct output *o) {
    if (o->size == 0 || o->failed)
        return;
    const double *m = resolve(o);
    if (o->held && memcmp(o->held_m, m, sizeof o->held_m) == 0)
        return;
    if (set_ramps(o, m) == 0) {
        memcpy(o->held_m, m, sizeof o->held_m);
        if (!o->held)
            applied++;
        o->held = 1;
        fprintf(stderr, "gamma-hold: %s <- %.4f %.4f %.4f (ramp %u)\n",
                o->name[0] ? o->name : "output", m[0], m[1], m[2], o->size);
    }
}

static void control_gamma_size(void *data, struct zwlr_gamma_control_v1 *c,
                               uint32_t size) {
    (void)c;
    struct output *o = data;
    o->size = size;
    o->held = 0; /* a new size means the old ramp is the wrong length */
    /* This handler, not main(), is where holding happens - that is what makes
     * hotplug work: an output that appears mid-session announces here long
     * after main()'s roundtrips. */
    try_apply(o);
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

static void out_name(void *data, struct wl_output *w, const char *name) {
    (void)w;
    struct output *o = data;
    snprintf(o->name, sizeof o->name, "%s", name);
    try_apply(o);
}

static void out_geometry(void *d, struct wl_output *w, int32_t x, int32_t y,
                         int32_t pw, int32_t ph, int32_t sp, const char *mk,
                         const char *md, int32_t tr) {
    (void)d; (void)w; (void)x; (void)y; (void)pw; (void)ph; (void)sp;
    (void)mk; (void)md; (void)tr;
}
static void out_mode(void *d, struct wl_output *w, uint32_t f, int32_t mw,
                     int32_t mh, int32_t r) {
    (void)d; (void)w; (void)f; (void)mw; (void)mh; (void)r;
}
static void out_done(void *d, struct wl_output *w) { (void)d; (void)w; }
static void out_scale(void *d, struct wl_output *w, int32_t s) {
    (void)d; (void)w; (void)s;
}
static void out_description(void *d, struct wl_output *w, const char *s) {
    (void)d; (void)w; (void)s;
}

static const struct wl_output_listener output_listener = {
    .geometry = out_geometry,
    .mode = out_mode,
    .done = out_done,
    .scale = out_scale,
    .name = out_name,
    .description = out_description,
};

static void setup_control(struct output *o) {
    o->control = zwlr_gamma_control_manager_v1_get_gamma_control(manager,
                                                                 o->wl_output);
    zwlr_gamma_control_v1_add_listener(o->control, &control_listener, o);
}

static void registry_global(void *data, struct wl_registry *reg, uint32_t name,
                            const char *iface, uint32_t ver) {
    (void)data;
    if (strcmp(iface, wl_output_interface.name) == 0) {
        struct output *o = calloc(1, sizeof *o);
        /* Version 4 carries the name event the overrides need; an older
         * server still works, nameless, on the default triple. */
        uint32_t v = ver < 4 ? ver : 4;
        o->wl_output = wl_registry_bind(reg, name, &wl_output_interface, v);
        if (v >= 4)
            wl_output_add_listener(o->wl_output, &output_listener, o);
        o->next = outputs;
        outputs = o;
        /* NULL during the first roundtrip when outputs announce before the
         * manager (main() sweeps those up); non-NULL forever after, so a
         * hotplugged output gets its control here, in the dispatch loop. */
        if (manager)
            setup_control(o);
    } else if (strcmp(iface, zwlr_gamma_control_manager_v1_interface.name) == 0) {
        manager = wl_registry_bind(reg, name,
                                   &zwlr_gamma_control_manager_v1_interface, 1);
    }
}

static void registry_global_remove(void *d, struct wl_registry *r, uint32_t n) {
    /* An unplugged output's entry goes stale in the list; its control fires no
     * further events and the few bytes leak until exit. Tracking registry names
     * to reap entries buys nothing for a process this small. */
    (void)d; (void)r; (void)n;
}

static const struct wl_registry_listener registry_listener = {
    .global = registry_global,
    .global_remove = registry_global_remove,
};

static int parse_triple(char *s, double *m, char sep) {
    char seps[2] = { sep, 0 };
    for (int i = 0; i < 3; i++) {
        char *tok = strtok(i == 0 ? s : NULL, seps);
        if (!tok) return -1;
        m[i] = atof(tok);
        if (m[i] < 0.0 || m[i] > 1.0) return -1;
    }
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 4) {
        fprintf(stderr, "usage: gamma-hold <r> <g> <b> [NAME:r:g:b ...]\n");
        return 1;
    }
    for (int i = 0; i < 3; i++) mult[i] = atof(argv[i + 1]);

    for (int i = 4; i < argc; i++) {
        struct override *v = calloc(1, sizeof *v);
        char *colon = strchr(argv[i], ':');
        if (!colon || (size_t)(colon - argv[i]) >= sizeof v->name ||
            parse_triple(colon + 1, v->m, ':') != 0) {
            fprintf(stderr, "gamma-hold: bad override '%s' (want NAME:r:g:b)\n",
                    argv[i]);
            return 1;
        }
        memcpy(v->name, argv[i], (size_t)(colon - argv[i]));
        v->next = overrides;
        overrides = v;
    }

    struct wl_display *display = wl_display_connect(NULL);
    if (!display) { fprintf(stderr, "no wayland display\n"); return 1; }
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    wl_display_roundtrip(display);
    if (!manager) { fprintf(stderr, "no zwlr_gamma_control_manager_v1\n"); return 1; }

    /* Outputs that announced before the manager did have no control yet. */
    for (struct output *o = outputs; o; o = o->next)
        if (!o->control)
            setup_control(o);
    wl_display_roundtrip(display);

    if (!applied) { fprintf(stderr, "no output accepted ramps\n"); return 1; }
    fprintf(stderr, "gamma-hold: default %.4f %.4f %.4f on %d output(s)\n",
            mult[0], mult[1], mult[2], applied);

    while (wl_display_dispatch(display) != -1) { }
    return 0;
}
