// Generated Wayland requests are static inline; keep listener ABI here.
#include <errno.h>
#include <string.h>
#include <wayland-client.h>
#include "xdg-shell.h"
#include "decoration.h"
#include "layer.h"
static struct zwlr_layer_shell_v1 *layers;
static struct zwlr_layer_surface_v1 *panel;
extern void hop_monitor(unsigned, int);
extern int hop_dropdown_height(void);

static struct wl_display *display;
static struct wl_registry *registry;
static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct wl_surface *surface;
static struct xdg_wm_base *wm;
static struct xdg_surface *xdg;
static struct xdg_toplevel *top;
static struct zxdg_decoration_manager_v1 *decor_manager;
static struct zxdg_toplevel_decoration_v1 *decor;
static struct wl_callback *frame;

extern void hop_configure(int, int, unsigned, unsigned, unsigned);
extern void hop_close(void);
extern void hop_ready(void);
extern void hop_release(void *);
extern void hop_scale(int);
extern void hop_output(unsigned, int, int);
#include "input.h"

// Older compositors send wl_output.scale instead of preferred_buffer_scale.
static struct monitor {
	struct wl_output *output;
	uint32_t id;
} monitors[32];
static void geometry(void *d, struct wl_output *o, int x, int y, int w, int h,
                     int sp, const char *make, const char *model, int t) {}
