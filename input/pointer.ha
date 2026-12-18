use display;
use encoding::utf8;
use pty;
use render;
use rt;
use terminal;
use types::c;

@symbol("way_cursor") fn cursor(name: *const c::char) void;
@symbol("way_move") fn move(serial: u32) void;
@symbol("way_resize") fn resize(serial: u32, edge: uint) void;
@symbol("way_max") fn maximize(on: int) void;
@symbol("way_min") fn minimize() void;

let px: int = 0;
let py: int = 0;
let lastx: int = 0;
let lasty: int = 0;
let click: u32 = 0;
let control: int = 0;
let region: int = -1;

// 1..10 are xdg_toplevel.resize_edge values; 11..13 are controls.
fn hit(x: int, y: int) int = {
	const py = y * display::scale;
	const top = display::inset();
	if (render::statusheight > 0 && py >= top &&
			(py < top + render::barpad ||
			py >= display::h - render::statusheight + render::barpad) &&
			(!display::csd || display::maximized ||
			(x >= 4 && x < display::w / display::scale - 4 && y < display::h / display::scale - 4)))
		return 15;
	if (!display::csd) return 0;
	const w = display::w / display::scale, h = display::h / display::scale;
	if (!display::maximized) {
		const a = if (x < 4) 4 else if (x >= w - 4) 8 else 0;
		const b = if (y < 4) 1 else if (y >= h - 4) 2 else 0;
		if (a + b != 0) return a + b;
	};
	if (y >= display::bar) return 0;
	if (x >= w - 3 * display::button && x < w)
		return 13 - (w - 1 - x) / display::button;
	return 14;
};

fn highlight(n: int) void = {
	region = n;
	if (display::hover == n) return;
	display::hover = n;
	display::repaintbar();
	redraw = true;
};

export @symbol("hop_leave") fn leavepointer() void = {
	control = 0;
	highlight(-1);
};

fn togglemax() void = {
	if (display::maximized) maximize(0)
	else if (display::canmax) maximize(1);
};

@symbol("way_copy") fn publish() void;
@symbol("way_paste") fn receive(fd: int) void;

let anchor: int = 0;
let pos: int = 0;
let dragging: bool = false;
let pressed: int = 3;
let clip: []u8 = [];
let outgoing: []u8 = [];
let incoming: []u8 = [];
let sent: size = 0;
export let reader: int = -1;
export let writer: int = -1;

fn browse(delta: int) void = {
	const s = screen as *terminal::screen;
	terminal::browse(s, delta);
	render::first = -1;
	render::last = -1;
	dragging = false;
	terminal::invalidate(s);
	redraw = true;
};

export @symbol("hop_scroll") fn scroll(value: int) void = {
	if (screen == null || value == 0 || region > 0 || searching != 0 || confirm) return;
	const s = screen as *terminal::screen;
	if (mode != 0) {
		navigate(s, if (value < 0) 0xff52 else 0xff54);
		return;
	};
	if (s.mouse != 0 && !shift) {
		report(if (value < 0) 64 else 65, false);
	} else browse(if (value < 0) 3 else -3);
};

fn report(button: int, release: bool) void = {
	const s = screen as *terminal::screen;
	let buf: [64]u8 = [0...];
	let code = button;
	if (ctrl) code |= 16;
	if (alt) code |= 8;
	const bytes = terminal::report(s, buf, code, pos % s.w: int, pos / s.w: int, release);
	pty::enqueue(child as *pty::child, bytes);
};

fn coord(pixel: int, unit: int, n: size) int = {
	const x = (pixel * display::scale - render::pad) / unit;
	return if (x < 0) 0 else if (x >= n: int) n: int - 1 else x;
};

export @symbol("hop_motion") fn motion(x: int, y: int) void = {
	px = x;
	py = y;
	const n = hit(x, y);
	if (n != region) {
		highlight(n);
		cursor(switch (n) {
		case 0 => yield c::nulstr("xterm\0");
		case 1, 2 => yield c::nulstr("ns-resize\0");
		case 4, 8 => yield c::nulstr("ew-resize\0");
		case 5, 10 => yield c::nulstr("nwse-resize\0");
		case 6, 9 => yield c::nulstr("nesw-resize\0");
		case => yield c::nulstr("left_ptr\0");
		});
	};
	if (n != 0 && !dragging && pressed == 3) return;
	if (screen == null || mode != 0) return;
	const s = screen as *terminal::screen;
	const old = pos;
	if (render::split && !dragging && pressed == 3) {
		const v = if (render::below) y * display::scale - display::inset() - render::barpad else x * display::scale;
		if ((v >= render::divider) != render::second) return;
	};
	pos = coord(y - (display::inset() + render::barpad + render::oy) / display::scale, render::ch, s.h) * s.w: int + coord(x - render::ox / display::scale, render::cw, s.w);
	if (old == pos) return;
	if (dragging) selectrange()
	else if (!shift && (s.mouse == 1003 || (s.mouse == 1002 && pressed != 3)))
		report(pressed | 32, false);
};

