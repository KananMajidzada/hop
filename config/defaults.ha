export type settings = struct {
	enabled: [11]bool, bindings: [20]str, keys: [20]u32, origins: [20]int,
	visible: bool, marks: bool, visibility: uint, top: bool, height: int,
	left: str, right: str, jump: int, trail: int, percent: int,
	theme: str, explicit: uint, shell: str,
	font: str, points: int, padding: int, history: size,
	bg: u32, fg: u32, cursor: u32, selection: u32,
	cursor_text: u32, decorations: str, title: str,
	palette: [16]u32, style: str, blink: bool, alpha: u32,
};

export const defaults: settings = settings {
	enabled = [true, true, false...],
	bindings = ["Ctrl+Shift+B", "Ctrl+Shift+R", "Ctrl+Shift+M",
		"Ctrl+Shift+Up", "Ctrl+Shift+Down", "Ctrl+Shift+J", "Ctrl+Shift+H",
		"Ctrl+Shift+Z", "Ctrl+Shift+Y", "Ctrl+Shift+P", "Ctrl+Shift+D",
		"Ctrl+Shift+E", "Ctrl+Shift+Right", "Ctrl+Shift+Left", "Ctrl+Shift+W",
		"Ctrl+Shift+U", "Ctrl+Shift+A", "F12", "Ctrl+Shift+C", "Ctrl+Shift+V"],
	height = 18, left = "cwd,git", right = "shell,exit,duration",
	jump = 100, trail = 500, percent = 45, theme = "onyx",
	font = "monospace", points = 12, padding = 4, history = 10000,
	bg = 0x000000, fg = 0xffffff, cursor = 0xffffff, selection = 0xffffff,
	cursor_text = 0x000000, decorations = "auto", title = "hop",
	shell = "/bin/bash", style = "bar", blink = true, alpha = 255,
	palette = [
		0x18181b, 0xf87171, 0x86efac, 0xfde68a,
		0x93c5fd, 0xc4b5fd, 0x67e8f9, 0xe4e4e7,
		0x71717a, 0xfca5a5, 0xbbf7d0, 0xfef3c7,
		0xbfdbfe, 0xddd6fe, 0xa5f3fc, 0xffffff,
	], ...
};
