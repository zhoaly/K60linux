/* Minimal Wayland client: report xdg_toplevel configure size and output info. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"

static struct wl_display *display;
static struct wl_compositor *compositor;
static struct xdg_wm_base *wm_base;
static struct wl_surface *surface;
static struct xdg_toplevel *toplevel;
static int configured_w, configured_h, done;

static void wm_base_ping(void *d, struct xdg_wm_base *b, uint32_t serial) {
	xdg_wm_base_pong(b, serial);
}
static const struct xdg_wm_base_listener wm_base_listener = { .ping = wm_base_ping };

static void toplevel_configure(void *d, struct xdg_toplevel *t,
			       int32_t w, int32_t h, struct wl_array *states) {
	configured_w = w; configured_h = h;
	printf("toplevel configure: %dx%d states:", w, h);
	uint32_t *s;
	wl_array_for_each(s, states) printf(" %u", *s);
	printf("\n");
	fflush(stdout);
}
static void toplevel_close(void *d, struct xdg_toplevel *t) { done = 1; }
static const struct xdg_toplevel_listener toplevel_listener = {
	.configure = toplevel_configure, .close = toplevel_close,
};

static void surface_configure(void *d, struct xdg_surface *s, uint32_t serial) {
	xdg_surface_ack_configure(s, serial);
	if (!done) {
		/* commit an empty buffer-less surface once to complete the role */
		wl_surface_commit(surface);
		done = 2;
	}
}
static const struct xdg_surface_listener surface_listener = {
	.configure = surface_configure,
};

static void output_geometry(void *d, struct wl_output *o, int32_t x, int32_t y,
			    int32_t pw, int32_t ph, int32_t subpixel,
			    const char *make, const char *model, int32_t transform) {
	printf("output geometry: pos=%dx%d phys=%dx%dmm transform=%d\n", x, y, pw, ph, transform);
}
static void output_mode(void *d, struct wl_output *o, uint32_t flags,
			int32_t w, int32_t h, int32_t refresh) {
	printf("output mode: %dx%d@%d flags=%u\n", w, h, refresh, flags);
}
static void output_scale(void *d, struct wl_output *o, int32_t scale) {
	printf("output scale: %d\n", scale);
	fflush(stdout);
}
static void output_done(void *d, struct wl_output *o) {}
static const struct wl_output_listener output_listener = {
	.geometry = output_geometry, .mode = output_mode,
	.done = output_done, .scale = output_scale,
};

static void registry_global(void *d, struct wl_registry *r, uint32_t name,
			    const char *iface, uint32_t version) {
	if (!strcmp(iface, wl_compositor_interface.name)) {
		compositor = wl_registry_bind(r, name, &wl_compositor_interface, 4);
	} else if (!strcmp(iface, xdg_wm_base_interface.name)) {
		wm_base = wl_registry_bind(r, name, &xdg_wm_base_interface, 2);
		xdg_wm_base_add_listener(wm_base, &wm_base_listener, NULL);
	} else if (!strcmp(iface, wl_output_interface.name)) {
		struct wl_output *o = wl_registry_bind(r, name, &wl_output_interface, 3);
		wl_output_add_listener(o, &output_listener, NULL);
	}
}
static void registry_remove(void *d, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener registry_listener = {
	.global = registry_global, .global_remove = registry_remove,
};

int main(void) {
	display = wl_display_connect(NULL);
	if (!display) { fprintf(stderr, "no wayland display\n"); return 1; }
	struct wl_registry *registry = wl_display_get_registry(display);
	wl_registry_add_listener(registry, &registry_listener, NULL);
	wl_display_roundtrip(display);
	if (!compositor || !wm_base) { fprintf(stderr, "missing globals\n"); return 1; }

	surface = wl_compositor_create_surface(compositor);
	struct xdg_surface *xs = xdg_wm_base_get_xdg_surface(wm_base, surface);
	xdg_surface_add_listener(xs, &surface_listener, NULL);
	toplevel = xdg_surface_get_toplevel(xs);
	xdg_toplevel_add_listener(toplevel, &toplevel_listener, NULL);
	xdg_toplevel_set_title(toplevel, "geom-probe");
	xdg_toplevel_set_app_id(toplevel, "geom-probe");
	xdg_toplevel_set_maximized(toplevel);
	wl_surface_commit(surface);

	for (int i = 0; i < 50 && done < 2; i++)
		wl_display_dispatch(display);
	wl_display_roundtrip(display);
	printf("final configure: %dx%d\n", configured_w, configured_h);
	return 0;
}