use fmt;
use fs;
use io;
use os;
use rt;
use types::c;
use unix::poll;
use unix::tty;
use unix::signal;

// Borrowed from the window's current settings. Existing PTYs keep their shell.
export let shellpath: str = "auto";

export fn window(args: []str) void = {
	match (rt::fork()) {
	case rt::errno => return;
	case let id: rt::pid_t =>
		for (true) match (rt::wait4(id, null, 0, null)) {
		case rt::pid_t => return;
		case let e: rt::errno => if (e != rt::EINTR) return;
		};
	case void =>
		rt::setsid()!;
		match (rt::fork()) {
		case void =>
			signal::reset(signal::sig::PIPE);
			signal::unblock(signal::sig::TERM, signal::sig::INT,
				signal::sig::HUP, signal::sig::USR1);
			execute(args);
		case => rt::exit(0);
		};
	};
};

@symbol("execvp") fn execvp(file: *const c::char, args: *nullable *c::char) int;
@symbol("setenv") fn setenv(key: *const c::char, val: *const c::char, replace: int) int;

export type child = struct {
	remote: bool, stream: int, command: bool,
	fd: int, pid: rt::pid_t, watch: int, queue: []u8, sent: size,
};

fn execute(args: []str) never = {
	let argv: []nullable *c::char = alloc([null...], len(args) + 1)!;
	for (let i = 0z; i < len(args); i += 1) argv[i] = c::fromstr(args[i])!;
	execvp(argv[0] as *c::char, &argv[0]);
	rt::exit(127);
};

fn launch(master: int, slave: int, args: []str) never = {
	signal::reset(signal::sig::PIPE);
	signal::unblock(signal::sig::TERM, signal::sig::INT,
		signal::sig::HUP, signal::sig::USR1);
	rt::close(master)!;
	rt::setsid()!;
	rt::ioctl(slave, rt::TIOCSCTTY, 0u64)!;
	for (let fd = 0; fd < 3; fd += 1) rt::dup2(slave, fd)!;
	if (slave > 2) rt::close(slave)!;
	setenv(c::nulstr("TERM\0"), c::nulstr("xterm-256color\0"), 1);
	setenv(c::nulstr("COLORTERM\0"), c::nulstr("truecolor\0"), 1);
	if (len(args) > 0) execute(args);
	if (shellpath != "auto") {
		const bin = c::fromstr(shellpath)!;
		setenv(c::nulstr("SHELL\0"), bin, 1);
		execute([shellpath]);
	};
	match (os::getenv("SHELL")) {
	case let shell: str =>
		if (shell != "") {
			let name = c::fromstr(shell)!;
			let v: [2]nullable *c::char = [name, null];
			execvp(name, &v[0]);
		};
	case void => void;
	};
	execute(["/bin/sh"]);
};

export fn foreground(p: *child) rt::pid_t = {
	let group = 0;
	if (rt::ioctl(p.fd, rt::TIOCGPGRP, &group: uintptr: u64) is rt::errno) return 0;
	return group: rt::pid_t;
};

export fn busy(p: *child) bool = foreground(p) != p.pid;

export fn dimensions(fd: int, w: size, h: size) void = {
	tty::set_winsize(fd, tty::ttysize {
		rows = h: u16, columns = w: u16,
	})!;
};

export fn start(args: []str, w: size, h: size) child = {
	const (master, slave) = match (tty::openpty()) {
	case let e: fs::error => fmt::fatalf("hop: openpty: {}", fs::strerror(e));
	case let pair: (io::file, io::file) => yield pair;
	};
	dimensions(master, w, h);
	rt::fcntl(master, rt::F_SETFL, rt::O_NONBLOCK)!;
	rt::fcntl(master, rt::F_SETFD, 1)!;
	const pid = match (rt::fork()) {
	case void => launch(master, slave, args);
	case let id: rt::pid_t => yield id;
	case rt::errno => fmt::fatal("hop: fork failed");
	};
	rt::close(slave)!;
	const watch = match (rt::pidfd_open(pid, 0)) {
	case let fd: int => yield fd;
	case rt::errno => yield -1;
	};
	return child { fd = master, pid = pid, watch = watch, command = len(args) > 0, ... };
};

// Positive count, zero for would-block, -1 for EOF or disconnected peer.
export fn read(fd: int, buf: []u8) int = {
	for (true) match (rt::read(fd, &buf[0], len(buf))) {
	case let n: size => return if (n == 0) -1 else n: int;
	case let e: rt::errno =>
		if (e == rt::EINTR) continue;
		return if (e == rt::EAGAIN) 0 else -1;
	};
};

export fn enqueue(p: *child, data: []u8) void = {
	if (len(p.queue) + len(data) <= 4194304) append(p.queue, data...)!;
};

export fn flush(p: *child) void = {
	for (p.sent < len(p.queue)) {
		match (rt::write(p.fd, &p.queue[p.sent], len(p.queue) - p.sent)) {
		case let n: size =>
			if (n == 0) return;
			p.sent += n;
		case let e: rt::errno =>
			if (e == rt::EINTR) continue;
			if (e == rt::EAGAIN) return;
			break;
		};
	};
	p.sent = 0;
	p.queue = p.queue[..0];
};

export fn finish(p: *child) int = {
	free(p.queue);
	rt::close(p.fd)!;
	if (p.remote) {
		rt::close(p.stream)!;
		return 0;
	};
	defer if (p.watch >= 0) rt::close(p.watch)!;
	let status = 0;
	for (let i = 0; true; i += 1) {
		if (i == 10) rt::kill(p.pid, rt::SIGKILL): void;
		match (rt::wait4(p.pid, &status, if (i < 10) rt::WNOHANG else 0, null)) {
		case let e: rt::errno =>
			if (e == rt::EINTR) continue;
			return 1;
		case let id: rt::pid_t =>
			if (id != 0) return if (status & 127 == 0)
				(status >> 8) & 255 else 128 + (status & 127);
		};
		let fds = [poll::pollfd { fd = p.watch, events = 1, ... }];
		if (poll::poll(fds, 20000000) is poll::error) continue;
	};
};

export fn source(p: *child) int = if (p.remote) p.stream else p.fd;
