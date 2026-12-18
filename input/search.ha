use config;
use display;
use fmt;
use os;
use path;
use pty;
use render;
use strings;
use terminal;

let searching: size = 0;
let query: [128]u8 = [0...];
let used: size = 0;
let index: size = 0;
let banner: [4400]u8 = [0...];

export fn configure(s: *terminal::screen, cfg: *config::settings) void = {
	terminal::limits(s, if (cfg.enabled[3]) cfg.jump: size else 0,
		if (cfg.enabled[4]) cfg.trail: size else 0, cfg.enabled[2]);
	confirm = false;
	cancelsearch();
};

fn seekmark(s: *terminal::screen, previous: bool) void = {
	const top = s.serial - s.view;
	let row = if (previous) s.serial - s.count else s.serial;
	for (let m .. s.marks) {
		if (previous && m.row >= row && m.row < top) row = m.row;
		if (!previous && m.row > top && m.row < row) row = m.row;
	};
	browse(top: int - row: int);
};

export fn cancelsearch() void = {
	searching = 0;
	used = 0;
	index = 0;
	query = [0...];
	banner = [0...];
	render::overlay = "";
	display::refresh();
	redraw = true;
};

// OSC alone cannot establish that an interactive shell owns the prompt.
fn prompt(s: *terminal::screen) bool = {
	const p = child as *pty::child;
	if (!s.ready || !s.paste || s.alt || pty::busy(p)) return false;
	let b: [96]u8 = [0...];
	const file = fmt::bsprintf(b, "/proc/{}/exe", p.pid: int)!;
	match (os::readlink(file)) {
	case let exe: str =>
		const name = path::basename(exe);
		return name == "bash" || name == "zsh" || name == "fish";
	case => return false;
	};
};

fn searchkey(s: *terminal::screen, k: u32, data: []u8) void = {
	switch (k) {
	case 0xff1b => cancelsearch(); return;
	case 0xff08 =>
		if (used > 0) {
			used -= 1;
			for (used > 0 && query[used] & 0xc0 == 0x80) used -= 1;
		};
		index = 0;
	case 0xff52 => index += 1;
	case 0xff54 => if (index > 0) index -= 1;
	case 0xff0d, 0xff8d => void;
	case =>
		if (len(data) > 0 && data[0] >= 32 && used + len(data) <= len(query)) {
			query[used..used + len(data)] = data;
			used += len(data);
			index = 0;
		};
	};
	const q = strings::fromutf8_unsafe(query[..used]);
	const list = if (searching == 5) s.dirs else s.commands;
	let found = "", n = 0z;
	for (let i = len(list); i > 0; i -= 1) {
		if (q != "" && !strings::contains(list[i - 1], q)) continue;
		found = list[i - 1];
		n += 1;
		if (index < n) break;
	};
	if (index >= n) index = if (n == 0) 0 else n - 1;
	if (k == 0xff0d || k == 0xff8d) {
		if (found != "") {
			if (prompt(s) && (searching == 6 || !strings::contains(found, '\'', '\\'))) {
				send("\x1b[200~");
				if (searching == 5) send("cd -- '");
				send(found);
				if (searching == 5) send("'");
				send("\x1b[201~");
				s.ready = false;
			} else {
				clip = clip[..0];
				append(clip, strings::toutf8(found)...)!;
				publish();
			};
		};
		cancelsearch();
		return;
	};
	render::overlay = fmt::bsprintf(banner, "{}: {}  > {}", if (searching == 5) "Jump" else "Trail", q, found)!;
	redraw = true;
};
