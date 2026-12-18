use errors;
use fmt;
use fs;
use io;
use os;
use strconv;
use strings;

// Keep the old strings until the new config has passed validation.
let banks: [2][65537]u8 = [[0...]...];
let bank: size = 0;
export let custom: str = "";

fn number(v: str, low: int, high: int) int = {
	match (strconv::stoi(v)) {
	case let n: int => if (n >= low && n <= high) return n;
	case => void;
	};
	return -1;
};

export fn apply(cfg: *settings, setting: str) bool = settingline(cfg, setting, 0);

fn settingline(cfg: *settings, setting: str, line: int) bool = {
	const (k, v) = strings::cut(setting, "=");
	const key = strings::trim(k), value = strings::trim(v);
	if (value == "" || strings::contains(value, '\0')) return false;
	switch (key) {
	case "shell" =>
		if (len(value) > 4095 || strings::contains(value, '\n', '\r')) return false;
		cfg.shell = value;
	case "decorations" =>
		switch (value) {
		case "auto", "server", "client", "none" => cfg.decorations = value;
		case => return false;
		};
	case "title" =>
		if (len(value) > 512 || strings::contains(value, '\n', '\r')) return false;
		cfg.title = value;
	case "font" =>
		if (len(value) > 256) return false;
		cfg.font = value;
	case "font-size" =>
		const n = number(value, 5, 72);
		if (n < 0) return false;
		cfg.points = n;
	case "padding" =>
		const n = number(value, 0, 128);
		if (n < 0) return false;
		cfg.padding = n;
	case "scrollback" =>
		const n = number(value, 0, 100000);
		if (n < 0) return false;
		cfg.history = n: size;
	case "cursor-style" =>
		if (value != "block" && value != "bar" && value != "underline") return false;
		cfg.style = value;
	case "cursor-blink" =>
		if (value != "true" && value != "false") return false;
		cfg.blink = value == "true";
	case "opacity" =>
		match (strconv::stof64(value)) {
		case let n: f64 =>
			if (!(n >= 0.0 && n <= 1.0)) return false;
			cfg.alpha = (n * 255.0 + 0.5): u32;
		case => return false;
		};
	case =>
		if (len(value) != 7 || !strings::hasprefix(value, "#")) return option(cfg, key, value, line);
		const hex = strings::fromutf8_unsafe(strings::toutf8(value)[1..]);
		for (let b .. strings::toutf8(hex)) {
			if ((b < 48 || b > 57) && (b < 65 || b > 70) &&
				(b < 97 || b > 102)) return false;
		};
		const col = strconv::stou32(hex, strconv::base::HEX)!;
		switch (key) {
		case "background", "bg" => cfg.bg = col; cfg.explicit |= 1;
		case "foreground", "fg" => cfg.fg = col; cfg.explicit |= 2;
		case "cursor" => cfg.cursor = col; cfg.explicit |= 4;
		case "cursor-text" => cfg.cursor_text = col; cfg.explicit |= 8;
		case "selection" => cfg.selection = col; cfg.explicit |= 16;
		case =>
			if (!strings::hasprefix(key, "color")) return false;
			const n = number(strings::fromutf8_unsafe(strings::toutf8(key)[5..]), 0, 15);
			if (n < 0) return false;
			cfg.palette[n] = col;
		};
	};
	return true;
};

fn parse(cfg: *settings, path: str, text: str) bool = {
	let valid = true;
	let lines = strings::tokenize(text, "\n");
	let lineno = 0;
	for (const raw => strings::next_token(&lines)) {
		lineno += 1;
		const line = strings::trim(raw);
		if (line == "" || strings::hasprefix(line, "#")) continue;
		if (!settingline(cfg, line, lineno)) {
			valid = false;
			const (key, _) = strings::cut(line, "=");
			fmt::errorfln("hop: {}:{}: invalid setting '{}'", path, lineno, key)!;
		};
	};
	return valid;
};

fn location() (str | void) = {
	if (custom != "") return strings::dup(custom)!;
	match (os::getenv("XDG_CONFIG_HOME")) {
	case let dir: str =>
		if (strings::hasprefix(dir, "/")) return strings::concat(dir, "/hop/config")!;
	case void => void;
	};
	match (os::getenv("HOME")) {
	case let home: str => return strings::concat(home, "/.config/hop/config")!;
	case void => return;
	};
};

export fn load(cfg: *settings, overrides: []str) bool = {
	let next = defaults;
	const path = match (location()) {
	case let p: str => yield p;
	case void => yield "";
	};
	defer if (path != "") free(path);
	if (path != "" && !readfile(&next, path)) return false;
	for (let o .. overrides) if (!apply(&next, o)) return false;
	if (!validate(&next, path)) return false;
	*cfg = next;
	bank = 1 - bank;
	return true;
};

fn readfile(cfg: *settings, path: str) bool = {
	let contents = banks[bank][..];
	const fd = match (os::open(path)) {
	case let f: io::file => yield f;
	case errors::noentry =>
		if (custom == "") return true;
		fmt::errorfln("hop: {}: not found", path)!;
		return false;
	case let e: fs::error =>
		fmt::errorfln("hop: {}: {}", path, fs::strerror(e))!;
		return false;
	};
	defer io::close(fd)!;
	let n = 0z;
	for (n < len(contents)) {
		match (io::read(fd, contents[n..])) {
		case io::EOF => break;
		case let z: size => n += z;
		case io::error => fmt::errorfln("hop: cannot read {}", path)!; return false;
		};
	};
	if (n == len(contents)) {
		fmt::errorfln("hop: {} exceeds 64 KiB", path)!;
		return false;
	};
	match (strings::fromutf8(contents[..n])) {
	case let text: str => return parse(cfg, path, text);
	case =>
		let line = 1;
		let start = 0z;
		for (let i = 0z; i < n; i += 1) {
			if (contents[i] != 10) continue;
			if (!(strings::fromutf8(contents[start..i]) is str)) break;
			line += 1;
			start = i + 1;
		};
		fmt::errorfln("hop: {}:{}: invalid UTF-8", path, line)!;
	};
	return false;
};

@test fn settings_file() void = {
	let cfg = defaults;
	parse(&cfg, "test", "# test\n  font-size = 18\n\nopacity=0.5\ncolor15=#12aB34\npadding=0\n");
	assert(cfg.points == 18 && cfg.alpha == 128 && cfg.palette[15] == 0x12ab34);
	assert(cfg.padding == 0 && cfg.font == "monospace");
	for (let line .. ["color16=#123456", "padding=-1", "opacity=nan",
		"foreground=#xyzzzz", "font-size=1000", "scrollback=9999999999999",
		"cursor-style=none", "font=", "background=#123", "invalid=42"])
		assert(!apply(&cfg, line));
	assert(cfg.points == 18 && cfg.padding == 0);
};
