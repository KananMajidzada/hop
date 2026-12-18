use config;
use display;
use strings;
use terminal;

export let pad: int = 4;
export let cursoron: bool = true;
export let ringing: bool = false;
export let first: int = -1;
export let last: int = -1;
export let split: bool = false;
export let below: bool = false;
export let second: bool = false;
export let divider: int = 0;
export let ox: int = 0;
export let oy: int = 0;

fn level(n: u32) u32 = if (n == 0) 0 else n * 40 + 55;

fn color(cfg: *config::settings, n: u32) u32 = {
	if (n == terminal::defaultfg) return cfg.fg;
	if (n == terminal::defaultbg) return cfg.bg;
	if (n >= terminal::rgb) return n & 0xffffff;
	if (n < 16) return cfg.palette[n];
	if (n >= 232) return (8 + (n - 232) * 10) * 0x10101;
	const k = n - 16;
	return (level(k / 36) << 16) | (level((k / 6) % 6) << 8) | level(k % 6);
};

fn scale(col: u32, a: u32) u32 = {
	return ((((col & 0xff00ff) * a) >> 8) & 0xff00ff) |
		((((col & 0xff00) * a) >> 8) & 0xff00);
};

fn rect(b: *display::slot, x: int, y: int, w: int, h: int, col: u32) void = {
	if (x >= b.w || y >= b.h || w < 1 || h < 1) return;
	const n = if (x + w > b.w) b.w - x else w;
	for (let i = y; i < y + h && i < b.h; i += 1) {
		const start = i * b.w + x;
		b.pixels[start..start + n] = [col...];
	};
};

fn draw(b: *display::slot, x: int, y: int, code: rune, flags: u32, fg: u32, span: int) void = {
	if (code == ' ' || code == '\0') return;
	const g = get(code, flags);
	for (let j = 0; j < g.h; j += 1) {
		const py = y + g.top + j;
		if (py < 0 || py < y || py >= b.h || py >= y + ch) continue;
		for (let i = 0; i < g.w; i += 1) {
			const px = x + g.left + i;
			if (px < x || px >= b.w || px >= x + span) continue;
			const a = g.data[j * g.w + i]: u32;
			if (a == 0) continue;
			const k = py * b.w + px;
			const bg = b.pixels[k];
			const alpha = a + ((bg >> 24) * (255 - a) + 127) / 255;
			b.pixels[k] = (alpha << 24) | (scale(fg, a + 1) + scale(bg, 255 - a));
		};
	};
};

fn titlebar(b: *display::slot, name: str, mono: bool) void = {
	const k = display::scale, h = display::inset(), w = display::button * k;
	rect(b, 0, 0, b.w, h, if (mono) 0xff000000 else 0xff202020);
	let tx = 9 * k;
	const limit = b.w - 3 * w;
	if (limit < 0) return;
	let area = *b;
	if (area.h > h) area.h = h;
	let it = strings::iter(name);
	for (let r => strings::next(&it)) {
		if (tx + cw > limit) break;
		draw(&area, tx, (h - ch) / 2, r, 0, 0xffffff, cw);
		tx += cw;
	};
	for (let i = 0; i < 3; i += 1) {
		const left = limit + i * w;
		const enabled = i == 2 || (if (i == 0) display::canmin else display::canmax || display::maximized);
		const hover = enabled && display::hover == 11 + i;
		if (hover)
			rect(b, left, 0, w, h, if (mono) 0xffffffff else if (i == 2) 0xffc42b1c else 0xff404040);
		const ink: u32 = if (mono && hover) 0xff000000 else if (enabled) 0xffffffff else 0xff777777;
		const x = left + 14 * k, y = 10 * k;
		switch (i) {
		case 0 => rect(b, x, y + 6 * k, 10 * k, k, ink);
		case 1 =>
			const d = if (display::maximized) 2 * k else 0;
			const n = 10 * k - d;
			if (d > 0) {
				rect(b, x + d, y, n, k, ink);
				rect(b, x + 9 * k, y, k, n, ink);
			};
			rect(b, x, y + d, n, k, ink);
			rect(b, x, y + 9 * k, n, k, ink);
			rect(b, x, y + d, k, n, ink);
			rect(b, x + n - k, y + d, k, n, ink);
		case =>
			for (let j = 0; j < 10 * k; j += 1) {
				rect(b, x + j, y + j, k, 1, ink);
				rect(b, x + 10 * k - 1 - j, y + j, k, 1, ink);
			};
		};
	};
};

