use encoding::utf8;
use fmt;
use strings;
use strconv;
use time;

export type state = enum { TEXT, ESC, INTER, CSI, OSC, SKIP, ST };
export type decoder = struct {
	mode: state, bytes: [4]u8, have: size, need: size,
	args: [32]size, n: size, private: bool, bad: bool,
	osc: [512]u8, used: size, wasosc: bool, inter: u8,
};

export fn feed(s: *screen, data: []u8) void = {
	s.dirty[s.cur.y] = 3;
	let p = &s.parser;
	for (let i = 0z; i < len(data); i += 1) {
		const b = data[i];
		if (p.mode == state::TEXT && p.have == 0 && b >= 32 && b < 127 &&
			!s.pending && !s.insertmode && !s.graphics) {
			// Fill a contiguous printable run without entering the decoder.
			let c = &s.cur;
			const line = s.lines[c.y];
			s.dirty[c.y] = 3;
			let pen = c.pen;
			for (true) {
				pen.ch = data[i]: rune;
				if (line[c.x].ch == '\0' || line[c.x].flags & doublecell != 0)
					unlinkcell(line, c.x);
				line[c.x] = pen;
				if (c.x + 1 == s.w) {
					s.pending = true;
					break;
				};
				c.x += 1;
				if (i + 1 == len(data) || data[i + 1] < 32 || data[i + 1] >= 127) break;
				i += 1;
			};
			continue;
		};
		if (p.have > 0) {
			if (b & 0xc0 == 0x80) {
				p.bytes[p.have] = b;
				p.have += 1;
				if (p.have == p.need) {
					let d = utf8::decode(p.bytes[..p.have]);
					match (utf8::next(&d)) {
					case let r: rune => put(s, r);
					case => put(s, '�');
					};
					p.have = 0;
				};
				continue;
			};
			p.have = 0;
			put(s, '�');
		};
		consume(s, b);
	};
	s.dirty[s.cur.y] = 3;
	if (s.view > 0) invalidate(s);
};

fn consume(s: *screen, b: u8) void = {
	let p = &s.parser;
	if (b == 24 || b == 26) {
		p.mode = state::TEXT;
		return;
	};
	if (p.mode == state::OSC || p.mode == state::SKIP) {
		if (b == 27) {
			p.wasosc = p.mode == state::OSC;
			p.mode = state::ST;
		} else if (p.mode == state::OSC) {
			if (b == 7) title(s)
			else if (p.used == len(p.osc)) p.bad = true
			else if (b >= 32 && b != 127) {
				p.osc[p.used] = b;
				p.used += 1;
			} else p.bad = true;
		};
		return;
	};
	if (p.mode == state::ST) {
		if (b == 92) {
			if (p.wasosc) title(s) else p.mode = state::TEXT;
		} else if (b != 27) p.mode = state::SKIP;
		return;
	};
	if (b < 32 || b == 127) {
		switch (b) {
		case 7 => s.bell = true;
		case 8 =>
			s.pending = false;
			if (s.cur.x > 0) s.cur.x -= 1;
		case 9 =>
			s.pending = false;
			for (s.cur.x + 1 < s.w) {
				s.cur.x += 1;
				if (s.tabs[s.cur.x]) break;
			};
		case 10, 11, 12 => index(s, false);
		case 13 => s.cur.x = 0; s.pending = false;
		case 27 => p.mode = state::ESC;
		case => void;
		};
		return;
	};
	switch (p.mode) {
	case state::TEXT =>
		if (b < 128) {
			const ch = if (s.graphics && b >= 96 && b <= 126)
				dec[b - 96] else b: rune;
			put(s, ch);
			return;
		};
		match (utf8::utf8sz(b)) {
		case utf8::invalid => put(s, '�');
		case let n: size =>
			p.need = n;
			p.bytes[0] = b;
			p.have = 1;
		};
	case state::ESC =>
		p.mode = state::TEXT;
		switch (b: rune) {
		case '[' =>
			p.mode = state::CSI;
			p.args[0] = 0;
			p.args[1] = 0;
			p.n = 0;
			p.private = false;
			p.bad = false;
		case ']' =>
			p.mode = state::OSC;
			p.used = 0;
			p.bad = false;
		case 'P', '_', '^', 'X' => p.mode = state::SKIP;
		case 'D' => index(s, false);
		case 'E' => s.cur.x = 0; index(s, false);
		case 'M' => index(s, true);
		case 'H' => s.tabs[s.cur.x] = true;
		case '7' => s.saved = s.cur;
		case '8' => s.cur = s.saved; s.pending = false;
		case 'c' => reset(s);
		case =>
			if (b < 48) {
				p.mode = state::INTER;
				p.inter = b;
			};
		};
	case state::INTER =>
		if (b >= 48) {
			if (p.inter == 40) s.graphics = b == 48;
			p.mode = state::TEXT;
		} else p.inter = 0;
	case state::CSI =>
		if (b >= 64 && b <= 126) {
			p.mode = state::TEXT;
			if (!p.bad) csi(s, b: rune);
		} else if (b >= 48 && b <= 57) {
			const v = p.args[p.n] * 10 + b: size - 48;
			if (v > 65535) p.bad = true else p.args[p.n] = v;
		} else if (b == 59 && p.n < 31) {
			p.n += 1;
			p.args[p.n] = 0;
		} else if (b == 63 && p.n == 0 && p.args[0] == 0) p.private = true
		else p.bad = true;
	case => void;
	};
};

const dec: [31]rune = [
	'◆', '▒', '␉', '␌', '␍', '␊', '°', '±', '␤', '␋', '┘', '┐',
	'┌', '└', '┼', '⎺', '⎻', '─', '⎼', '⎽', '├', '┤', '┴', '┬',
	'│', '≤', '≥', 'π', '≠', '£', '·',
];

