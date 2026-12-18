use fmt;
use fs;
use net;
use net::unix;
use os;
use pty;
use rt;
use strings;
use unix::poll;
use unix::signal;

def readable: i16 = poll::event::POLLIN;
def writable: i16 = poll::event::POLLOUT;
def broken: i16 = poll::event::POLLHUP | poll::event::POLLERR;
def capacity: size = 65536;

fn valid(name: str) bool = {
	if (len(name) == 0 || len(name) > 32) return false;
	for (let b .. strings::toutf8(name)) {
		if ((b < 48 || b > 57) && (b < 65 || b > 90) &&
			(b < 97 || b > 122) && b != 45 && b != 95) return false;
	};
	return true;
};

fn sessionpath(name: str) str = {
	if (!valid(name)) fmt::fatal("hop: invalid session name");
	const key = strings::concat("burrow-", name)!;
	defer free(key);
	return location(key);
};

fn transfer(fd: int, p: *pty::child) bool = {
	let msg = net::newmsg();
	defer net::finish(&msg);
	let data: [4]u8 = [0...];
	const pid = p.pid: u32;
	for (let i = 0z; i < 4; i += 1) data[i] = (pid >> (i * 8): u32): u8;
	net::addvector(&msg, data)!;
	unix::addfiles(&msg, p.fd)!;
	return match (net::sendmsg(fd, &msg)) {
	case let n: size => yield n == 4;
	case => yield false;
	};
};

// Only the owner reads the master. The GUI receives a duplicate for
// keyboard writes and TIOCSWINSZ; its socket carries the live output.
fn serve(ep: *endpoint, args: []str) void = {
	defer close(ep);
	signal::ignore(signal::sig::PIPE);
	let p = pty::start(args, 100, 30);
	defer pty::finish(&p);
	let ring: [capacity]u8 = [0...];
	let end = 0z, sent = 0z;
	let viewer = -1;
	defer if (viewer >= 0) rt::close(viewer)!;
	for (true) {
		let fds = [
			poll::pollfd { fd = ep.fd, events = readable, ... },
			poll::pollfd { fd = p.fd, events = readable, ... },
			poll::pollfd { fd = viewer, events = readable, ... },
			poll::pollfd { fd = p.watch, events = readable, ... },
		];
		if (sent < end) fds[2].events |= writable;
		if (viewer >= 0 && end - sent >= capacity) fds[1].fd = -1;
		if (poll::poll(fds, -1) is poll::error) continue;
		if (fds[2].revents & (broken | readable) != 0) {
			rt::close(viewer)!;
			viewer = -1;
		};
		if (viewer >= 0 && fds[2].revents & writable != 0) {
			const at = sent % capacity;
			const n = if (end - sent > capacity - at) capacity - at else end - sent;
			match (rt::write(viewer, &ring[at], n)) {
			case let written: size => sent += written;
			case let e: rt::errno =>
				if (e != rt::EAGAIN && e != rt::EINTR) {
					rt::close(viewer)!;
					viewer = -1;
				};
			};
		};
		if (fds[1].revents != 0) {
			const at = end % capacity;
			let n = capacity - at;
			if (viewer >= 0 && n > capacity - (end - sent)) n = capacity - (end - sent);
			const got = pty::read(p.fd, ring[at..at + n]);
			if (got < 0) return;
			end += got: size;
		} else if (fds[3].revents != 0 && (viewer < 0 || sent == end)) return;
		if (fds[0].revents == 0) continue;
		const client = accept(ep.fd);
		if (client < 0) continue;
		let wait = [poll::pollfd { fd = client, events = readable, ... }];
		let command: u8 = 0;
		if (poll::poll(wait, 250000000) is uint && wait[0].revents != 0)
			_ = rt::read(client, &command, 1);
		if (command == 65 && viewer < 0 && transfer(client, &p)) {
			viewer = client;
			sent = if (end > capacity) end - capacity else 0;
			continue;
		};
		if (command == 63 || command == 83) _ = rt::write(client, &command, 1);
		rt::close(client)!;
		if (command == 83) return;
	};
};

export fn start(name: str, args: []str) void = {
	let ep = listen(sessionpath(name));
	match (rt::fork()) {
	case void =>
		rt::setsid()!;
		const nullfd = rt::open("/dev/null", rt::O_RDWR, 0)!;
		for (let i = 0; i < 3; i += 1) rt::dup2(nullfd, i)!;
		if (nullfd > 2) rt::close(nullfd)!;
		serve(&ep, args);
		rt::exit(0);
	case rt::errno => close(&ep); fmt::fatal("hop: cannot start owner");
	case rt::pid_t =>
		rt::close(ep.fd)!;
		rt::close(ep.lock)!;
		free(ep.path);
	};
};

export fn attach(name: str, w: size, h: size) pty::child = {
	const path = sessionpath(name);
	defer free(path);
	const fd = dial(path);
	if (fd < 0) fmt::fatal("hop: no such session");
	let msg = net::newmsg();
	defer net::finish(&msg);
	let data: [4]u8 = [65, 0...];
	rt::write(fd, &data[0], 1)!;
	unix::allocfiles(&msg, 1)!;
	net::addvector(&msg, data)!;
	const n = net::recvmsg(fd, &msg)!;
	const files = unix::recvfiles(&msg, 1);
	if (n != 4 || len(files) != 1) fmt::fatal("hop: session already attached or unavailable");
	let pid = 0u32;
	for (let i = 0z; i < 4; i += 1) pid |= (data[i]: u32 << (i * 8): u32);
	rt::fcntl(files[0], rt::F_SETFD, 1)!;
	rt::fcntl(fd, rt::F_SETFL, rt::O_NONBLOCK)!;
	pty::dimensions(files[0], w, h);
	return pty::child { fd = files[0], stream = fd, remote = true,
		pid = pid: rt::pid_t, watch = -1, ... };
};

export fn control(name: str, stop: bool) bool = {
	const path = sessionpath(name);
	defer free(path);
	const fd = dial(path);
	if (fd < 0) return false;
	defer rt::close(fd)!;
	let command: u8 = if (stop) 83 else 63;
	if (rt::write(fd, &command, 1) is rt::errno) return false;
	return match (rt::read(fd, &command, 1)) {
	case let n: size => yield n == 1;
	case => yield false;
	};
};

export fn list() void = {
	const dir = match (os::getenv("XDG_RUNTIME_DIR")) {
	case let dir: str => yield dir;
	case void => fmt::fatal("hop: XDG_RUNTIME_DIR required");
	};
	const entries = os::readdir(dir)!;
	defer fs::dirents_free(entries);
	for (let item .. entries) {
		if (!strings::hasprefix(item.name, "hop-burrow-") || !strings::hassuffix(item.name, ".sock")) continue;
		const name = strings::trimsuffix(strings::trimprefix(item.name, "hop-burrow-"), ".sock");
		if (valid(name) && control(name, false)) fmt::println(name)!;
	};
};
