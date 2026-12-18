use fmt;
use strings;
use terminal;
use time;

export fn main() void = {
	const line = strings::toutf8("\x1b[32mhop\x1b[0m: the quick brown fox jumps over the lazy dog. 0123456789\r\n");
	const rounds = 250000z;
	let s = terminal::create(100, 30, 10000);
	defer terminal::destroy(s);
	const start = time::now(time::clock::MONOTONIC);
	for (let i = 0z; i < rounds; i += 1) terminal::feed(s, line);
	const elapsed = time::diff(start, time::now(time::clock::MONOTONIC));
	assert(s.count == 10000 && s.lines[28][0].ch == 'h');
	fmt::printfln("core: {} bytes, {} lines in {} ms ({} MiB/s)",
		len(line) * rounds, rounds, elapsed / 1000000,
		(len(line) * rounds): i64 * 1000000000 / elapsed / 1048576)!;
};
