use rt;
use types::c;

@symbol("way_open") fn open(mode: uint, name: *c::char, dropdown: int) int;
@symbol("way_toggle") fn toggle(hide: int, mode: uint) void;
export let percent: int = 0;
export let hidden: bool = false;
let monitor: int = 900;
export @symbol("hop_monitor") fn outputheight(i: uint, height: int) void = {
	if (i == 0 && height > 0 && height <= 32768) monitor = height;
};
export @symbol("hop_dropdown_height") fn dropdownheight() int = {
	const n = monitor / outputs[0] * percent / 100;
	return if (n < 64) 64 else if (n > 8192) 8192 else n;
};
export fn dropdown(name: str) void = {
	hidden = !hidden;
	configured = false;
	ready = true;
	refresh();
	toggle(if (hidden) 1 else 0, mode());
	if (!hidden) {
		const z = c::fromstr(name)!;
		defer free(z);
		title(z: *u8);
	};
};
@symbol("way_mode") fn request(mode: uint) void;
export @symbol("way_dispatch") fn dispatch() int;
export @symbol("way_flush") fn flush() int;
export @symbol("way_title") fn title(text: *u8) void;
@symbol("way_buffer") fn buffer(data: *slot, fd: int, w: int, h: int) *opaque;
@symbol("way_drop") fn drop(b: *opaque) void;
@symbol("way_commit") fn commit(b: *opaque, factor: int) void;
export @symbol("way_damage") fn damage(y: int, h: int) void;
@symbol("way_close") fn disconnect() void;

export type slot = struct {
	handle: nullable *opaque, pixels: []u32, w: int, h: int, busy: bool,
	mask: u8, fresh: bool, chrome: bool,
};
let buffers: [2]slot = [slot { ... }...];
export let w: int = 1016;
export let h: int = 586;
export let scale: int = 1;
let preferred: int = 1;
let explicit: bool = false;
let outputs: [32]int = [1...];
let active: [32]bool = [false...];
export let configured: bool = false;
export let resized: bool = false;
export let closed: bool = false;
let ready: bool = true;

export def bar = 30;
export def button = 38;
export let csd: bool = false;
export let maximized: bool = false;
export let fullscreen: bool = false;
export let canmax: bool = true;
export let canmin: bool = true;
export let canfull: bool = true;
export let hover: int = 0;
let preference: str = "auto";
let negotiated: uint = 0;
let normalw: int = 0;
let normalh: int = 0;

export fn inset() int = if (csd) bar * scale else 0;

fn mode() uint = if (preference == "none" || preference == "client") 1 else 2;

export fn connect(pref: str, name: str) int = {
	preference = pref;
	const z = c::fromstr(name)!;
	defer free(z);
	return open(mode(), z, percent);
};

export fn reload(pref: str, name: str) void = {
	const z = c::fromstr(name)!;
	defer free(z);
	title(z: *u8);
	preference = pref;
	request(mode());
	csd = !fullscreen && negotiated != 2 && preference != "none";
	resized = true;
	refresh();
};

// The state and decoration events preceding xdg_surface.configure describe
// a single transaction. Never draw a second frame over a server frame.
export @symbol("hop_configure") fn configure(x: int, y: int, states: uint,
		caps: uint, decoration: uint) void = {
	const wasfixed = fullscreen || maximized;
	const oldbar = inset() / scale;
	maximized = states & 2 != 0;
	fullscreen = states & 4 != 0;
	canmax = caps & 4 != 0;
	canfull = caps & 8 != 0;
	canmin = caps & 16 != 0;
	negotiated = decoration;
	csd = !fullscreen && decoration != 2 && preference != "none";
	const restoring = wasfixed && !fullscreen && !maximized && normalw > 0;
	const width = if (x > 0 && x <= 8192) x else if (restoring) normalw else w / scale;
	const height = if (y > 0 && y <= 8192) y else
		(if (restoring) normalh else h / scale - oldbar) + inset() / scale;
	if (!fullscreen && !maximized) {
		normalw = width;
		normalh = if (height > inset() / scale) height - inset() / scale else 1;
	};
	if (oldbar != inset() / scale) refresh();
	repaintbar();
	rescale(width, height);
};

export fn repaintbar() void = {
	buffers[0].chrome = true;
	buffers[1].chrome = true;
};

fn rescale(width: int, height: int) void = {
	scale = if (width * preferred <= 8192 && height * preferred <= 8192)
		preferred else 1;
	w = width * scale;
	h = height * scale;
	configured = true;
	resized = true;
};

export @symbol("hop_scale") fn setscale(n: int) void = {
	if (n < 1 || n > 4) return;
	explicit = true;
	preferred = n;
	if (configured) rescale(w / scale, h / scale);
};

export @symbol("hop_output") fn output(i: u32, n: int, entered: int) void = {
	if (explicit) return;
	if (n > 0 && n <= 4) outputs[i] = n;
	if (entered >= 0) active[i] = entered == 1;
	let factor = 1;
	for (let j = 0z; j < len(outputs); j += 1) {
		if (active[j] && outputs[j] > factor) factor = outputs[j];
	};
	if (factor == preferred) return;
	preferred = factor;
	if (configured) rescale(w / scale, h / scale);
};

export @symbol("hop_close") fn shutdown() void = {
	closed = true;
};

export @symbol("hop_ready") fn frame() void = {
	ready = true;
};

export @symbol("hop_release") fn release(b: *slot) void = {
	b.busy = false;
};

fn discard(b: *slot) void = {
	if (b.handle == null) return;
	drop(b.handle as *opaque);
	rt::munmap(&b.pixels[0], len(b.pixels) * 4)!;
	b.handle = null;
};

export fn acquire() nullable *slot = {
	if (hidden || !ready || !configured) return null;
	for (let i = 0z; i < 2; i += 1) {
		let b = &buffers[i];
		if (b.busy) continue;
		if (b.w != w || b.h != h) {
			discard(b);
			const n = (w * h): size;
			const fd = rt::memfd_create("hop", 1)!;
			defer rt::close(fd)!;
			rt::ftruncate(fd, (n * 4): rt::off_t)!;
			const addr = rt::mmap(null, n * 4, 3, 1, fd, 0)!;
			b.pixels = (addr: *[*]u32)[..n];
			b.handle = buffer(b, fd, w, h);
			b.w = w;
			b.h = h;
			b.mask = 1u8 << i: u8;
			b.fresh = true;
		};
		return b;
	};
	return null;
};

export fn present(b: *slot) void = {
	b.busy = true;
	b.fresh = false;
	ready = false;
	commit(b.handle as *opaque, scale);
};

export fn close() void = {
	discard(&buffers[0]);
	discard(&buffers[1]);
	disconnect();
};

export fn refresh() void = {
	buffers[0].fresh = true;
	buffers[1].fresh = true;
};
