fn sgr(c: *cell, args: []size) void = {
	for (let i = 0z; i < len(args); i += 1) {
		const a = args[i]: u32;
		switch (a) {
		case 0 => *c = blank;
		case 1 => c.flags |= bold;
		case 2 => c.flags |= faint;
		case 3 => c.flags |= italic;
		case 4 => c.flags |= underline;
		case 7 => c.flags |= inverse;
		case 8 => c.flags |= hidden;
		case 9 => c.flags |= strike;
		case 22 => c.flags &= ~(bold | faint);
		case 23 => c.flags &= ~italic;
		case 24 => c.flags &= ~underline;
		case 27 => c.flags &= ~inverse;
		case 28 => c.flags &= ~hidden;
		case 29 => c.flags &= ~strike;
		case 39 => c.fg = defaultfg;
		case 49 => c.bg = defaultbg;
		case 38, 48 =>
			if (i + 2 >= len(args)) return;
			let col: u32 = 0;
			if (args[i + 1] == 5) {
				i += 2;
				if (args[i] > 255) continue;
				col = args[i]: u32;
			} else if (args[i + 1] == 2 && i + 4 < len(args)) {
				i += 4;
				if ((args[i - 2] | args[i - 1] | args[i]) > 255) continue;
				col = rgb | (args[i - 2]: u32 << 16) |
					(args[i - 1]: u32 << 8) | args[i]: u32;
			} else return;
			if (a == 38) c.fg = col else c.bg = col;
		case =>
			if (a >= 30 && a <= 37) c.fg = a - 30
			else if (a >= 40 && a <= 47) c.bg = a - 40
			else if (a >= 90 && a <= 97) c.fg = a - 82
			else if (a >= 100 && a <= 107) c.bg = a - 92;
		};
	};
};
