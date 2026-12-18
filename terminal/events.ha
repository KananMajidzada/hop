use strings;

export type mark = struct { row: size, result: int };

fn trimlist(list: *[]str, limit: size) void = {
	for (len(*list) > limit) {
		free(list[0]);
		delete(list[0]);
	};
	if (limit == 0) {
		free(*list);
		*list = [];
	};
};

export fn limits(s: *screen, dirs: size, commands: size, marks: bool) void = {
	s.dirlimit = dirs;
	s.cmdlimit = commands;
	s.tracking = marks;
	trimlist(&s.dirs, dirs);
	trimlist(&s.commands, commands);
	if (!marks) {
		free(s.marks);
		s.marks = [];
	};
};

export fn record(list: *[]str, limit: size, value: str) void = {
	if (limit == 0 || value == "" || len(value) > 4096) return;
	for (let b .. strings::toutf8(value)) if (b < 32 || b == 127) return;
	if (len(*list) != 0 && list[len(*list) - 1] == value) return;
	let items = *list;
	append(items, strings::dup(value)!)!;
	*list = items;
	trimlist(list, limit);
};

fn event(s: *screen, msg: str) void = {
	if (s.alt) return;
	if (msg == "133;A") {
		s.ready = true;
		if (s.tracking) {
			const row = s.serial + s.cur.y;
			if (len(s.marks) > 0 && s.marks[len(s.marks) - 1].row == row) return;
			if (len(s.marks) >= 1024) delete(s.marks[0]);
			append(s.marks, mark { row = row, result = -1 })!;
			s.dirty[s.cur.y] = 3;
		};
	} else if (msg == "133;C") s.ready = false
	else if (strings::hasprefix(msg, "777;hop;"))
		record(&s.commands, s.cmdlimit, strings::trimprefix(msg, "777;hop;"));
};
