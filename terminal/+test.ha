use strings;

fn send(s: *screen, text: str) void = {
	for (let b .. strings::toutf8(text)) feed(s, [b]);
};

@test fn fragmented() void = {
	let s = create(8, 3, 0);
	defer destroy(s);
	send(s, "\x1b[1;3;4;31;48;2;5;6;7mé\x1b[38;5;200m€\x1b[0m!");
	let a = s.lines[0];
	assert(a[0].ch == 'é' && a[0].fg == 1 && a[0].bg == 0x1050607);
	assert(a[0].flags == 7 && a[1].fg == 200 && a[1].ch == '€');
	assert(a[2].fg == defaultfg && a[2].flags == 0);
	feed(s, [0xe1, 65, 0xff]);
	assert(a[3].ch == '�' && a[4].ch == 'A' && a[5].ch == '�');
	send(s, "\x1b]2;title\x1b\\\x1bPstuff\x1b\\\x1b[6n");
	assert(s.changed && s.title[0] == 116);
	assert(strings::fromutf8(s.reply)! == "\x1b[1;7R");
};

@test fn cursor_and_edits() void = {
	let s = create(5, 3, 0);
	defer destroy(s);
	send(s, "\x1b[99;99H!");
	assert(s.cur.x == 4 && s.cur.y == 2);
	send(s, "\x1b[Habcde\r\x1b[2@");
	assert(s.lines[0][4].ch == 'c');
	send(s, "\x1b[P\x1b[2G\x1b[K");
	assert(s.lines[0][1].ch == ' ');
	send(s, "\x1b[2J");
	assert(s.lines[2][4].ch == ' ');
	send(s, "\x1b[1;1H1\r\n2\r\n3\x1b[2;3r\x1b[3H\n");
	assert(s.lines[0][0].ch == '1' && s.lines[1][0].ch == '3');
};

@test fn wrap_and_ring() void = {
	let s = create(2, 2, 2);
	defer destroy(s);
	send(s, "aabbccdde");
	assert(s.count == 2 && s.lines[0][0].ch == 'd');
	browse(s, 9);
	assert(row(s, 0)[0].ch == 'b' && row(s, 1)[0].ch == 'c');
	send(s, "\x1b[?1049hX\x1b[?25l\x1b[?2004h");
	assert(s.alt && !s.visible && s.paste && s.lines[0][0].ch == 'X');
	resize(s, 4, 4);
	send(s, "\x1b[?1049l");
	assert(s.lines[0][0].ch == 'd' && s.cur.y == 1);
	resize(s, 1, 1);
	assert(s.cur.x == 0 && s.cur.y == 0);
};

@test fn malformed() void = {
	let s = create(13, 6, 5);
	defer destroy(s);
	let v = 42u32;
	let buf: [256]u8 = [0...];
	for (let i = 0; i < 512; i += 1) {
		for (let j = 0z; j < len(buf); j += 1) {
			v = v * 1664525 + 1013904223;
			buf[j] = (v >> 24): u8;
		};
		send(s, "\x18\x1b[9999999999999999999;1H\x1b[");
		feed(s, buf);
		assert(s.cur.x < s.w && s.cur.y < s.h && s.count <= 5);
	};
	send(s, "\x18\x1b]2;");
	buf = [65...];
	for (let i = 0; i < 8; i += 1) feed(s, buf);
	send(s, "\a");
	assert(!s.changed);
};

@test fn split_equivalence() void = {
	const data = strings::toutf8("abcd1234567\r\n\x1b[2;3Hé日本\x1b(0lqk\x1b(B\x1b[1mXY\x1b[m");
	let refscreen = create(9, 4, 3);
	defer destroy(refscreen);
	feed(refscreen, data);
	for (let i = 0z; i <= len(data); i += 1) {
		let s = create(9, 4, 3);
		defer destroy(s);
		feed(s, data[..i]);
		feed(s, data[i..]);
		assert(s.cur.x == refscreen.cur.x && s.cur.y == refscreen.cur.y);
		for (let j = 0z; j < s.h; j += 1) {
			for (let k = 0z; k < s.w; k += 1) {
				assert(s.lines[j][k].ch == refscreen.lines[j][k].ch);
				assert(s.lines[j][k].flags == refscreen.lines[j][k].flags);
			};
		};
	};
};

@test fn tiny_grid() void = {
	let s = create(1, 1, 2);
	defer destroy(s);
	send(s, "abcdef\x1b[65535P\x1b[@\x1b[65535S\x1b[2J");
	assert(s.count == 2 && s.stored == 2);
	send(s, "\x1b[3J\x1b[?7l12");
	assert(s.stored == 0 && s.lines[0][0].ch == '2');
	send(s, "\x1b[?7h\x1b(0q\x1b(B");
	assert(s.lines[0][0].ch == '─');
};

@test fn change_limit() void = {
	let s = create(2, 1, 3);
	defer destroy(s);
	send(s, "aabbccddee");
	browse(s, 5);
	historylimit(s, 2);
	assert(row(s, 0)[0].ch == 'c');
	historylimit(s, 10);
	send(s, "ff");
	assert(s.stored == 6 && row(s, 0)[0].ch == 'c');
	historylimit(s, 0);
	assert(s.view == 0 && row(s, 0)[0].ch == 'f');
};

@test fn resize_history() void = {
	let s = create(5, 3, 4);
	defer destroy(s);
	send(s, "abc\r\ndef\r\nghi\x1b[?1049h");
	resize(s, 4, 2);
	send(s, "\x1b[?1049l");
	assert(s.count == 1 && s.lines[1][0].ch == 'g' && s.cur.y == 1);
	browse(s, 1);
	assert(row(s, 0)[0].ch == 'a' && row(s, 1)[0].ch == 'd');
};

@test fn utf8_recovery() void = {
	let s = create(10, 2, 1);
	defer destroy(s);
	feed(s, [0xf0, 0x80, 0x80, 0x80, 0xe2, 0x41, 0x80, 0x80, 0x80, 0x80]);
	assert(s.lines[0][0].ch == '�' && s.lines[0][2].ch == 'A');
	send(s, "\x1b]52;c;forbidden\a\x1bP\x1b[2Jabc\x1b\\");
	assert(!s.changed && s.lines[0][2].ch == 'A');
};
@test fn events() void = {
	let s = create(20, 2, 5);
	defer destroy(s);
	limits(s, 0, 1, true);
	send(s, "\x1b]133;A\a\x1b]133;C\a\x1b]777;hop;one\a\x1b]777;hop;two\a\x1b]133;D;3\a");
	assert(s.completed && s.result == 3 && s.marks[0].result == 3);
	assert(len(s.commands) == 1 && s.commands[0] == "two");
	send(s, "\x1b]777;hop;bad\ncommand\a");
	assert(s.commands[0] == "two");
	limits(s, 0, 0, false);
	send(s, "\x1b]777;hop;three\a");
	assert(len(s.commands) == 0 && len(s.marks) == 0);
};

@test fn softwrap_history() void = {
	let s = create(3, 2, 2);
	defer destroy(s);
	send(s, "abcdefg");
	assert(s.serial == 1 && s.count == 1);
	browse(s, 1);
	assert(row(s, 0)[2].flags & wrapped != 0);
	send(s, "hijklmnop");
	assert(s.count == 2 && s.view == 2 && s.serial == 4);
};
