use config;
use display;
use fmt;
use os;
use path;
use pty;
use rt;
use strings;
use terminal;
use types::c;

export let shown: bool = false;
export let zen: bool = false;
export let changed: bool = false;
export let barpad: int = 0;
export let statusheight: int = 0;
export let gitfd: int = -1;
let worker: rt::pid_t = 0;
let cwd: str = "";
let shell: str = "";
let current: rt::pid_t = 0;
export let shellcheck: i64 = 0;
let branch: str = "";
let output: [1024]u8 = [0...];

export fn barheight(cfg: *config::settings) int = {
	let h = cfg.height * display::scale;
	if (h < ch) h = ch;
	if (zen || !shown || display::h - display::inset() < h + ch + 2 * pad) h = 0;
	barpad = if (cfg.top) h else 0;
	statusheight = h;
	return h;
};

@symbol("execv") fn execv(file: *const c::char, args: *nullable *const c::char) int;

fn git(dir: str) void = {
	let fds: [2]int = [0...];
	if (rt::pipe2(&fds, rt::O_CLOEXEC | rt::O_NONBLOCK) is rt::errno) return;
	defer rt::close(fds[1])!;
	match (rt::fork()) {
	case void =>
		if (rt::chdir(dir) is rt::errno) rt::exit(1);
		rt::dup2(fds[1], 1)!;
		rt::close(2): void;
		const bin = c::nulstr("/usr/bin/git\0");
		let args: [6]nullable *const c::char = [bin, c::nulstr("symbolic-ref\0"),
			c::nulstr("--quiet\0"), c::nulstr("--short\0"), c::nulstr("HEAD\0"), null];
		execv(bin, &args[0]);
		rt::exit(1);
	case let id: rt::pid_t => worker = id; gitfd = fds[0];
	case rt::errno => rt::close(fds[0])!;
	};
};

fn reap() void = {
	rt::close(gitfd)!;
	gitfd = -1;
	for (true) match (rt::wait4(worker, null, 0, null)) {
	case let e: rt::errno => if (e != rt::EINTR) break;
	case => break;
	};
};

export fn finishgit() void = {
	branch = "";
	match (rt::read(gitfd, &output[0], len(output))) {
	case let n: size =>
		if (n > 0 && output[n - 1] == 10) match (strings::fromutf8(output[..n - 1])) {
		case let name: str => branch = name;
		case => void;
		};
	case => void;
	};
	reap();
};

export fn stopgit() void = {
	if (gitfd >= 0) {
		rt::kill(worker, rt::SIGKILL): void;
		reap();
	};
	if (cwd != "") free(cwd);
	if (shell != "") free(shell);
	cwd = "";
	shell = "";
	current = 0;
	shellcheck = 0;
	branch = "";
};

fn link(pid: rt::pid_t, name: str) str = {
	let b: [96]u8 = [0...];
	return match (os::readlink(fmt::bsprintf(b, "/proc/{}/{}", pid: int, name)!)) {
	case let v: str => yield strings::dup(v)!;
	case => yield "";
	};
};

// A nested interactive shell takes the foreground process group. Keep
// the shell label when an ordinary foreground job (e.g. Vim) runs.
export fn launched(p: *pty::child, force: bool = false) void = {
	if (!shown || zen) return;
	let pid = pty::foreground(p);
	if (pid <= 0) pid = p.pid;
	if (!force && pid == current) return;
	const exe = link(pid, "exe");
	if (exe == "") return;
	const name = path::basename(exe);
	if (name == "hop") {
		free(exe);
		return;
	};
	current = pid;
	if (pid != p.pid && name != "bash" && name != "fish" && name != "zsh" &&
		name != "sh" && name != "dash" && name != "ksh" && name != "nu") {
		free(exe);
		if (shell == "") shell = link(p.pid, "exe");
		return;
	};
	if (shell != "") free(shell);
	shell = exe;
};

export fn metadata(cfg: *config::settings, s: *terminal::screen, p: *pty::child) void = {
	changed = false;
	s.prompt = false;
	stopgit();
	if ((!shown || zen) && s.dirlimit == 0) return;
	cwd = link(p.pid, "cwd");
	terminal::record(&s.dirs, s.dirlimit, cwd);
	if (!shown || zen) return;
	launched(p);
	if (cwd != "" && (strings::contains(cfg.left, "git") ||
			strings::contains(cfg.right, "git"))) git(cwd);
};

