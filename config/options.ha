use fmt;
use strings;

export const features: [11]str = ["minimal-status-bar", "", "command-marks",
	"jump", "trail", "zen", "quick-copy", "peek", "splits", "burrow", "dropdown"];
export const names: [20]str = ["status-bar", "reload", "command-marks",
	"prev-command", "next-command", "jump", "trail", "zen", "quick-copy",
	"peek", "split-right", "split-below", "next-pane", "prev-pane",
	"close-pane", "detach", "attach", "dropdown", "copy", "paste"];
const group: [20]size = [0,1,2,2,2,3,4,5,6,7,8,8,8,8,8,9,9,10,1,1];

fn chord(v: str) u32 = {
	if (len(v) > 64) return 0;
	let b: [64]u8 = [0...];
	let i = 0z;
	for (let x .. strings::toutf8(v)) {
		if (x > 127) return 0;
		b[i] = if (x >= 97 && x <= 122) x - 32 else x;
		i += 1;
	};
	let parts = strings::tokenize(strings::fromutf8_unsafe(b[..i]), "+");
	let mods = 0u32, key = 0u32;
	for (let p => strings::next_token(&parts)) {
		const t = strings::trim(p);
		if (key != 0) return 0;
		switch (t) {
		case "CTRL", "CONTROL" => mods |= 0x10000;
		case "SHIFT" => mods |= 0x20000;
		case "ALT" => mods |= 0x40000;
		case "UP" => key = 0xff52;
		case "DOWN" => key = 0xff54;
		case "LEFT" => key = 0xff51;
		case "RIGHT" => key = 0xff53;
		case "SPACE" => key = 32;
		case "NONE" => if (mods != 0) return 0 else key = 0xffffffff;
		case =>
			if (len(t) == 1) key = strings::toutf8(t)[0]: u32
			else if (strings::hasprefix(t, "F")) {
				const n = number(strings::trimprefix(t, "F"), 1, 12);
				if (n < 1) return 0;
				key = 0xffbd + n: u32;
			} else return 0;
		};
	};
	return if (key == 0) 0 else mods | key;
};

export fn validate(cfg: *settings, file: str) bool = {
	let fg = 0xffffffu32, bg = 0u32, cursor = 0xffffffu32, selection = 0x404040u32;
	switch (cfg.theme) {
	case "onyx" => selection = cfg.fg;
	case "meadow" => cursor = 0x8de5a1; selection = 0x263b30;
	case "paper" => bg = 0xfaf9f5; fg = 0x191919; cursor = fg; selection = 0xc5d9ec;
	case "amber" => fg = 0xffbf55; cursor = fg; selection = 0x50300a;
	case "phosphor" => fg = 0x60ff78; cursor = fg; selection = 0x123b1a;
	case "bunix" => cursor = 0x94cfff; selection = 0x27344d;
	case => void;
	};
	if (cfg.explicit & 1 == 0) cfg.bg = bg;
	if (cfg.explicit & 2 == 0) cfg.fg = fg;
	if (cfg.explicit & 4 == 0) cfg.cursor = cursor;
	if (cfg.explicit & 8 == 0) cfg.cursor_text = bg;
	if (cfg.explicit & 16 == 0) cfg.selection = selection;
	cfg.keys = [0...];
	for (let i = 0z; i < len(names); i += 1) {
		if (!cfg.enabled[group[i]]) continue;
		const k = chord(cfg.bindings[i]);
		if (k == 0xffffffff) continue;
		if (k & 0xffff == 0xffc8 || k & 0x3ffff == 0x3004e ||
			(k & 0x10000 != 0 && (k & 0xffff == 43 || k & 0xffff == 61 ||
				k & 0xffff == 45 || k & 0xffff == 48)) ||
			(cfg.enabled[8] && k >= 0x5ff51 && k <= 0x5ff54)) {
			fmt::errorfln("{}:{}: reserved key {}", file, cfg.origins[i], cfg.bindings[i])!;
			return false;
		};
		for (let j = 0z; j < i; j += 1) {
			if (cfg.keys[j] != k) continue;
			const a = if (cfg.origins[i] > 0) i else j;
			const b = if (a == i) j else i;
			fmt::errorfln("{}:{}: bind-{} conflicts with bind-{} (line {})",
				file, cfg.origins[a], names[a], names[b], cfg.origins[b])!;
			return false;
		};
		cfg.keys[i] = k;
	};
	return true;
};