fn title(s: *screen) void = {
	let p = &s.parser;
	if (!p.bad && p.used >= 5 && utf8::validate(p.osc[..p.used]) is void) {
		const msg = strings::fromutf8_unsafe(p.osc[..p.used]);
		event(s, msg);
		if (strings::hasprefix(msg, "7;file://") || msg == "133;A") s.prompt = true;
		if (msg == "133;C" || strings::hasprefix(msg, "133;D;")) {
			const t = time::now(time::clock::MONOTONIC);
			const ns = t.sec * 1000000000 + t.nsec;
			if (msg == "133;C") s.started = ns
			else match (strconv::stoi(strings::trimprefix(msg, "133;D;"))) {
			case let code: int =>
				if (code >= 0 && code <= 255) {
					s.completed = true;
					s.result = code;
					if (len(s.marks) > 0) {
						s.marks[len(s.marks) - 1].result = code;
						invalidate(s);
					};
					s.elapsed = if (s.started > 0) ns - s.started else 0;
					s.started = 0;
					s.prompt = true;
				};
			case => void;
			};
		};
	};
	p.mode = state::TEXT;
	if (p.bad || p.used < 2 || p.osc[1] != 59 ||
		(p.osc[0] != 48 && p.osc[0] != 50)) return;
	let v = p.osc[2..p.used];
	if (utf8::validate(v) is utf8::invalid) return;
	s.title[..len(v)] = v;
	s.title[len(v)] = 0;
	s.changed = true;
};

fn modes(s: *screen, on: bool) void = {
	let p = &s.parser;
	for (let v .. p.args[..p.n + 1]) {
		if (!p.private) {
			if (v == 4) s.insertmode = on;
			continue;
		};
		switch (v) {
		case 1 => s.app = on;
		case 6 =>
			s.origin = on;
			s.cur.x = 0;
			s.cur.y = if (on) s.top else 0;
		case 7 => s.wrap = on;
		case 25 => s.visible = on;
		case 47, 1047, 1049 => alternate(s, on);
		case 1000, 1002, 1003 =>
			if (on) s.mouse = v else if (s.mouse == v) s.mouse = 0;
		case 1004 => s.focus = on;
		case 1006 => s.sgrmouse = on;
		case 2004 => s.paste = on;
		case => void;
		};
	};
};

fn csi(s: *screen, op: rune) void = {
	let p = &s.parser, c = &s.cur;
	const a = p.args[0], n = max(a, 1);
	const low = if (s.origin) s.top else 0z;
	const high = if (s.origin) s.bottom else s.h - 1;
	if (op == 'h' || op == 'l') {
		modes(s, op == 'h');
		return;
	};
	if (p.private) return;
	if (op == 'm') {
		sgr(&c.pen, p.args[..p.n + 1]);
		return;
	};
	if (op == 'n' || op == 'c') {
		if (len(s.reply) > 4096) return;
		let buf: [48]u8 = [0...];
		const r = if (op == 'c') "\x1b[?1;2c" else if (a == 5) "\x1b[0n"
			else if (a == 6) fmt::bsprintf(buf, "\x1b[{};{}R", c.y + 1, c.x + 1)!
			else "";
		append(s.reply, strings::toutf8(r)...)!;
		return;
	};
	s.pending = false;
	let line = s.lines[c.y];
	switch (op) {
	case 'A', 'F' =>
		c.y = max(low, max(c.y, n) - n);
		if (op == 'F') c.x = 0;
	case 'B', 'E', 'e' =>
		c.y = min(high, c.y + n);
		if (op == 'E') c.x = 0;
	case 'C', 'a' => c.x = min(s.w - 1, c.x + n);
	case 'D' => c.x -= min(n, c.x);
	case 'G', '`' => c.x = min(s.w, n) - 1;
	case 'H', 'f', 'd' =>
		c.y = min(high, low + n - 1);
		if (op != 'd') c.x = min(s.w, max(1, p.args[1])) - 1;
	case 's' => s.saved = s.cur;
	case 'u' => s.cur = s.saved;
	case 'g' =>
		if (a == 3) s.tabs = [false...]
		else if (a == 0) s.tabs[c.x] = false;
	case 'r' =>
		const bot = if (p.args[1] == 0) s.h else p.args[1];
		if (n < bot && bot <= s.h) {
			s.top = n - 1;
			s.bottom = bot - 1;
			c.x = 0;
			c.y = if (s.origin) s.top else 0;
		};
	case 'S', 'T' => scroll(s, s.top, op == 'S', n);
	case 'M', 'L' => if (c.y >= s.top) scroll(s, c.y, op == 'M', n);
	case '@', 'P' => shift(s, op == '@', n);
	case 'X' =>
		line[c.x..min(s.w, c.x + n)] = [c.pen...];
		repair(line);
		s.dirty[c.y] = 3;
	case 'J', 'K' =>
		if (a == 3 && op == 'J') {
			clearhistory(s);
			invalidate(s);
			return;
		};
		if (a > 2) return;
		const start = if (op == 'K' || a == 0) c.y else 0z;
		const stop = if (op == 'K' || a == 1) c.y + 1 else s.h;
		for (let y = start; y < stop; y += 1) {
			const x = if (a == 0 && y == c.y) c.x else 0z;
			const z = if (a == 1 && y == c.y) c.x + 1 else s.w;
			s.lines[y][x..z] = [c.pen...];
			if (x != 0 || z != s.w) repair(s.lines[y]);
			s.dirty[y] = 3;
		};
	case => void;
	};
};
