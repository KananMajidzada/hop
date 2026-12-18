use fmt;
use fs;
use os;
use rt;
use strings;
use types::c;
use unix;

export type endpoint = struct {
	path: str, lock: int, fd: int,
};

export fn location(name: str) str = {
	const dir = match (os::getenv("XDG_RUNTIME_DIR")) {
	case let d: str => yield d;
	case void => fmt::fatal("hop: XDG_RUNTIME_DIR required");
	};
	const st = match (os::stat(dir)) {
	case let st: fs::filestat => yield st;
	case => fmt::fatal("hop: invalid runtime directory");
	};
	if (!strings::hasprefix(dir, "/") || !fs::isdir(st.mode) || st.uid != unix::geteuid() ||
			st.mode: uint & 0o077 != 0) fmt::fatal("hop: private runtime directory required");
	const path = strings::concat(dir, "/hop-", name, ".sock")!;
	if (len(path) >= rt::UNIX_PATH_MAX) fmt::fatal("hop: runtime path too long");
	return path;
};

fn address(path: str) rt::sockaddr = {
	let addr = rt::sockaddr { un = rt::sockaddr_un { sun_family = rt::AF_UNIX, ... } };
	c::fromstr_buf(path, addr.un.sun_path: []c::char)!;
	return addr;
};

fn verified(fd: int) int = {
	let cred: [3]uint = [0...];
	let n = size([3]uint): u32;
	if (rt::getsockopt(fd, rt::SOL_SOCKET, rt::SO_PEERCRED, &cred, &n) is int &&
			n == 12 && cred[1] == unix::geteuid()) return fd;
	rt::close(fd)!;
	return -1;
};

export fn dial(path: str) int = {
	let addr = address(path);
	const fd = rt::socket(rt::AF_UNIX: int, rt::SOCK_STREAM | rt::SOCK_CLOEXEC, 0)!;
	if (rt::connect(fd, &addr, size(rt::sockaddr_un): u32) is rt::errno) {
		rt::close(fd)!;
		return -1;
	};
	return verified(fd);
};

export fn listen(path: str) endpoint = {
	const file = strings::concat(path, ".lock")!;
	defer free(file);
	const lock = rt::open(file, rt::O_CREATE | rt::O_RDWR | rt::O_CLOEXEC | rt::O_NOFOLLOW, 0o600)!;
	if (rt::flock(lock, 6) is rt::errno) fmt::fatal("hop: session busy");
	match (os::stat(path)) {
	case let st: fs::filestat =>
		if (!fs::issocket(st.mode) || st.uid != unix::geteuid())
			fmt::fatal("hop: runtime path already in use");
		rt::unlink(path)!;
	case => void;
	};
	let addr = address(path);
	const fd = rt::socket(rt::AF_UNIX: int, rt::SOCK_STREAM | rt::SOCK_CLOEXEC | rt::SOCK_NONBLOCK, 0)!;
	rt::bind(fd, &addr, size(rt::sockaddr_un): u32)!;
	rt::chmod(path, 0o600)!;
	rt::listen(fd, 8)!;
	return endpoint { fd = fd, lock = lock, path = path };
};

export fn accept(fd: int) int = {
	return match (rt::accept4(fd, null, null, rt::SOCK_CLOEXEC | rt::SOCK_NONBLOCK)) {
	case let client: int => yield verified(client);
	case => yield -1;
	};
};

export fn close(ep: *endpoint) void = {
	rt::unlink(ep.path): void;
	rt::close(ep.fd)!;
	rt::close(ep.lock)!;
	free(ep.path);
};
