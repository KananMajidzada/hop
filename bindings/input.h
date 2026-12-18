#include <wayland-cursor.h>
#include <unistd.h>

static struct wl_seat *seat;
static struct wl_keyboard *keyboard;
static struct wl_pointer *pointer;
static struct wl_cursor_theme *theme;
static struct wl_surface *cursor;
static struct wl_data_device_manager *manager;
static struct wl_data_device *device;
static struct wl_data_offer *offer, *pending_offer;
static struct wl_data_source *source;
static const char *mime, *pending_mime;
static uint32_t serial;

extern void hop_keymap(unsigned, int, unsigned);
extern void hop_key(unsigned, unsigned);
extern void hop_mods(unsigned, unsigned, unsigned, unsigned);
extern void hop_repeat(int, int);
extern void hop_focus(int);
extern void hop_motion(int, int);
extern void hop_button(unsigned, unsigned, unsigned, unsigned);
extern void hop_leave(void);
extern void hop_scroll(int);
extern void hop_send(int);

#define KEY void *d, struct wl_keyboard *k
static void keymap(KEY, uint32_t fmt, int fd, uint32_t n) { hop_keymap(fmt, fd, n); }
static void enter(KEY, uint32_t s, struct wl_surface *w, struct wl_array *keys) {
	serial = s;
	hop_focus(1);
}
static void leave(KEY, uint32_t s, struct wl_surface *w) { hop_focus(0); }
static void key(KEY, uint32_t s, uint32_t t, uint32_t code, uint32_t state) {
	serial = s;
	hop_key(code + 8, state);
}
static void mods(KEY, uint32_t s, uint32_t a, uint32_t b, uint32_t c, uint32_t group) {
	hop_mods(a, b, c, group);
}
static void repeat(KEY, int rate, int delay) { hop_repeat(rate, delay); }
static const struct wl_keyboard_listener keys = {keymap, enter, leave, key, mods, repeat};

#define PTR void *d, struct wl_pointer *p
static uint32_t enter_serial;
void way_cursor(const char *name) {
	if (!pointer) return;
	if (!theme) theme = wl_cursor_theme_load(NULL, 24, shm);
	struct wl_cursor *c = theme ? wl_cursor_theme_get_cursor(theme, name) : NULL;
	if (!c) return;
	if (!cursor) cursor = wl_compositor_create_surface(compositor);
	struct wl_cursor_image *img = c->images[0];
	wl_pointer_set_cursor(pointer, enter_serial, cursor, img->hotspot_x, img->hotspot_y);
	wl_surface_attach(cursor, wl_cursor_image_get_buffer(img), 0, 0);
	wl_surface_damage(cursor, 0, 0, img->width, img->height);
	wl_surface_commit(cursor);
}
static void ptr_enter(PTR, uint32_t s, struct wl_surface *w, wl_fixed_t x, wl_fixed_t y) {
	enter_serial = s;
	hop_motion(wl_fixed_to_int(x), wl_fixed_to_int(y));
}
static void ptr_leave(PTR, uint32_t s, struct wl_surface *w) { hop_leave(); }
static void motion(PTR, uint32_t t, wl_fixed_t x, wl_fixed_t y) {
	hop_motion(wl_fixed_to_int(x), wl_fixed_to_int(y));
}
static void button(PTR, uint32_t s, uint32_t t, uint32_t b, uint32_t state) {
	serial = s;
	hop_button(b, state, s, t);
}
static void axis(PTR, uint32_t t, uint32_t a, wl_fixed_t value) {
	if (!a) hop_scroll(value);
}
static const struct wl_pointer_listener mouse = {ptr_enter, ptr_leave, motion, button, axis};
static void caps(void *d, struct wl_seat *s, uint32_t c) {
	if ((c & WL_SEAT_CAPABILITY_KEYBOARD) && !keyboard) {
		keyboard = wl_seat_get_keyboard(s);
		wl_keyboard_add_listener(keyboard, &keys, NULL);
	} else if (!(c & WL_SEAT_CAPABILITY_KEYBOARD) && keyboard) {
		wl_keyboard_release(keyboard);
		keyboard = NULL;
		hop_focus(0);
	}
	if ((c & WL_SEAT_CAPABILITY_POINTER) && !pointer) {
		pointer = wl_seat_get_pointer(s);
		wl_pointer_add_listener(pointer, &mouse, NULL);
	} else if (!(c & WL_SEAT_CAPABILITY_POINTER) && pointer) {
		wl_pointer_release(pointer);
		pointer = NULL;
	}
}
static void seat_name(void *d, struct wl_seat *s, const char *n) {}
static const struct wl_seat_listener seats = {caps, seat_name};
void way_full(int on) {
	if (on) xdg_toplevel_set_fullscreen(top, NULL);
	else xdg_toplevel_unset_fullscreen(top);
}
void way_max(int on) {
	if (on) xdg_toplevel_set_maximized(top);
	else xdg_toplevel_unset_maximized(top);
}
void way_min(void) { xdg_toplevel_set_minimized(top); }
void way_move(uint32_t s) { xdg_toplevel_move(top, seat, s); }
void way_resize(uint32_t s, uint32_t edges) { xdg_toplevel_resize(top, seat, s, edges); }

