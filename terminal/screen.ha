export def version = "0.1.0";
fn min(a: size, b: size) size = if (a < b) a else b;
fn max(a: size, b: size) size = if (a > b) a else b;

export def defaultfg: u32 = 256;
export def defaultbg: u32 = 257;
export def rgb: u32 = 0x1000000;
export def bold: u32 = 1;
export def italic: u32 = 2;
export def underline: u32 = 4;
export def inverse: u32 = 8;
export def strike: u32 = 16;
export def faint: u32 = 32;
export def hidden: u32 = 64;
def doublecell: u32 = 128;
export def wrapped: u32 = 256;

export type cell = struct {
	ch: rune, mark: rune, fg: u32, bg: u32, flags: u32,
};
export const blank: cell = cell { ch = ' ', fg = defaultfg, bg = defaultbg, ... };
export type cursor = struct { x: size, y: size, pen: cell };
export type screen = struct {
	dirs: []str, commands: []str, dirlimit: size, cmdlimit: size,
	marks: []mark, tracking: bool, ready: bool,
	serial: size,
	prompt: bool, started: i64, elapsed: i64, result: int, completed: bool,
	w: size, h: size, lines: [][]cell, other: [][]cell,
	hist: [][]cell, head: size, count: size, view: size, stored: size,
	cur: cursor, saved: cursor, primary: cursor,
	top: size, bottom: size, tabs: [1024]bool,
	alt: bool, visible: bool, wrap: bool, pending: bool, graphics: bool,
	app: bool, paste: bool, origin: bool, focus: bool, insertmode: bool,
	mouse: size, sgrmouse: bool,
	dirty: [512]u8, bell: bool,
	parser: decoder, title: [513]u8, changed: bool, reply: []u8,
};

fn grid(w: size, h: size) [][]cell = {
	let g: [][]cell = alloc([[]...], h)!;
	for (let y = 0z; y < h; y += 1) g[y] = alloc([blank...], w)!;
	return g;
};

fn drop(g: [][]cell) void = {
	for (let line .. g) free(line);
	free(g);
};

export fn create(w: size, h: size, limit: size) *screen = {
	assert(w > 0 && w <= 1024 && h > 0 && h <= 512 && limit <= 100000);
	let s = alloc(screen {
		w = w, h = h, lines = grid(w, h), other = grid(w, h),
		hist = if (limit == 0) [] else alloc([[]...], limit)!, ...
	})!;
	reset(s);
	return s;
};

export fn destroy(s: *screen) void = {
	limits(s, 0, 0, false);
	drop(s.lines);
	drop(s.other);
	drop(s.hist);
	free(s.reply);
	free(s);
};

export fn invalidate(s: *screen) void = {
	for (let i = 0z; i < s.h; i += 1) s.dirty[i] = 3;
};

fn reset(s: *screen) void = {
	if (s.alt) alternate(s, false);
	s.cur = cursor { pen = blank, ... };
	s.saved = s.cur;
	s.visible = true;
	s.wrap = true;
	s.pending = false;
	s.graphics = false;
	s.app = false;
	s.paste = false;
	s.origin = false;
	s.insertmode = false;
	s.focus = false;
	s.mouse = 0;
	s.sgrmouse = false;
	s.top = 0;
	s.bottom = s.h - 1;
	clearhistory(s);
	for (let x = 0z; x < len(s.tabs); x += 1) s.tabs[x] = x % 8 == 0;
	for (let line .. s.lines) line[..] = [blank...];
	invalidate(s);
};

fn clearhistory(s: *screen) void = {
	s.marks = s.marks[..0];
	for (let j = 0z; j < s.count; j += 1) {
		const i = (s.head + len(s.hist) - s.count + j) % len(s.hist);
		free(s.hist[i]);
		s.hist[i] = [];
	};
	s.head = 0;
	s.view = 0;
	s.count = 0;
	s.stored = 0;
};

