use config;
use display;
use fmt;
use input;
use io;
use local;
use rt;
use os;
use pty;
use render;
use strings;
use terminal;
use types::c;
use unix::poll;
use unix::signal;

@symbol("setlocale") fn locale(category: int, name: *const c::char) nullable *opaque;
def readable: i16 = poll::event::POLLIN;
def writable: i16 = poll::event::POLLOUT;
def wake: i16 = readable | poll::event::POLLHUP | poll::event::POLLERR;
let dropdown = local::endpoint { fd = -1, ... };
let session: str = "";

export fn main() void = {
	let args = os::args[1..];
	let cfg = config::defaults;
	let check = false, keys = false;
	let toggle = false;
	let operation = "";
	let overrides: []str = [];
	defer free(overrides);
	for (len(args) > 0) {
		switch (args[0]) {
		case "--version" => fmt::println("hop", terminal::version)!; return;
		case "--help", "-h" =>
			fmt::println("hop — a small, fast terminal written in Hare\nUsage: hop [--version] [--config PATH] [--print-defaults|--check-config|--list-keys] [--decorations=auto|server|client|none] [-o key=value]... [-e command [args...]]")!;
			fmt::println("Windows: --toggle-dropdown\nBurrow: --burrow NAME | --start-session NAME | --attach NAME | --list-sessions | --stop-session NAME")!;
			return;
		case "--print-defaults" => config::list(&cfg, true); return;
		case "--check-config" => check = true; args = args[1..];
		case "--list-keys" => keys = true; args = args[1..];
		case "--toggle-dropdown" => toggle = true; args = args[1..];
		case "--list-sessions" => operation = args[0]; args = args[1..];
		case "--burrow", "--attach", "--stop-session", "--start-session" =>
			if (len(args) < 2) fmt::fatal("hop: missing session name");
			operation = args[0];
			session = args[1];
			args = args[2..];
		case "--config" =>
			if (len(args) < 2 || args[1] == "") fmt::fatal("hop: missing config path");
			config::custom = args[1];
			args = args[2..];
		case "-o", "--override" =>
			if (len(args) < 2 || !config::apply(&cfg, args[1]))
				fmt::fatal("hop: -o requires a valid key=value setting");
			append(overrides, args[1])!;
			args = args[2..];
		case "-e" =>
			if (len(args) < 2) fmt::fatal("hop: missing command");
			args = args[1..];
			break;
		case =>
			if (!strings::hasprefix(args[0], "--decorations=") ||
					!config::apply(&cfg, strings::trimprefix(args[0], "--")))
				fmt::fatalf("hop: invalid option {}", args[0]);
			append(overrides, strings::trimprefix(args[0], "--"))!;
			args = args[1..];
		};
	};
	if (!config::load(&cfg, overrides)) os::exit(1);
	if (keys) config::list(&cfg, false);
	if (check || keys) return;
	pty::shellpath = cfg.shell;
	if (operation != "") {
		if (toggle) fmt::fatal("hop: choose dropdown or Burrow");
		if (operation == "--list-sessions") { local::list(); return; };
		if (operation == "--stop-session") {
			if (!local::control(session, true)) fmt::fatal("hop: session not found");
			return;
		};
		if (!cfg.enabled[9]) fmt::fatal("hop: burrow is disabled");
		if (operation == "--start-session") { local::start(session, args); return; };
		if (operation == "--burrow" && !local::control(session, false)) local::start(session, args);
	};
	if (toggle) {
		if (!cfg.enabled[10]) fmt::fatal("hop: dropdown is disabled");
		const path = local::location("dropdown");
		const fd = local::dial(path);
		if (fd >= 0) {
			rt::close(fd)!;
			free(path);
			return;
		};
		dropdown = local::listen(path);
		display::percent = cfg.percent;
	};
	const code = run(args, cfg, overrides);
	if (dropdown.fd >= 0) local::close(&dropdown);
	os::exit(code);
};