#define UTF8 "text/plain;charset=utf-8"
#define TEXT "text/plain"
#define DEV void *d, struct wl_data_device *dev
static void type(void *d, struct wl_data_offer *o, const char *t) {
	if (o != pending_offer) return;
	if (!strcmp(t, UTF8)) pending_mime = UTF8;
	else if (!pending_mime && !strcmp(t, TEXT)) pending_mime = TEXT;
}
static const struct wl_data_offer_listener types = {type};
static void offered(DEV, struct wl_data_offer *o) {
	if (pending_offer) wl_data_offer_destroy(pending_offer);
	pending_offer = o;
	pending_mime = NULL;
	wl_data_offer_add_listener(o, &types, NULL);
}
static void selected(DEV, struct wl_data_offer *o) {
	if (offer) wl_data_offer_destroy(offer);
	offer = o;
	mime = o ? pending_mime : NULL;
	if (o == pending_offer) pending_offer = NULL;
}
static void drag(DEV, uint32_t s, struct wl_surface *w, wl_fixed_t x, wl_fixed_t y,
                 struct wl_data_offer *o) {
	if (o) wl_data_offer_accept(o, s, NULL);
}
static void noop(DEV) {}
static void move(DEV, uint32_t t, wl_fixed_t x, wl_fixed_t y) {}
static const struct wl_data_device_listener devices = {offered, drag, noop, move, noop, selected};
static void target(void *d, struct wl_data_source *src, const char *t) {}
static void send_data(void *d, struct wl_data_source *src, const char *t, int fd) {
	if (!strcmp(t, UTF8) || !strcmp(t, TEXT)) hop_send(fd);
	else close(fd);
}
static void cancel(void *d, struct wl_data_source *src) {
	wl_data_source_destroy(src);
	if (src == source) source = NULL;
}
static const struct wl_data_source_listener sources = {target, send_data, cancel};
void way_copy(void) {
	if (!device) return;
	if (source) wl_data_source_destroy(source);
	source = wl_data_device_manager_create_data_source(manager);
	wl_data_source_add_listener(source, &sources, NULL);
	wl_data_source_offer(source, UTF8);
	wl_data_source_offer(source, TEXT);
	wl_data_device_set_selection(device, source, serial);
}
void way_paste(int fd) {
	if (offer && mime) wl_data_offer_receive(offer, mime, fd);
}
static void input_open(void) {
	if (!seat) return;
	wl_seat_add_listener(seat, &seats, NULL);
	if (!manager) return;
	device = wl_data_device_manager_get_data_device(manager, seat);
	wl_data_device_add_listener(device, &devices, NULL);
}
static void input_close(void) {
	if (seat) caps(NULL, seat, 0);
	if (source) wl_data_source_destroy(source);
	if (offer) wl_data_offer_destroy(offer);
	if (pending_offer) wl_data_offer_destroy(pending_offer);
	if (device) wl_data_device_destroy(device);
	if (manager) wl_data_device_manager_destroy(manager);
	if (cursor) wl_surface_destroy(cursor);
	if (theme) wl_cursor_theme_destroy(theme);
	if (seat) wl_seat_destroy(seat);
}