export fn historylimit(s: *screen, limit: size) void = {
	if (limit == len(s.hist) || limit > 100000) return;
	let next: [][]cell = [];
	if (limit > 0) next = alloc([[]...], limit)!;
	const n = min(s.count, limit);
	let stored = 0z;
	for (let j = 0z; j < n; j += 1) {
		const i = (s.head + len(s.hist) - n + j) % len(s.hist);
		next[j] = s.hist[i];
		stored += len(next[j]);
		s.hist[i] = [];
	};
	drop(s.hist);
	s.hist = next;
	s.count = n;
	s.view = min(s.view, n);
	s.head = if (n == limit) 0 else n;
	s.stored = stored;
	invalidate(s);
};

// Ring entries retain their original width. Enforce a second limit on
// allocated cells even if a very wide window has a large line limit.
fn remember(s: *screen, line: []cell) []cell = {
	s.serial += 1;
	let old = s.hist[s.head];
	s.stored -= len(old);
	s.hist[s.head] = line;
	s.stored += len(line);
	s.head = (s.head + 1) % len(s.hist);
	s.count = min(s.count + 1, len(s.hist));
	for (s.stored > 4194304) {
		const i = (s.head + len(s.hist) - s.count) % len(s.hist);
		s.stored -= len(s.hist[i]);
		free(s.hist[i]);
		s.hist[i] = [];
		s.count -= 1;
	};
	if (s.view > 0) s.view = min(s.count, s.view + 1);
	if (len(old) == s.w) return old;
	free(old);
	return alloc([blank...], s.w)!;
};

fn alternate(s: *screen, on: bool) void = {
	if (on == s.alt) return;
	let g = s.lines;
	s.lines = s.other;
	s.other = g;
	s.alt = on;
	s.view = 0;
	s.pending = false;
	s.top = 0;
	s.bottom = s.h - 1;
	if (on) {
		s.primary = s.cur;
		s.cur.x = 0;
		s.cur.y = 0;
		for (let line .. s.lines) line[..] = [blank...];
	} else s.cur = s.primary;
	invalidate(s);
};

fn fit(c: *cursor, w: size, h: size, skip: size) void = {
	c.x = min(c.x, w - 1);
	c.y = min(c.y - min(skip, c.y), h - 1);
};

export fn resize(s: *screen, w: size, h: size) void = {
	if (w == 0 || w > 1024 || h == 0 || h > 512 ||
		(w == s.w && h == s.h)) return;
	const skip = max(h, s.cur.y + 1) - h;
	const primaryskip = if (s.alt) max(h, s.primary.y + 1) - h else skip;
	if (len(s.hist) > 0) {
		let lines = if (s.alt) s.other else s.lines;
		for (let i = 0z; i < primaryskip; i += 1)
			lines[i] = remember(s, lines[i]);
	};
	const n = min(w, s.w);
	let a = grid(w, h), b = grid(w, h);
	for (let i = 0z; i < min(h, s.h - skip); i += 1) {
		a[i][..n] = s.lines[i + skip][..n];
		repair(a[i]);
	};
	for (let i = 0z; i < min(h, s.h - primaryskip); i += 1) {
		b[i][..n] = s.other[i + primaryskip][..n];
		repair(b[i]);
	};
	drop(s.lines);
	drop(s.other);
	s.lines = a;
	s.other = b;
	fit(&s.cur, w, h, skip);
	fit(&s.saved, w, h, skip);
	fit(&s.primary, w, h, primaryskip);
	s.w = w;
	s.h = h;
	s.top = 0;
	s.bottom = h - 1;
	s.pending = false;
	invalidate(s);
};

export fn row(s: *screen, y: size) []cell = {
	if (y >= s.view) return s.lines[y - s.view];
	return s.hist[(s.head + len(s.hist) - s.view + y) % len(s.hist)];
};

export fn browse(s: *screen, delta: int) void = {
	if (s.alt) return;
	const n = s.view: int + delta;
	s.view = if (n < 0) 0 else min(s.count, n: size);
	invalidate(s);
};

