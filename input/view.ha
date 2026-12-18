use encoding::utf8;
use render;
use terminal;

export let mode: size = 0;
let saved: size = 0;
let live: bool = false;
let point: size = 0;
let start: size = 0;
let anchored: bool = false;

// Logical row IDs keep anchors stable while the PTY keeps producing output.
def stride: size = 1024;

fn joined(line: []terminal::cell) bool =
	len(line) != 0 && line[len(line) - 1].flags & terminal::wrapped != 0;

fn beginview(s: *terminal::screen, kind: size) void = {
	if (s.alt) return;
	mode = kind;
	live = s.view == 0;
	saved = s.serial - s.view;
	point = (saved + s.cur.y) * stride + s.cur.x;
	anchored = false;
	dragging = false;
	if (kind == 9) terminal::browse(s, s.h: int / 2);
	syncview(s);
};

export fn endview(s: *terminal::screen) void = {
	if (mode == 0) return;
	mode = 0;
	s.view = if (live || s.alt || saved > s.serial) 0
		else if (saved < s.serial - s.count) s.count else s.serial - saved;
	browse(0);
};

fn visiblepos(s: *terminal::screen, p: size) int = {
	const top = s.serial - s.view;
	if (p / stride < top) return 0;
	if (p / stride >= top + s.h) return (s.h * s.w): int - 1;
	return ((p / stride - top) * s.w + p % stride): int;
};

export fn syncview(s: *terminal::screen) void = {
	if (mode == 0) return;
	if (s.alt || point / stride < s.serial - s.count ||
			(anchored && start / stride < s.serial - s.count)) {
		endview(s);
		return;
	};
	if (mode == 8) {
		let row = point / stride, x = point % stride;
		if (row >= s.serial + s.h) row = s.serial + s.h - 1;
		if (x >= s.w) x = s.w - 1;
		if (row < s.serial - s.view) s.view = s.serial - row;
		if (row >= s.serial - s.view + s.h) s.view = s.serial + s.h - 1 - row;
		const line = terminal::row(s, row + s.view - s.serial);
		if (x > 0 && x < len(line) && line[x].ch == '\0') x -= 1;
		point = row * stride + x;
		pos = visiblepos(s, point);
		anchor = if (anchored) visiblepos(s, start) else pos;
		selectrange();
	} else browse(0);
};

fn copyview(s: *terminal::screen) void = {
	const a = if (anchored && start < point) start else point;
	const b = if (anchored && start > point) start else point;
	const old = s.view;
	defer s.view = old;
	clip = clip[..0];
	for (let y = a / stride; y <= b / stride && y < s.serial + s.h; y += 1) {
		s.view = if (y < s.serial) s.serial - y else 0;
		const line = terminal::row(s, y + s.view - s.serial);
		for (let x = 0z; x < len(line); x += 1) {
			if (y * stride + x < a || y * stride + x > b || line[x].ch == '\0') continue;
			if (len(clip) >= 4194296) return;
			append(clip, utf8::encoderune(line[x].ch)...)!;
			if (line[x].mark != '\0') append(clip, utf8::encoderune(line[x].mark)...)!;
		};
		if (y < b / stride && !joined(line)) {
			for (len(clip) > 0 && clip[len(clip) - 1] == 32) clip = clip[..len(clip) - 1];
			append(clip, 10)!;
		};
	};
	publish();
};

fn navigate(s: *terminal::screen, k: u32) void = {
	if (k == 0xff1b) {
		endview(s);
		return;
	};
	const step = switch (k) {
	case 0xff52, 107 => yield 1;
	case 0xff54, 106 => yield -1;
	case 0xff55 => yield s.h: int;
	case 0xff56 => yield -s.h: int;
	case => yield 0;
	};
	if (mode == 9) {
		browse(step);
		return;
	};
	if (step != 0) {
		const lo = (s.serial - s.count) * stride;
		if (step > 0 && point - lo < step: size * stride) point = lo + point % stride
		else if (step > 0) point -= step: size * stride
		else point += (-step): size * stride;
	} else switch (k) {
	case 32 => anchored = true; start = point;
	case 0xff0d, 0xff8d => copyview(s); endview(s); return;
	case 104, 0xff51 =>
		if (point % stride > 0) point -= 1
		else if (point / stride > s.serial - s.count) point -= stride - s.w + 1;
	case 108, 0xff53 =>
		const line = terminal::row(s, point / stride + s.view - s.serial);
		let x = point % stride + 1;
		if (x < len(line) && line[x].ch == '\0') x += 1;
		if (x < s.w) point = point / stride * stride + x
		else if (point / stride + 1 < s.serial + s.h) point = (point / stride + 1) * stride;
	case => return;
	};
	syncview(s);
};
