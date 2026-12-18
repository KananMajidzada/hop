ifneq ($(wildcard $(HOME)/.local/src/hare/stdlib/rt),)
HAREPATH ?= $(HOME)/.local/src/hare/stdlib
endif
export HAREPATH := .:$(HAREPATH):/usr/src/hare/stdlib
export HARECACHE := $(CURDIR)/.cache
PREFIX ?= /usr/local
HARE ?= hare
XML = $(firstword $(wildcard /usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml build/xdg-shell.xml))
DECOR = $(or $(wildcard /usr/share/wayland-protocols/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml),build/decoration.xml)
LIBS = -Lbuild -lhop -lwayland-client -lwayland-cursor -lxkbcommon -lfontconfig -lfreetype -lc
.PHONY: all test run clean check debug release bench install uninstall protocols test-wayland
all: hop
hop: $(wildcard *.ha */*.ha) Makefile build/libhop.a
	$(HARE) build $(FLAGS) $(LIBS) -o $@ .
build/libhop.a: bindings/bridge.c bindings/input.h bindings/font.c $(XML) $(DECOR) build/layer.xml Makefile
	@test -n "$(XML)" || { echo 'Install wayland-protocols or run make protocols'; exit 1; }
	mkdir -p build
	wayland-scanner client-header $(XML) build/xdg-shell.h
	wayland-scanner private-code $(XML) build/xdg-shell.c
	wayland-scanner client-header $(DECOR) build/decoration.h
	wayland-scanner private-code $(DECOR) build/decoration.c
	wayland-scanner client-header build/layer.xml build/layer.h
	wayland-scanner private-code build/layer.xml build/layer.c
	$(CC) -O2 -fPIC -c build/layer.c -o build/layer.o
	$(CC) -O2 -fPIC -Wall -Ibuild -c bindings/bridge.c -o build/bridge.o
	$(CC) -O2 -fPIC -Wall $(shell pkg-config --cflags freetype2 fontconfig) -c bindings/font.c -o build/font.o
	$(CC) -O2 -fPIC -c build/xdg-shell.c -o build/xdg-shell.o
	$(CC) -O2 -fPIC -c build/decoration.c -o build/decoration.o
	ar rcs $@ build/bridge.o build/font.o build/xdg-shell.o build/decoration.o build/layer.o
build/layer.xml:
	mkdir -p build
	curl -fLsS https://raw.githubusercontent.com/swaywm/wlr-protocols/master/unstable/wlr-layer-shell-unstable-v1.xml -o $@.tmp
	echo '996b8c66e1c2276c443336d4cb174634e8e5948823779042f244930525b79cc2  $@.tmp' | sha256sum -c -
	mv $@.tmp $@
build/decoration.xml:
	mkdir -p build
	curl -fLsS https://raw.githubusercontent.com/wayland-mirror/wayland-protocols/1.45/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml -o $@.tmp
	echo '73101094eedd2295ac48972a2562d6f99881fee68f3d4d403675837434ab7c70  $@.tmp' | sha256sum -c -
	mv $@.tmp $@
protocols: $(DECOR) build/layer.xml
	mkdir -p build
	curl -fLsS https://raw.githubusercontent.com/wayland-mirror/wayland-protocols/1.45/stable/xdg-shell/xdg-shell.xml -o build/protocol.tmp
	echo '9d9e27038ca722f159a361293f8c6cd270dab907ab52de5b8ecfbb8d6b9651c2  build/protocol.tmp' | sha256sum -c -
	mv build/protocol.tmp build/xdg-shell.xml
run: hop
	./hop
debug: build/libhop.a
	$(HARE) build $(LIBS) -o hop .
release: build/libhop.a
	$(HARE) build -R $(LIBS) -o hop .
	strip hop
test:
	$(HARE) test -lc terminal
	$(HARE) test -lc pty
	$(HARE) test -lc config
check: hop test
	$(HARE) test $(LIBS) .
	./hop --version
	./hop --help
	./hop --config examples/hop.conf --check-config
	./hop --print-defaults | ./hop --config /dev/stdin --check-config
	@if ./hop --config examples/hop.conf -o bind-status-bar=Ctrl+Shift+V --check-config 2>/dev/null; then exit 1; fi
	@if command -v desktop-file-validate >/dev/null; then desktop-file-validate docs/hop.desktop; fi
WESTON ?= weston
test-wayland: hop
	@set -eu; dir=$$(mktemp -d "$(CURDIR)/build/weston.XXXXXX"); \
	trap 'rm -rf "$$dir"' EXIT; \
	export XDG_RUNTIME_DIR="$$dir" XDG_CONFIG_HOME="$$dir" WAYLAND_DISPLAY=hop-ci; \
	unset WAYLAND_SOCKET DISPLAY; \
	timeout 12 $(WESTON) -B headless --renderer=pixman --shell=kiosk --no-config \
		-S hop-ci --log="$$dir/weston.log" -- env WAYLAND_DEBUG=1 \
		"$(CURDIR)/hop" -e sh -c 'printf "\033]2;hop-smoke\007\033[32mhello\033[m\n"; sleep .2; echo done; sleep .2' \
		2>"$$dir/trace" || { cat "$$dir/trace"; exit 1; }; \
	grep -q 'ack_configure' "$$dir/trace"; \
	grep -q 'set_title("hop-smoke")' "$$dir/trace"; \
	grep -q 'wl_buffer.*release' "$$dir/trace"; \
	grep -q 'xdg_toplevel.*destroy' "$$dir/trace"; \
	echo "Wayland smoke passed"
bench:
	mkdir -p build
	$(HARE) build -R -lc -o build/bench ./bench
	./build/bench
install: hop
	install -Dm755 hop "$(DESTDIR)$(PREFIX)/bin/hop"
	install -Dm644 docs/hop.1 "$(DESTDIR)$(PREFIX)/share/man/man1/hop.1"
	install -Dm644 docs/hop.desktop "$(DESTDIR)$(PREFIX)/share/applications/hop.desktop"
	for size in 16x16 22x22 32x32 48x48 64x64 128x128 256x256 512x512; do \
		install -Dm644 docs/icons/$$size/apps/hop.png \
			"$(DESTDIR)$(PREFIX)/share/icons/hicolor/$$size/apps/hop.png"; \
	done
	install -Dm644 LICENSE "$(DESTDIR)$(PREFIX)/share/licenses/hop/LICENSE"
	install -Dm644 examples/config "$(DESTDIR)$(PREFIX)/share/doc/hop/config"
	install -Dm644 examples/hop.conf "$(DESTDIR)$(PREFIX)/share/doc/hop/examples/hop.conf"
	install -Dm644 README.md "$(DESTDIR)$(PREFIX)/share/doc/hop/README.md"
	install -Dm644 docs/guide.md "$(DESTDIR)$(PREFIX)/share/doc/hop/docs/guide.md"
	install -Dm644 docs/hop.png "$(DESTDIR)$(PREFIX)/share/doc/hop/docs/hop.png"
	install -Dm644 integration/hop.* -t "$(DESTDIR)$(PREFIX)/share/doc/hop/integration"
uninstall:
	rm -f "$(DESTDIR)$(PREFIX)/bin/hop" "$(DESTDIR)$(PREFIX)/share/man/man1/hop.1" \
		"$(DESTDIR)$(PREFIX)/share/applications/hop.desktop" \
		$(foreach size,16x16 22x22 32x32 48x48 64x64 128x128 256x256 512x512,$(DESTDIR)$(PREFIX)/share/icons/hicolor/$(size)/apps/hop.png) \
		"$(DESTDIR)$(PREFIX)/share/licenses/hop/LICENSE" "$(DESTDIR)$(PREFIX)/share/doc/hop/config" \
		"$(DESTDIR)$(PREFIX)/share/doc/hop/examples/hop.conf" \
		"$(DESTDIR)$(PREFIX)/share/doc/hop/README.md" \
		"$(DESTDIR)$(PREFIX)/share/doc/hop/docs/guide.md" \
		"$(DESTDIR)$(PREFIX)/share/doc/hop/docs/hop.png" \
		$(addprefix "$(DESTDIR)$(PREFIX)/share/doc/hop/",$(wildcard integration/hop.*))
clean:
	rm -rf .cache hop build/bench build/*.o build/libhop.a build/xdg-shell.[ch] build/decoration.[ch] build/layer.[ch]