fn scroll(s: *screen, start: size, up: bool, n: size) void = {
	const endrow = s.bottom;
	if (start > endrow) return;
	for (let i = 0z; i < min(n, endrow - start + 1); i += 1) {
		let line = s.lines[if (up) start else endrow];
		if (up && !s.alt && start == 0 && endrow == s.h - 1) {
			if (len(s.hist) != 0) line = remember(s, line)
			else s.serial += 1;
		};
		if (up) {
			s.lines[start..endrow] = s.lines[start + 1..endrow + 1];
			s.lines[endrow] = line;
		} else {
			s.lines[start + 1..endrow + 1] = s.lines[start..endrow];
			s.lines[start] = line;
		};
		for (let x = 0z; x < len(line); x += 1) line[x] = s.cur.pen;
	};
	invalidate(s);
};

fn index(s: *screen, rev: bool) void = {
	s.pending = false;
	if (rev) {
		if (s.cur.y == s.top) scroll(s, s.top, false, 1)
		else if (s.cur.y > 0) s.cur.y -= 1;
	} else if (s.cur.y == s.bottom) scroll(s, s.top, true, 1)
	else s.cur.y = min(s.h - 1, s.cur.y + 1);
};

fn shift(s: *screen, right: bool, amount: size) void = {
	let line = s.lines[s.cur.y][s.cur.x..];
	const n = min(len(line), amount), k = len(line) - n;
	if (right) {
		line[n..] = line[..k];
		line[..n] = [s.cur.pen...];
	} else {
		line[..k] = line[n..];
		line[k..] = [s.cur.pen...];
	};
	repair(s.lines[s.cur.y]);
	s.dirty[s.cur.y] = 3;
};

// A double-width leader and its continuation must survive edits as a pair.
fn repair(line: []cell) void = {
	for (let x = 0z; x < len(line); x += 1) {
		if (line[x].flags & doublecell != 0) {
			if (x + 1 < len(line) && line[x + 1].ch == '\0') x += 1
			else line[x] = blank;
		} else if (line[x].ch == '\0') line[x] = blank;
	};
};

fn unlinkcell(line: []cell, x: size) void = {
	if (line[x].ch == '\0' && x > 0) line[x - 1] = blank;
	if (line[x].flags & doublecell != 0 && x + 1 < len(line)) line[x + 1] = blank;
};

@symbol("wcwidth") fn width(ch: rune) int;

fn put(s: *screen, ch: rune) void = {
	let c = &s.cur;
	const span = if (ch: u32 < 127) 1 else width(ch);
	if (span == 0) {
		let x = c.x;
		if (!s.pending && x > 0) x -= 1;
		if (s.lines[c.y][x].ch == '\0' && x > 0) x -= 1;
		s.lines[c.y][x].mark = ch;
		s.dirty[c.y] = 3;
		return;
	};
	const wide = span == 2 && s.w > 1;
	if (s.wrap && (s.pending || (wide && c.x + 1 == s.w))) {
		s.lines[c.y][s.w - 1].flags |= wrapped;
		index(s, false);
		c.x = 0;
	};
	if (s.insertmode) shift(s, true, if (wide) 2 else 1);
	let line = s.lines[c.y];
	unlinkcell(line, c.x);
	if (wide && c.x + 1 < s.w) {
		// A newly written leader may itself replace an old leader.
		if (line[c.x + 1].flags & doublecell != 0) unlinkcell(line, c.x + 1);
	};
	line[c.x] = c.pen;
	line[c.x].ch = ch;
	if (wide && c.x + 1 < s.w) {
		line[c.x].flags |= doublecell;
		c.x += 1;
		line[c.x] = c.pen;
		line[c.x].ch = '\0';
	};
	s.dirty[c.y] = 3;
	s.pending = c.x + 1 == s.w;
	if (!s.pending) c.x += 1;
};