fn selectrange() void = {
	render::first = if (pos < anchor) pos else anchor;
	render::last = if (pos < anchor) anchor else pos;
	terminal::invalidate(screen as *terminal::screen);
	redraw = true;
};

export @symbol("hop_button") fn button(code: u32, down: u32, serial: u32, t: u32) void = {
	if (screen == null) return;
	const n = hit(px, py);
	if (code == 272 && down == 0 && control != 0) {
		const old = control;
		control = 0;
		if (old != n) return;
		switch (n) {
		case 11 => if (display::canmin) minimize();
		case 12 => togglemax();
		case 13 => display::shutdown();
		case => void;
		};
		return;
	};
	if (n != 0 && !dragging && pressed == 3) {
		if (code != 272 || down == 0) return;
		control = n;
		if (n < 11) resize(serial, n: uint)
		else if (n == 14) {
			if (click != 0 && t - click <= 400 && px - lastx <= 5 &&
					lastx - px <= 5 && py - lasty <= 5 && lasty - py <= 5) {
				click = 0;
				togglemax();
			} else {
				click = t;
				lastx = px;
				lasty = py;
				move(serial);
			};
		};
		return;
	};
	if (mode != 0 || searching != 0 || confirm) return;
	const s = screen as *terminal::screen;
	if (render::split && down != 0 && code == 272) {
		const value = if (render::below) py * display::scale - display::inset() - render::barpad else px * display::scale;
		if ((value >= render::divider) != render::second) {
			action = 12;
			return;
		};
	};
	if (s.mouse != 0 && !dragging && (!shift || pressed != 3)) {
		const b = switch (code) {
		case 272 => yield 0;
		case 273 => yield 2;
		case 274 => yield 1;
		case => return;
		};
		pressed = if (down != 0) b else 3;
		report(b, down == 0);
		return;
	};
	if (code != 272) return;
	dragging = down != 0;
	if (dragging) {
		anchor = pos;
		selectrange();
	};
};

fn copy() void = {
	if (render::first < 0) return;
	const s = screen as *terminal::screen;
	clip = clip[..0];
	for (let i = render::first: size; i <= render::last: size && i < s.w * s.h; i += 1) {
		const line = terminal::row(s, i / s.w);
		const x = i % s.w;
		if (x == 0 && i != render::first: size && !joined(terminal::row(s, i / s.w - 1))) {
			for (len(clip) > 0 && clip[len(clip) - 1] == 32)
				clip = clip[..len(clip) - 1];
			append(clip, 10)!;
		};
		if (x >= len(line) || line[x].ch == '\0') continue;
		append(clip, utf8::encoderune(line[x].ch)...)!;
		if (line[x].mark != '\0') append(clip, utf8::encoderune(line[x].mark)...)!;
	};
	publish();
};

fn finish(fd: *int) void = {
	if (*fd >= 0) rt::close(*fd)!;
	*fd = -1;
};

export @symbol("hop_send") fn transmit(fd: int) void = {
	finish(&writer);
	writer = fd;
	if (rt::fcntl(fd, rt::F_SETFL, rt::O_NONBLOCK) is rt::errno) {
		finish(&writer);
		return;
	};
	sent = 0;
	outgoing = outgoing[..0];
	append(outgoing, clip...)!;
	writeclip();
};

export fn writeclip() void = {
	for (sent < len(outgoing)) {
		match (rt::write(writer, &outgoing[sent], len(outgoing) - sent)) {
		case let n: size => if (n == 0) break else sent += n;
		case let e: rt::errno =>
			if (e == rt::EINTR) continue;
			if (e == rt::EAGAIN) return;
			break;
		};
	};
	finish(&writer);
};

fn paste() void = {
	if (reader >= 0) return;
	let fds = [-1, -1];
	if (rt::pipe2(&fds, rt::O_CLOEXEC) is rt::errno) return;
	reader = fds[0];
	defer rt::close(fds[1])!;
	rt::fcntl(reader, rt::F_SETFL, rt::O_NONBLOCK)!;
	receive(fds[1]);
	incoming = incoming[..0];
};

export fn readclip() void = {
	let buf: [8192]u8 = [0...];
	for (true) {
		const n = pty::read(reader, buf);
		if (n == 0) return;
		if (n < 0) break;
		if (len(incoming) + n: size > 1048576) {
			finish(&reader);
			return;
		};
		for (let b .. buf[..n]) {
			if (b == 27 || b == 0) continue;
			append(incoming, if (b == 10) 13u8 else b)!;
		};
	};
	finish(&reader);
	const p = child as *pty::child;
	if (len(incoming) == 0 || len(p.queue) + len(incoming) + 12 > 4194304) return;
	const s = screen as *terminal::screen;
	browse(-100000);
	if (s.paste) send("\x1b[200~");
	s.ready = false;
	pty::enqueue(p, incoming);
	if (s.paste) send("\x1b[201~");
};

fn cleanup() void = {
	finish(&reader);
	finish(&writer);
	free(clip);
	free(incoming);
	free(outgoing);
};