fn option(cfg: *settings, key: str, v: str, line: int) bool = {
	if (strings::hasprefix(key, "bind-")) {
		const name = strings::trimprefix(key, "bind-");
		for (let i = 0z; i < len(names); i += 1) {
			if (names[i] != name) continue;
			if (chord(v) == 0) return false;
			cfg.bindings[i] = v;
			cfg.origins[i] = line;
			return true;
		};
		return false;
	};
	switch (key) {
	case "theme" =>
		switch (v) {
		case "onyx", "meadow", "paper", "amber", "phosphor", "bunix" => cfg.theme = v;
		case => return false;
		};
	case "status-bar-position" =>
		if (v != "top" && v != "bottom") return false;
		cfg.top = v == "top";
	case "status-bar-left", "status-bar-right" =>
		if (len(v) > 128) return false;
		let fields = strings::tokenize(v, ",");
		for (let f => strings::next_token(&fields)) switch (strings::trim(f)) {
		case "cwd", "git", "shell", "exit", "duration", "none" => void;
		case => return false;
		};
		if (key == "status-bar-left") cfg.left = v else cfg.right = v;
	case "jump-limit", "trail-limit", "status-bar-height", "dropdown-height-percent" =>
		const n = number(v, 0, 4096);
		if (n < 0) return false;
		switch (key) {
		case "jump-limit" => cfg.jump = n;
		case "trail-limit" => cfg.trail = n;
		case "status-bar-height" =>
			if (n < 1 || n > 256) return false;
			cfg.height = n;
		case =>
			if (n < 1 || n > 100) return false;
			cfg.percent = n;
		};
	case =>
		if (v != "true" && v != "false") return false;
		const on = v == "true";
		if (key == "status-bar-visible") {
			cfg.visible = on;
			cfg.visibility |= 1;
		} else if (key == "command-marks-visible") {
			cfg.marks = on;
			cfg.visibility |= 2;
		} else {
			for (let i = 0z; i < len(features); i += 1) {
				if (features[i] == "" || features[i] != key) continue;
				cfg.enabled[i] = on;
				return true;
			};
			return false;
		};
	};
	return true;
};

export fn list(cfg: *settings, all: bool) void = {
	if (all) {
		fmt::println("# Onyx colors; uncomment to lock individual values across themes.\n# background=#000000\n# foreground=#FFFFFF\n# cursor=#FFFFFF\n# cursor-text=#000000\n# selection=#FFFFFF")!;
		fmt::println("shell=/bin/bash\nfont=monospace\nfont-size=12\npadding=4\nscrollback=10000\ndecorations=auto\ntitle=hop\ntheme=onyx\ncursor-style=bar\ncursor-blink=true\nopacity=1\nstatus-bar-visible=false\nstatus-bar-position=bottom\nstatus-bar-height=18\nstatus-bar-left=cwd,git\nstatus-bar-right=shell,exit,duration\ncommand-marks-visible=false\njump-limit=100\ntrail-limit=500\ndropdown-height-percent=45")!;
		for (let i = 0z; i < len(features); i += 1)
			if (features[i] != "") fmt::printfln("{}={}", features[i], cfg.enabled[i])!;
	} else {
		fmt::println("fullscreen=F11\nnew-window=Ctrl+Shift+N\nzoom=Ctrl+Plus,Ctrl+Minus,Ctrl+0\nscroll=Shift+PageUp,Shift+PageDown")!;
		if (cfg.enabled[8]) fmt::println("resize-pane=Ctrl+Alt+Arrows")!;
	};
	for (let i = 0z; i < len(names); i += 1)
		if (all || cfg.keys[i] != 0) fmt::printfln("bind-{}={}", names[i], cfg.bindings[i])!;
};