export fn paint(b: *display::slot, s: *terminal::screen, cfg: *config::settings) void = {
	const base = (cfg.alpha << 24) | scale(cfg.bg, cfg.alpha + 1);
	if (b.fresh) {
		b.pixels[..] = [base...];
		if (b.handle != null) display::damage(0, b.h);
	};
	if (display::csd && (b.fresh || b.chrome)) {
		titlebar(b, cfg.title, cfg.theme == "onyx");
		b.chrome = false;
		if (!b.fresh && b.handle != null) display::damage(0, display::inset());
	};
	grid(b, s, cfg, true);
	status(b, s, cfg);
	extras(b, s, cfg);
};

export fn other(b: *display::slot, s: *terminal::screen, cfg: *config::settings) void = {
	const x = ox, y = oy;
	ox = if (!second && !below) divider else 0;
	oy = if (!second && below) divider else 0;
	grid(b, s, cfg, false);
	const top = display::inset() + barpad;
	const rule: u32 = if (cfg.theme == "onyx") 0xffffffff else 0xff555555;
	if (below) rect(b, 0, top + divider - 1, b.w, 1, rule)
	else rect(b, divider - 1, top, 1, b.h - display::inset() - barheight(cfg), rule);
	ox = x;
	oy = y;
};

fn grid(b: *display::slot, s: *terminal::screen, cfg: *config::settings, focused: bool) void = {
	const mono = cfg.theme == "onyx";
	const base = (cfg.alpha << 24) | scale(cfg.bg, cfg.alpha + 1);
	for (let j = 0z; j < s.h; j += 1) {
		if (!b.fresh && s.dirty[j] & b.mask == 0) continue;
		s.dirty[j] &= ~b.mask;
		const y = display::inset() + barpad + oy + pad + j: int * ch;
		if (y >= b.h) continue;
		if (!b.fresh && b.handle != null) display::damage(y, ch);
		if (pad > 0) rect(b, ox, y, pad, ch, base);
		rect(b, ox + pad, y, s.w: int * cw, ch, base);
		const line = terminal::row(s, j);
		for (let i = 0z; i < s.w; i += 1) {
			const x = ox + pad + i: int * cw;
			if (x >= b.w) break;
			const c = if (i < len(line)) line[i] else terminal::blank;
			const flags = c.flags;
			// Keep application colors in the cells for live theme changes.
			let fg = if (mono) cfg.fg else color(cfg, c.fg);
			let bg = if (mono) cfg.bg else color(cfg, c.bg);
			if (flags & terminal::inverse != 0) {
				const old = bg;
				bg = fg;
				fg = old;
			};
			const pos = (j * s.w + i): int;
			if (focused && pos >= first && pos <= last) {
				bg = cfg.selection;
				if (mono) fg = if (bg == cfg.fg) cfg.bg else cfg.fg;
			};
			const cursor = focused && s.visible && cursoron && s.view == 0 &&
				j == s.cur.y && i == s.cur.x;
			if (cursor && cfg.style == "block") {
				fg = cfg.cursor_text;
				bg = cfg.cursor;
			};
			const wide = i + 1 < len(line) && line[i + 1].ch == '\0';
			const span = if (wide) 2 * cw else cw;
			if (bg != cfg.bg && (c.ch != '\0' || cursor)) {
				rect(b, x, y, span, ch, bg | 0xff000000);
			};
			if (!mono && flags & terminal::faint != 0) fg = scale(fg, 128) + scale(bg, 128);
			if (flags & terminal::hidden == 0) {
				draw(b, x, y, c.ch, flags, fg, span);
				draw(b, x, y, c.mark, flags, fg, span);
				if (flags & terminal::underline != 0)
					rect(b, x, y + ch - 2, cw, 1, fg | 0xff000000);
				if (flags & terminal::strike != 0)
					rect(b, x, y + ch / 2, cw, 1, fg | 0xff000000);
			};
			if (cursor && cfg.style == "bar")
				rect(b, x, y, 2, ch, cfg.cursor | 0xff000000);
			if (cursor && cfg.style == "underline")
				rect(b, x, y + ch - 2, cw, 2, cfg.cursor | 0xff000000);
		};
	};
	if (focused && ringing && b.h > display::inset()) {
		const edge = (if (mono) cfg.fg else cfg.palette[4]) | 0xff000000;
		rect(b, 0, display::inset(), b.w, 1, edge);
		rect(b, 0, b.h - 1, b.w, 1, edge);
		rect(b, 0, display::inset(), 1, b.h, edge);
		rect(b, b.w - 1, display::inset(), 1, b.h, edge);
	};
};
