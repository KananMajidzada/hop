@test fn window_settings() void = {
	let cfg = defaults;
	assert(cfg.bg == 0 && cfg.fg == 0xffffff && cfg.alpha == 255);
	assert(cfg.padding == 4 && cfg.selection == cfg.fg);
	assert(cfg.decorations == "auto" && cfg.title == "hop");
	assert(cfg.shell == "/bin/bash" && cfg.blink && cfg.style == "bar");
	assert(cfg.cursor == 0xffffff && cfg.theme == "onyx");
	assert(apply(&cfg, "shell=auto") && cfg.shell == "auto");
	assert(apply(&cfg, "decorations=client"));
	assert(!apply(&cfg, "decorations=invalid") && cfg.decorations == "client");
	assert(apply(&cfg, "title=console") && cfg.title == "console");
	assert(apply(&cfg, "cursor-text=#112233") && cfg.cursor_text == 0x112233);
};
@test fn keys() void = {
	let cfg = defaults;
	assert(apply(&cfg, "bind-status-bar = cTrL+Shift+b"));
	assert(validate(&cfg, "test") && cfg.keys[0] == 0x30042);
	assert(apply(&cfg, "minimal-status-bar=false"));
	assert(validate(&cfg, "test") && cfg.keys[0] == 0);
	assert(apply(&cfg, "bind-paste=none"));
	assert(validate(&cfg, "test") && cfg.keys[19] == 0);
};

@test fn themes() void = {
	let cfg = defaults;
	assert(apply(&cfg, "background=#123456") && apply(&cfg, "theme=meadow"));
	assert(validate(&cfg, "test") && cfg.cursor == 0x8de5a1);
	assert(cfg.bg == 0x123456 && cfg.selection == 0x263b30);
	assert(apply(&cfg, "theme=paper") && apply(&cfg, "foreground=#abcdef"));
	assert(validate(&cfg, "test") && cfg.fg == 0xabcdef && cfg.bg == 0x123456);
};