fn fields(s: *terminal::screen, order: str, buf: []rune) int = {
	let it = strings::tokenize(order, ",");
	let tmp: [64]u8 = [0...];
	let used = 0;
	for (let raw => strings::next_token(&it)) {
		const v = switch (strings::trim(raw)) {
		case "cwd" => yield cwd;
		case "git" => yield branch;
		case "shell" => yield if (shell != "") path::basename(shell) else "";
		case "exit" => yield if (s.completed) fmt::bsprintf(tmp, "exit {}", s.result)! else "";
		case "duration" => yield if (s.elapsed > 0) fmt::bsprintf(tmp, "{}ms", s.elapsed / 1000000)! else "";
		case => yield "";
		};
		if (v == "") continue;
		if (used > 0 && used < len(buf): int) {
			buf[used] = ' ';
			used += 1;
		};
		let chars = strings::iter(v);
		for (let r => strings::next(&chars)) {
			if (used == len(buf): int) return used;
			if (r: u32 < 32 || r == '\x7f') continue;
			buf[used] = r;
			used += 1;
		};
	};
	return used;
};

fn label(b: *display::slot, x: int, y: int, text: []rune, col: u32) void = {
	for (let r .. text) {
		draw(b, x, y, r, 0, col, cw);
		x += cw;
	};
};

fn status(b: *display::slot, s: *terminal::screen, cfg: *config::settings) void = {
	const h = barheight(cfg);
	if (h == 0 || b.h < h + display::inset()) return;
	const y = if (cfg.top) display::inset() else b.h - h;
	const bg = if (cfg.theme == "onyx") cfg.bg else scale(cfg.bg, 224) | scale(cfg.fg, 32);
	rect(b, 0, y, b.w, h, 0xff000000 | bg);
	if (b.handle != null) display::damage(y, h);
	const width = (b.w - 2 * pad) / cw;
	if (width < 1) return;
	let l: [1024]rune = [' '...], r: [1024]rune = [' '...];
	const nl = fields(s, cfg.left, l), nr = fields(s, cfg.right, r);
	const right = if (nr > width) 0 else nr;
	const room = if (right > 0) width - right - 1 else width;
	const ty = y + (h - ch) / 2;
	if (room > 0) {
		const start = if (nl > room) nl - room else 0;
		if (start > 0) l[start] = '…';
		label(b, pad, ty, l[start..nl], cfg.fg);
	};
	label(b, b.w - pad - right * cw, ty, r[..right], cfg.fg);
};

export let marks: bool = false;
export let overlay: str = "";

fn extras(b: *display::slot, s: *terminal::screen, cfg: *config::settings) void = {
	const top = display::inset() + barpad + oy + pad;
	if (!zen && marks && !s.alt && pad >= 2) {
		const base = s.serial - s.view;
		for (let m .. s.marks) {
			if (m.row < base || m.row >= base + s.h) continue;
			const y = top + (m.row - base): int * ch + ch / 3;
			const col: u32 = if (m.result < 0) 0xff999999 else
				if (m.result == 0) 0xff8de5a1 else 0xffff6868;
			if (cfg.theme == "onyx") {
				// Dot, line and double dot distinguish unknown, success and failure.
				rect(b, ox, y, 2, if (m.result == 0) ch / 3 else 2, 0xffffffff);
				if (m.result > 0) rect(b, ox, y + ch / 4, 2, 2, 0xffffffff);
			} else rect(b, ox, y, 2, ch / 3, col);
			if (b.handle != null) display::damage(y, ch / 3);
		};
	};
	if (overlay == "") return;
	const y = top + (s.h: int - 1) * ch;
	rect(b, ox, y, s.w: int * cw + 2 * pad, ch, if (cfg.theme == "onyx") 0xff000000 else 0xff303030);
	let x = ox + pad;
	let it = strings::iter(overlay);
	for (let r => strings::next(&it)) {
		if (x + cw > ox + pad + s.w: int * cw) break;
		draw(b, x, y, r, 0, 0xffffff, cw);
		x += cw;
	};
	if (b.handle != null) display::damage(y, ch);
};
