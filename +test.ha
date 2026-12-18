use config;
use display;
use render;
use strings;
use terminal;
use types::c;

@test fn software_render() void = {
	locale(0, c::nulstr("C.UTF-8\0"));
	let cfg = config::defaults;
	render::open(cfg.font, cfg.points);
	defer render::close();
	let s = terminal::create(8, 2, 1);
	defer terminal::destroy(s);
	terminal::feed(s, strings::toutf8("\x1b[?25l\x1b[31mM\x1b[48;2;1;2;3m \x1b[0m界á"));
	assert(s.lines[0][3].ch == '\0' && s.lines[0][4].mark == '́');
	const w = 8 * render::cw + 16, h = 2 * render::ch + 16;
	let b = display::slot { w = w, h = h, fresh = true, mask = 1,
		pixels = alloc([0u32...], (w * h): size)!, ... };
	defer free(b.pixels);
	render::paint(&b, s, &cfg);
	assert(b.pixels[0] == 0xff000000);
	assert(b.pixels[4 * w + 4 + render::cw] == 0xff000000);
	let white = false;
	for (let pixel .. b.pixels) {
		assert(pixel & 0xffff == (pixel >> 8) & 0xffff);
		if (pixel == 0xffffffff) white = true;
	};
	assert(white);
	cfg.theme = "bunix";
	render::paint(&b, s, &cfg);
	assert(b.pixels[4 * w + 4 + render::cw] == 0xff010203);
	let ink = 0;
	for (let y = 4; y < 4 + render::ch; y += 1) {
		for (let x = 4; x < 4 + render::cw; x += 1)
			if (b.pixels[y * w + x] != b.pixels[0]) ink += 1;
	};
	assert(ink > 5);
	assert(s.dirty[0] == 2 && s.dirty[1] == 2);
	b.fresh = false;
	b.mask = 2;
	render::paint(&b, s, &cfg);
	assert(s.dirty[0] == 0 && s.dirty[1] == 0);
	terminal::feed(s, strings::toutf8("\r\x1b[44m "));
	b.mask = 1;
	render::paint(&b, s, &cfg);
	assert(b.pixels[4 * w + 4] == 0xff93c5fd);
	assert(s.dirty[0] == 2 && s.dirty[1] == 0);
	terminal::feed(s, strings::toutf8("\x1b[1;4HX"));
	assert(s.lines[0][2].ch == ' ' && s.lines[0][3].ch == 'X');
	terminal::feed(s, strings::toutf8("\r界\r\x1b[P"));
	assert(s.lines[0][0].ch == ' ');
	terminal::feed(s, strings::toutf8("\r界"));
	terminal::resize(s, 1, 2);
	assert(s.lines[0][0].ch == ' ');
	// A compositor can switch modes without changing the terminal grid.
	display::w = 300;
	display::h = 200;
	display::configure(0, 0, 0, 28, 1);
	assert(display::csd && display::h == 230);
	let frame = display::slot { w = 300, h = 230, fresh = true, mask = 1,
		pixels = alloc([0u32...], 300 * 230)!, ... };
	defer free(frame.pixels);
	render::paint(&frame, s, &cfg);
	assert(frame.pixels[0] == 0xff202020);
	assert(frame.pixels[30 * 300] == 0xff000000);
	assert(frame.pixels[16 * 300 + 205] == 0xffffffff);
	frame.fresh = false;
	frame.chrome = true;
	display::hover = 13;
	render::paint(&frame, s, &cfg);
	assert(frame.pixels[15 * 300 + 270] == 0xffc42b1c);
	// Neither placement writes application cells or creates history.
	const count = s.count;
	render::shown = true;
	frame.fresh = true;
	const height = render::barheight(&cfg);
	assert(height >= render::ch && render::barpad == 0);
	render::paint(&frame, s, &cfg);
	assert(frame.pixels[229 * 300] == 0xff1f1f1f);
	cfg.top = true;
	assert(render::barheight(&cfg) == height && render::barpad == height);
	render::paint(&frame, s, &cfg);
	assert(frame.pixels[30 * 300] == 0xff1f1f1f);
	assert(frame.pixels[229 * 300] == 0xff000000 && s.count == count);
	render::shown = false;
	assert(render::barheight(&cfg) == 0 && render::barpad == 0);
	display::configure(800, 600, 4, 8, 1);
	assert(!display::csd && display::fullscreen && !display::canmin);
	display::configure(0, 0, 0, 28, 1);
	assert(display::csd && display::h == 230 && display::w == 300);
	display::configure(0, 0, 0, 28, 2);
	assert(!display::csd && display::h == 200);
};
