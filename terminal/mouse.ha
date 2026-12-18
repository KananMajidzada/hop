use fmt;
use strings;

// Button codes are the xterm wire values including any modifier bits.
export fn report(s: *screen, buf: []u8, code: int, x: int, y: int, release: bool) []u8 = {
	if (s.mouse == 0 || x < 0 || y < 0 || x >= s.w: int || y >= s.h: int)
		return [];
	if (s.sgrmouse) {
		const seq = fmt::bsprintf(buf, "\x1b[<{};{};{}{}", code, x + 1,
			y + 1, if (release) "m" else "M")!;
		return strings::toutf8(seq);
	};
	if (x >= 223 || y >= 223) return [];
	const b = if (release) (code & 28) | 3 else code;
	buf[..6] = [27, 91, 77, (b + 32): u8, (x + 33): u8, (y + 33): u8];
	return buf[..6];
};

@test fn mouse_reports() void = {
	let s = create(300, 24, 0);
	defer destroy(s);
	let buf: [64]u8 = [0...];
	feed(s, strings::toutf8("\x1b[?1002h\x1b[?1006h"));
	assert(s.mouse == 1002);
	assert(strings::fromutf8(report(s, buf, 0, 255, 2, false))! == "\x1b[<0;256;3M");
	assert(strings::fromutf8(report(s, buf, 1, 3, 4, true))! == "\x1b[<1;4;5m");
	feed(s, strings::toutf8("\x1b[?1006l"));
	assert(len(report(s, buf, 0, 255, 2, false)) == 0);
	assert(strings::fromutf8(report(s, buf, 0, 0, 0, true))! == "\x1b[M#!!");
	feed(s, strings::toutf8("\x1b[?1002l"));
	assert(len(report(s, buf, 0, 1, 1, false)) == 0);
};
