use config;
use display;
use fmt;
use pty;
use render;
use rt;
use strings;
use terminal;
use time;
use types::c;

@symbol("xkb_context_new") fn context(flags: int) nullable *opaque;
@symbol("xkb_keymap_new_from_buffer") fn keymap(ctx: *opaque, data: *opaque, n: size, form: int, flags: int) nullable *opaque;
@symbol("xkb_state_new") fn newstate(map: *opaque) nullable *opaque;
@symbol("xkb_context_unref") fn dropctx(ctx: *opaque) void;
@symbol("xkb_keymap_unref") fn dropmap(map: *opaque) void;
@symbol("xkb_state_unref") fn dropstate(state: *opaque) void;
@symbol("xkb_state_update_mask") fn update(state: *opaque, a: u32, b: u32, c: u32, d: u32, e: u32, f: u32) int;
@symbol("xkb_state_mod_name_is_active") fn active(state: *opaque, name: *const c::char, kind: int) int;
@symbol("xkb_state_key_get_one_sym") fn symbol(state: *opaque, key: u32) u32;
@symbol("xkb_state_key_get_utf8") fn text(state: *opaque, key: u32, buf: *u8, n: size) int;
@symbol("xkb_keymap_key_repeats") fn repeats(map: *opaque, key: u32) int;
@symbol("way_full") fn full(on: int) void;

let map: nullable *opaque = null;
let state: nullable *opaque = null;
let screen: nullable *terminal::screen = null;
let child: nullable *pty::child = null;
let shift: bool = false;
let ctrl: bool = false;
let alt: bool = false;
let held: u32 = 0;
let delay: i64 = 400000000;
let interval: i64 = 40000000;
let deadline: i64 = 0;
export let redraw: bool = false;
export let zoom: int = 0;
export let spawn: bool = false;
export let settings: nullable *config::settings = null;
export let reload: bool = false;
export let action: size = 0;
export let confirm: bool = false;
export let windowclose: bool = false;

export fn switchpane(s: *terminal::screen, p: *pty::child) void = {
	held = 0;
	dragging = false;
	pressed = 3;
	finish(&reader);
	cancelsearch();
	confirm = false;
	init(s, p);
	render::changed = true;
};

export fn init(s: *terminal::screen, p: *pty::child) void = {
	screen = s;
	child = p;
};

fn clear() void = {
	held = 0;
	if (state != null) dropstate(state as *opaque);
	if (map != null) dropmap(map as *opaque);
	map = null;
	state = null;
};

export fn close() void = {
	clear();
	screen = null;
	child = null;
	cleanup();
};

export @symbol("hop_keymap") fn keymap_event(form: u32, fd: int, n: u32) void = {
	defer rt::close(fd)!;
	if (form != 1 || n < 2 || n > 16777216) return;
	const ptr = rt::mmap(null, n: size, 1, 2, fd, 0)!;
	defer rt::munmap(ptr, n: size)!;
	clear();
	const ctx = context(0) as *opaque;
	defer dropctx(ctx);
	map = keymap(ctx, ptr, n: size - 1, 1, 0);
	if (map != null) state = newstate(map as *opaque);
};

export @symbol("hop_mods") fn modifiers(a: u32, b: u32, cval: u32, group: u32) void = {
	if (state == null) return;
	const st = state as *opaque;
	update(st, a, b, cval, 0, 0, group);
	shift = active(st, c::nulstr("Shift\0"), 8) > 0;
	ctrl = active(st, c::nulstr("Control\0"), 8) > 0;
	alt = active(st, c::nulstr("Mod1\0"), 8) > 0;
};

fn send(data: str) void = {
	pty::enqueue(child as *pty::child, strings::toutf8(data));
};

export @symbol("hop_focus") fn focus(on: int) void = {
	held = 0;
	if (screen == null) return;
	const s = screen as *terminal::screen;
	if (s.focus) send(if (on == 1) "\x1b[I" else "\x1b[O");
};

export @symbol("hop_repeat") fn repeatinfo(rate: int, ms: int) void = {
	interval = if (rate <= 0) 0 else 1000000000 / rate: i64;
	delay = ms: i64 * 1000000;
};

export fn now() i64 = {
	const t = time::now(time::clock::MONOTONIC);
	return t.sec * 1000000000 + t.nsec;
};

export fn timer() i64 = {
	if (held == 0) return -1;
	const t = now();
	if (t >= deadline) {
		press(held, true);
		deadline = t + interval;
	};
	return deadline - t;
};

export @symbol("hop_key") fn key(code: u32, down: u32) void = {
	if (state == null || screen == null) return;
	if (down == 0) {
		if (code == held) held = 0;
		return;
	};
	held = 0;
	press(code, false);
	if (interval > 0 && repeats(map as *opaque, code) != 0) {
		held = code;
		deadline = now() + delay;
	};
};