fn run(args: []str, cfg: config::settings, overrides: []str) int = {
	input::settings = &cfg;
	render::shown = cfg.enabled[0] && cfg.visible;
	render::marks = cfg.enabled[2] && cfg.marks;
	locale(0, c::nulstr("C.UTF-8\0"));
	render::open(cfg.font, cfg.points);
	defer render::close();
	render::pad = cfg.padding;
	display::w = 100 * render::cw + 2 * render::pad;
	display::h = 30 * render::ch + 2 * render::pad;
	if (display::percent > 0) display::h = display::dropdownheight();
	const fd = display::connect(cfg.decorations, cfg.title);
	if (fd < 0) fmt::fatal("hop: cannot connect to Wayland with xdg-shell");
	defer display::close();
	for (!display::configured) {
		if (display::dispatch() < 0 || display::closed) return 1;
	};
	let scale = display::scale;
	if (scale != 1) {
		render::close();
		render::open(cfg.font, cfg.points * scale);
		render::pad = cfg.padding * scale;
	};
	let s = terminal::create(cells(display::w, render::cw, 1024),
		cells(display::h - display::inset() - render::barheight(&cfg), render::ch, 512), cfg.history);
	let p = if (session == "") pty::start(args, s.w, s.h) else local::attach(session, s.w, s.h);
	let other: nullable *terminal::screen = null;
	let spare = pty::child { fd = -1, watch = -1, ... };
	let ratio = 50;
	let from = -1, to = -1;
	let gone = false, backgroundgone = false;
	input::configure(s, &cfg);
	defer render::stopgit();
	render::metadata(&cfg, s, &p);
	signal::ignore(signal::sig::PIPE);
	signal::block(signal::sig::TERM, signal::sig::INT, signal::sig::HUP, signal::sig::USR1);
	const signals = signal::signalfd(signal::sig::TERM, signal::sig::INT,
		signal::sig::HUP, signal::sig::USR1)!;
	defer io::close(signals)!;
	input::init(s, &p);
	defer input::close();
	let points = cfg.points;
	let buf: [16384]u8 = [0...];
	let redraw = true;
	let blink = input::now() + 500000000;
	let bellend = 0i64;
	for (true) {
		let action = input::action;
		input::action = 0;
		if (action == 24) break;
		if (display::closed) {
			if (other == null) break;
			display::closed = false;
			input::endview(s);
			input::cancelsearch();
			input::confirm = true;
			input::windowclose = true;
			render::overlay = "Close both panes? Enter / Esc";
			redraw = true;
			action = 0;
		};
		if (action == 15 && p.remote) action = 21;
		if (action == 16 && !p.remote) {
			if (config::custom == "") pty::window(["/proc/self/exe", "-o", "burrow=true", "--burrow", "default"])
			else pty::window(["/proc/self/exe", "--config", config::custom, "-o", "burrow=true", "--burrow", "default"]);
		};
		if (action == 17) {
			if (dropdown.fd >= 0) display::dropdown(cfg.title)
			else if (config::custom != "") pty::window(["/proc/self/exe", "--config", config::custom, "-o", "dropdown=true", "--toggle-dropdown"])
			else pty::window(["/proc/self/exe", "-o", "dropdown=true", "--toggle-dropdown"]);
		};
		if (backgroundgone && other != null) {
			pty::finish(&spare);
			terminal::destroy(other as *terminal::screen);
			other = null;
			spare = pty::child { fd = -1, watch = -1, ... };
			backgroundgone = false;
			render::split = false;
			render::second = false;
			display::resized = true;
			display::refresh();
		};
		if (gone && other == null) break;
		if (action == 14 && !p.remote && (pty::busy(&p) || p.command)) {
			input::confirm = true;
			input::windowclose = false;
			render::overlay = "Close active job? Enter / Esc";
			redraw = true;
			action = 0;
		};
		if (gone || action == 14 || action == 21) {
			if (other == null) break;
			input::endview(s);
			pty::finish(&p);
			terminal::destroy(s);
			s = other as *terminal::screen;
			p = spare;
			other = null;
			spare = pty::child { fd = -1, watch = -1, ... };
			render::first = from;
			render::last = to;
			render::split = false;
			render::second = false;
			gone = false;
			input::switchpane(s, &p);
			display::resized = true;
		} else if (action >= 10 && action <= 13) {
			if (other == null && action <= 11) {
				render::below = action == 11;
				render::split = true;
				ratio = 50;
				let next = terminal::create(s.w, s.h, cfg.history);
				input::configure(next, &cfg);
				other = next;
				spare = pty::start([], s.w, s.h);
				from = -1;
				to = -1;
			};
			if (other != null) {
				input::endview(s);
				const prev = s, proc = p;
				s = other as *terminal::screen;
				p = spare;
				other = prev;
				spare = proc;
				const a = render::first, b = render::last;
				render::first = from;
				render::last = to;
				from = a;
				to = b;
				render::second = !render::second;
				input::switchpane(s, &p);
				display::resized = true;
			};
		} else if (action == 22 || action == 23) {
			if (action == 22 && ratio > 15) ratio -= 5;
			if (action == 23 && ratio < 85) ratio += 5;
			display::resized = true;
			display::refresh();
		};
		if (input::reload) {
			input::reload = false;
			const old = cfg;
			if (config::load(&cfg, overrides)) {
				pty::shellpath = cfg.shell;
				render::changed = true;
				if (!cfg.enabled[0]) render::shown = false
				else if (!old.enabled[0] || cfg.visible != old.visible ||
						cfg.visibility & 1 != old.visibility & 1) render::shown = cfg.visible;
				if (!cfg.enabled[5]) render::zen = false;
				input::configure(s, &cfg);
				if (other != null) {
					render::split = cfg.enabled[8];
					input::configure(other as *terminal::screen, &cfg);
					terminal::historylimit(other as *terminal::screen, cfg.history);
				};
				if (!cfg.enabled[2]) render::marks = false
				else if (!old.enabled[2] || cfg.marks != old.marks ||
						cfg.visibility & 2 != old.visibility & 2) render::marks = cfg.marks;
				if ((input::mode == 8 && !cfg.enabled[6]) ||
					(input::mode == 9 && !cfg.enabled[7])) input::endview(s);
				display::reload(if (render::zen) "none" else cfg.decorations, cfg.title);
				terminal::historylimit(s, cfg.history);
				render::cursoron = true;
				scale = 0;
				input::zoom = 100;
			};
		};
		let timeout = input::timer();
		if (render::shellcheck != 0) {
			const left = render::shellcheck - input::now();
			if (left <= 0) {
				render::shellcheck = 0;
				render::launched(&p, true);
				redraw = true;
			} else if (timeout < 0 || left < timeout) timeout = left;
		};
		if (s.bell || render::ringing) {
			const t = input::now();
			if (s.bell) bellend = t + 90000000;
			s.bell = false;
			if (render::ringing != (t < bellend)) {
				render::ringing = t < bellend;
				display::refresh();
				redraw = true;
			};
			if (t < bellend && (timeout < 0 || timeout > bellend - t))
				timeout = bellend - t;
		};
		if (cfg.blink && s.visible && s.view == 0) {
			const t = input::now();
			if (t >= blink) {
				blink = t + 500000000;
				render::cursoron = !render::cursoron;
				s.dirty[s.cur.y] = 3;
				redraw = true;
			};
			if (timeout < 0 || timeout > blink - t) timeout = blink - t;
		};
		if (input::spawn) {
			input::spawn = false;
			pty::window(["/proc/self/exe"]);
		};
		if (input::zoom != 0 || scale != display::scale) {
			const n = if (input::zoom == 100) cfg.points else points + input::zoom;
			input::zoom = 0;
			if ((n >= 5 && n <= 72 && n != points) || scale != display::scale) {
				if (n >= 5 && n <= 72) points = n;
				scale = display::scale;
				render::pad = cfg.padding * scale;
				render::close();
				render::open(cfg.font, points * scale);
				display::resized = true;
				display::refresh();
			};
		};
		if (input::redraw) {
			input::redraw = false;
			redraw = true;
		};
		if (display::resized) {
			display::resized = false;
			const height = display::h - display::inset() - render::barheight(&cfg);
			render::ox = 0;
			render::oy = 0;
			if (other != null && render::split) {
				const extent = if (render::below) height else display::w;
				render::divider = extent * ratio / 100;
				if (render::divider < 1) render::divider = 1;
				if (render::second) {
					if (render::below) render::oy = render::divider
					else render::ox = render::divider;
				};
				fit(other as *terminal::screen, &spare, !render::second, height);
				display::refresh();
			};
			fit(s, &p, render::second, height);
			input::syncview(s);
			redraw = true;
		};
		if (s.changed) {
			display::title(&s.title[0]);
			s.changed = false;
		};
		if (render::changed || s.prompt) render::metadata(&cfg, s, &p);
		if (redraw) match (display::acquire()) {
		case null => void;
		case let b: *display::slot =>
			render::paint(b, s, &cfg);
			if (other != null && render::split) render::other(b, other as *terminal::screen, &cfg);
			display::present(b);
			redraw = false;
		};
		const pending = display::flush();
		if (pending < 0) break;
		if (len(s.reply) > 0) {
			pty::enqueue(&p, s.reply);
			s.reply = s.reply[..0];
		};
		pty::flush(&p);
		if (other != null) {
			const bg = other as *terminal::screen;
			if (len(bg.reply) > 0) {
				pty::enqueue(&spare, bg.reply);
				bg.reply = bg.reply[..0];
			};
			pty::flush(&spare);
		};
		let fds = [
			poll::pollfd { fd = fd, events = readable, ... },
			poll::pollfd { fd = pty::source(&p), events = readable, ... },
			poll::pollfd { fd = p.watch, events = readable, ... },
			poll::pollfd { fd = input::reader, events = readable, ... },
			poll::pollfd { fd = input::writer, events = writable, ... },
			poll::pollfd { fd = signals, events = readable, ... },
			// Consume the one-shot Git result after its writer has closed.
			poll::pollfd { fd = render::gitfd, events = 0, ... },
			poll::pollfd { fd = pty::source(&spare), events = readable, ... },
			poll::pollfd { fd = spare.watch, events = readable, ... },
			poll::pollfd { fd = dropdown.fd, events = readable, ... },
			poll::pollfd { fd = if (len(p.queue) > 0) p.fd else -1, events = writable, ... },
			poll::pollfd { fd = if (len(spare.queue) > 0) spare.fd else -1, events = writable, ... },
		];
		if (pending > 0) fds[0].events |= writable;
		if (poll::poll(fds, timeout) is poll::error) continue;
		if (fds[9].revents != 0) {
			const client = local::accept(dropdown.fd);
			if (client >= 0) {
				rt::close(client)!;
				input::action = 17;
			};
		};
		if (fds[6].revents != 0) {
			render::finishgit();
			redraw = true;
		};
		if (fds[5].revents != 0) {
			const event = signal::read(signals)!;
			if (event.signo != signal::sig::USR1) break;
			input::reload = true;
		};
		if (fds[3].revents != 0) input::readclip();
		if (fds[4].revents != 0) input::writeclip();
		if (fds[0].revents & wake != 0 && display::dispatch() < 0) break;
		if (fds[1].revents & wake != 0 || fds[2].revents != 0) {
			for (let i = 0; i < 16; i += 1) {
				const n = pty::read(pty::source(&p), buf);
				if (n <= 0) {
					if (n < 0 || fds[2].revents != 0) gone = true;
					break;
				};
				if (i == 0) render::launched(&p);
				terminal::feed(s, buf[..n]);
				input::syncview(s);
				redraw = true;
			};
		};
		if (other != null && (fds[7].revents & wake != 0 || fds[8].revents != 0)) {
			for (let i = 0; i < 16; i += 1) {
				const n = pty::read(pty::source(&spare), buf);
				if (n <= 0) {
					if (n < 0 || fds[8].revents != 0) backgroundgone = true;
					break;
				};
				terminal::feed(other as *terminal::screen, buf[..n]);
				redraw = true;
			};
		};
	};
	if (other != null) {
		terminal::destroy(other as *terminal::screen);
		pty::finish(&spare);
	};
	terminal::destroy(s);
	return pty::finish(&p);
};

fn fit(s: *terminal::screen, p: *pty::child, second: bool, height: int) void = {
	let x = display::w, y = height;
	if (render::split) {
		if (render::below) y = if (second) height - render::divider else render::divider
		else x = if (second) x - render::divider else render::divider;
	};
	const w = cells(x, render::cw, 1024), h = cells(y, render::ch, 512);
	if (w != s.w || h != s.h) {
		terminal::resize(s, w, h);
		pty::dimensions(p.fd, w, h);
	};
};

fn cells(pixels: int, unit: int, limit: int) size = {
	const n = (pixels - 2 * render::pad) / unit;
	return if (n < 1) 1 else if (n > limit) limit: size else n: size;
};
