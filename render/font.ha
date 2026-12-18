use fmt;
use types::c;

@symbol("FT_Init_FreeType") fn initlib(lib: *nullable *opaque) int;
@symbol("FT_Done_FreeType") fn endlib(lib: *opaque) int;
@symbol("FT_Done_Face") fn unload(f: *opaque) int;
@symbol("FT_Set_Char_Size") fn setsize(f: *opaque, w: i64, h: i64, dx: uint, dy: uint) int;
@symbol("FT_Get_Char_Index") fn charindex(f: *opaque, ch: u64) uint;
@symbol("font_match") fn lookup(lib: *opaque, family: *c::char, code: rune) nullable *opaque;
@symbol("font_metrics") fn metrics(f: *opaque, w: *int, h: *int, baseline: *int) void;
@symbol("font_bitmap") fn raster(f: *opaque, ch: rune, flags: u32, b: *bitmap) int;
@symbol("FcFini") fn fini() void;

type bitmap = struct {
	w: int, h: int, left: int, top: int, pitch: int, data: nullable *[*]u8,
};
type glyph = struct {
	ch: rune, style: u32, w: int, h: int, left: int, top: int, data: []u8,
};
let library: nullable *opaque = null;
let faces: [8]nullable *opaque = [null...];
let cache: [2048]glyph = [glyph { ... }...];
let count: size = 0;
let family: str = "";
let sizept: int = 12;
export let cw: int = 0;
export let ch: int = 0;
let baseline: int = 0;

fn load(code: rune) nullable *opaque = {
	if (count == len(faces)) return null;
	const name = c::fromstr(family)!;
	defer free(name);
	let f = match (lookup(library as *opaque, name, code)) {
	case null => return null;
	case let f: *opaque => yield f;
	};
	if (setsize(f, 0, sizept: i64 * 64, 96, 96) != 0) {
		unload(f);
		return null;
	};
	faces[count] = f;
	count += 1;
	return f;
};

export fn open(name: str, points: int) void = {
	if (initlib(&library) != 0) fmt::fatal("hop: FreeType initialization failed");
	family = name;
	sizept = points;
	match (load('\0')) {
	case null => fmt::fatalf("hop: no scalable font for {}", name);
	case let f: *opaque => metrics(f, &cw, &ch, &baseline);
	};
	if (cw < 1 || ch < 1 || cw > 512 || ch > 512) fmt::fatal("hop: invalid font metrics");
};

export fn close() void = {
	for (let g .. cache) free(g.data);
	cache = [glyph { ... }...];
	for (let f .. faces[..count]) unload(f as *opaque);
	count = 0;
	endlib(library as *opaque);
	fini();
};

fn resolve(code: rune) *opaque = {
	for (let item .. faces[..count]) {
		const f = item as *opaque;
		if (charindex(f, code: u64) != 0) return f;
	};
	match (load(code)) {
	case let f: *opaque => return f;
	case null => return faces[0] as *opaque;
	};
};

fn get(code: rune, flags: u32) *glyph = {
	const style = flags & 3;
	let g = &cache[(code: u32 * 31 + style) % 2048];
	if (g.ch == code && g.style == style) return g;
	free(g.data);
	*g = glyph { ch = code, style = style, ... };
	let b = bitmap { ... };
	if (raster(resolve(code), code, style, &b) == 0 ||
		b.w <= 0 || b.h <= 0 || b.w > 256 || b.h > 256 || b.data == null) return g;
	g.left = b.left;
	g.top = baseline - b.top;
	g.w = b.w;
	g.h = b.h;
	g.data = alloc([0u8...], (b.w * b.h): size)!;
	const data = b.data as *[*]u8;
	for (let y = 0; y < b.h; y += 1) {
		g.data[y * b.w..(y + 1) * b.w] = data[y * b.pitch..y * b.pitch + b.w];
	};
	return g;
};
