use strings;
use unix::poll;

fn collect(p: *child, buf: []u8) size = {
	let total = 0z;
	for (true) {
		let fds = [poll::pollfd { fd = p.fd, events = 1, ... }];
		assert(poll::poll(fds, 3000000000)! > 0);
		const n = read(p.fd, buf[total..]);
		if (n < 0) return total;
		total += n: size;
	};
};

@test fn interactive() void = {
	let p = start(["sh", "-c", "read x; stty size; echo got:$x; exit 7"], 40, 10);
	dimensions(p.fd, 81, 25);
	enqueue(&p, strings::toutf8("hello\n"));
	flush(&p);
	let buf: [512]u8 = [0...];
	const n = collect(&p, buf);
	assert(finish(&p) == 7);
	assert(strings::contains(strings::fromutf8(buf[..n])!, "25 81\r\ngot:hello"));
};

@test fn large_output() void = {
	let p = start(["head", "-c", "1048576", "/dev/zero"], 80, 24);
	let buf = alloc([0u8...], 1048577)!;
	defer free(buf);
	assert(collect(&p, buf) == 1048576);
	assert(finish(&p) == 0);
};

@test fn partial_write() void = {
	let p = start(["sh", "-c", "stty raw -echo; echo READY; head -c 524288 | wc -c"], 80, 24);
	let buf: [128]u8 = [0...];
	let fds = [poll::pollfd { fd = p.fd, events = 1, ... }];
	assert(poll::poll(fds, 3000000000)! > 0);
	let used = 0z;
	for (used < 6) {
		const n = read(p.fd, buf[used..]);
		assert(n > 0);
		used += n: size;
	};
	assert(strings::fromutf8(buf[..used])! == "READY\n");
	let bytes = alloc([65u8...], 524288)!;
	defer free(bytes);
	enqueue(&p, bytes);
	fds[0].events = 4;
	for (len(p.queue) > 0) {
		assert(poll::poll(fds, 3000000000)! > 0);
		flush(&p);
	};
	const n = collect(&p, buf);
	assert(finish(&p) == 0 && strings::trim(strings::fromutf8(buf[..n])!) == "524288");
};

@test fn missing_command() void = {
	let p = start(["/nonexistent/hop-test-command"], 80, 24);
	let buf: [128]u8 = [0...];
	collect(&p, buf);
	assert(finish(&p) == 127);
};
@test fn configured_shell() void = {
	const old = shellpath;
	defer shellpath = old;
	// Avoid running the user's interactive startup files in the suite.
	shellpath = "/bin/false";
	let p = start([], 80, 24);
	let buf: [128]u8 = [0...];
	collect(&p, buf);
	assert(finish(&p) == 1);
	p = start(["/bin/true"], 80, 24);
	collect(&p, buf);
	assert(finish(&p) == 0);
};