static void mode(void *d, struct wl_output *o, uint32_t f, int w, int h, int r) {
	if (f & WL_OUTPUT_MODE_CURRENT) hop_monitor((struct monitor *)d - monitors, h);
}
static void complete(void *d, struct wl_output *o) {}
static void factor(void *d, struct wl_output *o, int n) {
	hop_output((struct monitor *)d - monitors, n, -1);
}
static const struct wl_output_listener outputs = {geometry, mode, complete, factor};
static void global(void *d, struct wl_registry *r, uint32_t id,
                   const char *name, uint32_t v) {
#define BIND(var, iface, ver) \
	if (!var && !strcmp(name, #iface) && v >= ver) \
		var = wl_registry_bind(r, id, &iface##_interface, ver)
	BIND(compositor, wl_compositor, 6);
	BIND(compositor, wl_compositor, 4);
	BIND(shm, wl_shm, 1);
	BIND(wm, xdg_wm_base, 5);
	BIND(wm, xdg_wm_base, 1);
	BIND(decor_manager, zxdg_decoration_manager_v1, 1);
	BIND(layers, zwlr_layer_shell_v1, 4);
	BIND(seat, wl_seat, 4);
	BIND(manager, wl_data_device_manager, 1);
	if (v >= 2 && !strcmp(name, "wl_output")) {
		for (unsigned i = 0; i < 32; ++i) {
			struct monitor *m = &monitors[i];
			if (m->output) continue;
			m->id = id;
			m->output = wl_registry_bind(r, id, &wl_output_interface, 2);
			wl_output_add_listener(m->output, &outputs, m);
			break;
		}
	}
}
static void removed(void *d, struct wl_registry *r, uint32_t id) {
	for (unsigned i = 0; i < 32; ++i) {
		struct monitor *m = &monitors[i];
		if (!m->output || m->id != id) continue;
		hop_output(i, 1, 0);
		wl_output_destroy(m->output);
		m->output = NULL;
	}
}
static void ping(void *d, struct xdg_wm_base *w, uint32_t s) {
	xdg_wm_base_pong(w, s);
}
static int width, height;
static unsigned state_bits, capabilities = ~0u, decoration_mode;
static unsigned bits(struct wl_array *values) {
	unsigned mask = 0;
	uint32_t *value;
	wl_array_for_each(value, values)
		if (*value < 32) mask |= 1u << *value;
	return mask;
}
static void bounds(void *d, struct xdg_toplevel *t, int32_t w, int32_t h) {}
static void wm_caps(void *d, struct xdg_toplevel *t, struct wl_array *values) {
	capabilities = bits(values);
}
static void decoration_configure(void *d, struct zxdg_toplevel_decoration_v1 *obj,
                                 uint32_t mode) { decoration_mode = mode; }
static const struct zxdg_toplevel_decoration_v1_listener modes = {decoration_configure};
static void configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h,
                      struct wl_array *states) {
	width = w;
	height = h;
	state_bits = bits(states);
}
static void ack(void *d, struct xdg_surface *x, uint32_t s) {
	xdg_surface_ack_configure(x, s);
	hop_configure(width, height, state_bits, capabilities, decoration_mode);
	width = height = 0;
}
static void closed(void *d, struct xdg_toplevel *t) { hop_close(); }
static const struct wl_registry_listener globals = {global, removed};
static const struct xdg_wm_base_listener pings = {ping};
static const struct xdg_surface_listener configs = {ack};
static const struct xdg_toplevel_listener tops = {configure, closed, bounds, wm_caps};
static void output_enter(void *d, struct wl_surface *s, struct wl_output *o) {
	if (o) hop_output((struct monitor *)wl_output_get_user_data(o) - monitors, 0, 1);
}
static void output_leave(void *d, struct wl_surface *s, struct wl_output *o) {
	if (o) hop_output((struct monitor *)wl_output_get_user_data(o) - monitors, 0, 0);
}
static void scale(void *d, struct wl_surface *s, int n) { hop_scale(n); }
static void transform(void *d, struct wl_surface *s, uint32_t t) {}
static const struct wl_surface_listener surfaces = {output_enter, output_leave, scale, transform};

void way_mode(unsigned mode) {
	if (decor) zxdg_toplevel_decoration_v1_set_mode(decor, mode);
}
static void panel_config(void *d, struct zwlr_layer_surface_v1 *p, uint32_t s, uint32_t w, uint32_t h) {
	zwlr_layer_surface_v1_ack_configure(p, s);
	hop_configure(w, h, 0, 0, 2);
}
static void panel_closed(void *d, struct zwlr_layer_surface_v1 *p) { hop_close(); }
static const struct zwlr_layer_surface_v1_listener panel_events = {panel_config, panel_closed};
static void panel_setup(void) {
	zwlr_layer_surface_v1_set_size(panel, 0, hop_dropdown_height());
	zwlr_layer_surface_v1_set_anchor(panel, ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP |
		ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT | ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT);
	zwlr_layer_surface_v1_set_keyboard_interactivity(panel, ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_ON_DEMAND);
}
static void make_role(unsigned mode, const char *title, int dropdown);
void way_toggle(int hide, unsigned mode) {
	if (frame) { wl_callback_destroy(frame); frame = NULL; }
	if (hide) wl_surface_attach(surface, NULL, 0, 0);
	else {
		if (decor) { zxdg_toplevel_decoration_v1_destroy(decor); decor = NULL; }
		if (panel) zwlr_layer_surface_v1_destroy(panel);
		if (top) xdg_toplevel_destroy(top);
		if (xdg) xdg_surface_destroy(xdg);
		wl_surface_destroy(surface);
		make_role(mode, "hop", 1);
	}
	wl_surface_commit(surface);
}
int way_open(unsigned mode, const char *title, int dropdown) {
	display = wl_display_connect(NULL);
	if (!display) return -1;
	registry = wl_display_get_registry(display);
	wl_registry_add_listener(registry, &globals, NULL);
	if (wl_display_roundtrip(display) < 0 || !wm || !compositor || !shm) return -1;
	xdg_wm_base_add_listener(wm, &pings, NULL);
	if (dropdown && wl_display_roundtrip(display) < 0) return -1;
	make_role(mode, title, dropdown);
	input_open();
	wl_surface_commit(surface);
	return wl_display_get_fd(display);
}
static void make_role(unsigned mode, const char *title, int dropdown) {
	surface = wl_compositor_create_surface(compositor);
	wl_surface_add_listener(surface, &surfaces, NULL);
	if (dropdown && layers) {
		panel = zwlr_layer_shell_v1_get_layer_surface(layers, surface, monitors[0].output,
			ZWLR_LAYER_SHELL_V1_LAYER_TOP, "hop-dropdown");
		zwlr_layer_surface_v1_add_listener(panel, &panel_events, NULL);
		panel_setup();
		return;
	}
	xdg = xdg_wm_base_get_xdg_surface(wm, surface);
	xdg_surface_add_listener(xdg, &configs, NULL);
	top = xdg_surface_get_toplevel(xdg);
	xdg_toplevel_add_listener(top, &tops, NULL);
	xdg_toplevel_set_app_id(top, dropdown ? "hop-dropdown" : "hop");
	xdg_toplevel_set_title(top, title);
	xdg_toplevel_set_min_size(top, 144, 64);
	if (decor_manager) {
		decor = zxdg_decoration_manager_v1_get_toplevel_decoration(decor_manager, top);
		zxdg_toplevel_decoration_v1_add_listener(decor, &modes, NULL);
		way_mode(mode);
	}
}
void way_title(const char *s) { if (top) xdg_toplevel_set_title(top, s); }
int way_flush(void) {
	if (wl_display_flush(display) >= 0) return 0;
	return errno == EAGAIN ? 1 : -1;
}
int way_dispatch(void) { return wl_display_dispatch(display); }
static void released(void *d, struct wl_buffer *b) { hop_release(d); }
static const struct wl_buffer_listener buffers = {released};
struct wl_buffer *way_buffer(void *data, int fd, int w, int h) {
	struct wl_shm_pool *p = wl_shm_create_pool(shm, fd, w*h*4);
	struct wl_buffer *b = wl_shm_pool_create_buffer(p, 0, w, h, w*4,
	                                                WL_SHM_FORMAT_ARGB8888);
	wl_shm_pool_destroy(p);
	wl_buffer_add_listener(b, &buffers, data);
	return b;
}
void way_drop(struct wl_buffer *b) { wl_buffer_destroy(b); }
static void done(void *d, struct wl_callback *cb, uint32_t t) {
	wl_callback_destroy(cb);
	frame = NULL;
	hop_ready();
}
static const struct wl_callback_listener frames = {done};
void way_damage(int y, int h) { wl_surface_damage_buffer(surface, 0, y, INT32_MAX, h); }
void way_commit(struct wl_buffer *b, int scale) {
	wl_surface_set_buffer_scale(surface, scale);
	wl_surface_attach(surface, b, 0, 0);
	frame = wl_surface_frame(surface);
	wl_callback_add_listener(frame, &frames, NULL);
	wl_surface_commit(surface);
}
void way_close(void) {
	input_close();
	if (frame) wl_callback_destroy(frame);
	if (decor) zxdg_toplevel_decoration_v1_destroy(decor);
	if (decor_manager) zxdg_decoration_manager_v1_destroy(decor_manager);
	if (panel) zwlr_layer_surface_v1_destroy(panel);
	if (layers) zwlr_layer_shell_v1_destroy(layers);
	if (top) xdg_toplevel_destroy(top);
	if (xdg) xdg_surface_destroy(xdg);
	wl_surface_destroy(surface);
	for (unsigned i = 0; i < 32; ++i)
		if (monitors[i].output) wl_output_destroy(monitors[i].output);
	xdg_wm_base_destroy(wm);
	wl_shm_destroy(shm);
	wl_compositor_destroy(compositor);
	wl_registry_destroy(registry);
	wl_display_disconnect(display);
}