fn press(code: u32, repeated: bool) void = {
	const s = screen as *terminal::screen;
	const st = state as *opaque;
	const k = symbol(st, code);
	const cfg = settings as *config::settings;
	let chord = if (k >= 97 && k <= 122) k - 32 else k;
	if (ctrl) chord |= 0x10000;
	if (shift) chord |= 0x20000;
	if (alt) chord |= 0x40000;
	if (chord != 0 && chord == cfg.keys[1]) {
		if (!repeated) reload = true;
		return;
	};
	if (confirm) {
		if (k == 0xff0d || k == 0xff1b) {
			confirm = false;
			cancelsearch();
			if (k == 0xff0d) action = if (windowclose) 24 else 21;
			windowclose = false;
		};
		return;
	};
	if (searching != 0) {
		let data: [64]u8 = [0...];
		const n = text(st, code, &data[0], len(data));
		searchkey(s, k, if (n > 0 && n < 64) data[..n] else []);
		return;
	};
	if (mode != 0) {
		navigate(s, k);
		return;
	};
	for (let i = 0z; i < len(cfg.keys); i += 1) {
		if (chord == 0 || chord != cfg.keys[i]) continue;
		if (repeated) return;
		switch (i) {
		case 0 =>
			render::shown = !render::shown;
			render::changed = true;
			display::refresh();
			display::resized = true;
		case 2 =>
			render::marks = !render::marks;
			display::refresh();
			redraw = true;
		case 3, 4 => seekmark(s, i == 3);
		case 5, 6 =>
			searching = i;
			searchkey(s, 0, []);
		case 7 =>
			render::zen = !render::zen;
			render::changed = true;
			display::reload(if (render::zen) "none" else cfg.decorations, cfg.title);
		case 8, 9 => beginview(s, i);
		case 10, 11, 12, 13, 14, 15, 16, 17 => action = i;
		case 18 => copy();
		case 19 => paste();
		case => break;
		};
		return;
	};
	if (ctrl && alt && cfg.enabled[8] && render::split && k >= 0xff51 && k <= 0xff54) {
		action = if (k <= 0xff52) 22 else 23;
		return;
	};
	if (ctrl && shift && k == 78) {
		if (!repeated) spawn = true;
		return;
	};
	if (ctrl && (k == 43 || k == 61 || k == 45 || k == 48)) {
		zoom = if (k == 48) 100 else if (k == 45) -1 else 1;
		return;
	};
	if (k == 0xffc8) {
		if (!repeated && (display::fullscreen || display::canfull))
			full(if (display::fullscreen) 0 else 1);
		return;
	};
	if (shift && (k == 0xff55 || k == 0xff56)) {
		browse(if (k == 0xff55) s.h: int else -s.h: int);
		return;
	};
	let buf: [64]u8 = [0...];
	let seq = special(k, s.app, buf);
	if (seq == "") {
		const n = text(st, code, &buf[0], len(buf));
		if (n < 1 || n >= len(buf): int) return;
		seq = strings::fromutf8_unsafe(buf[..n]);
	};
	if (s.view > 0 || render::first >= 0) browse(-100000);
	// exec replaces a shell without changing its foreground PID.
	if (render::shown && !render::zen && (k == 0xff0d || k == 0xff8d))
		render::shellcheck = now() + 200000000;
	s.ready = false;
	if (alt && !strings::hasprefix(seq, "\x1b[")) send("\x1b");
	send(seq);
};

fn special(k: u32, app: bool, buf: []u8) str = {
	const suffix = switch (k) {
	case 0xff0d, 0xff8d => return "\r";
	case 0xff08 => return if (ctrl) "\b" else "\x7f";
	case 0xff09 => return "\t";
	case 0xfe20 => return "\x1b[Z";
	case 0xff1b => return "\x1b";
	case 0xff52 => yield "A";
	case 0xff54 => yield "B";
	case 0xff53 => yield "C";
	case 0xff51 => yield "D";
	case 0xff50 => yield "H";
	case 0xff57 => yield "F";
	case 0xffbe => yield "P";
	case 0xffbf => yield "Q";
	case 0xffc0 => yield "R";
	case 0xffc1 => yield "S";
	case 0xff63 => yield "2~";
	case 0xffff => yield "3~";
	case 0xff55 => yield "5~";
	case 0xff56 => yield "6~";
	case 0xffc2 => yield "15~";
	case 0xffc3 => yield "17~";
	case 0xffc4 => yield "18~";
	case 0xffc5 => yield "19~";
	case 0xffc6 => yield "20~";
	case 0xffc7 => yield "21~";
	case 0xffc8 => yield "23~";
	case 0xffc9 => yield "24~";
	case => return "";
	};
	let m = 1;
	if (shift) m += 1;
	if (alt) m += 2;
	if (ctrl) m += 4;
	if (len(suffix) > 1) {
		if (m == 1) return fmt::bsprintf(buf, "\x1b[{}", suffix)!;
		const num = strings::toutf8(suffix);
		return fmt::bsprintf(buf, "\x1b[{};{}~",
			strings::fromutf8_unsafe(num[..len(num) - 1]), m)!;
	};
	if (m > 1) return fmt::bsprintf(buf, "\x1b[1;{}{}", m, suffix)!;
	return fmt::bsprintf(buf, "\x1b{}{}", if (app || k >= 0xffbe) "O" else "[", suffix)!;
};
