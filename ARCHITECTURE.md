# Architecture

One process, one thread, one window. Ctrl+Shift+N starts a separate
instance. The main loop owns the session; callbacks borrow live state
until teardown.

## Data flow

1. `config/` parses a bounded UTF-8 file into settings. Strings borrow
   static file storage, defaults or argv. SIGUSR1 reloads on the loop
   thread, reapplies CLI settings, refreshes fonts and adjusts history.
2. `display/` negotiates an xdg toplevel, waits for initial configure and
   tracks logical size and integer buffer scale. `bindings/bridge.c` and
   `input.h` wrap static inline Wayland requests and listener ABIs.
3. `pty/` uses `unix::tty` and Linux `rt` syscalls to open a PTY, fork,
   create a session, acquire the controlling terminal and wire descriptors
   0–2. `execvp` resolves the requested command. The parent closes the
   slave, monitors a pidfd when available and reaps via wait4 on exit.
4. `main.ha` polls Wayland, master, pidfd, clipboard pipes and signalfd.
   Poll blocks until activity, repeat or optional cursor blink. Reads
   are capped at 16 × 16 KiB per turn. Writes retain a partial offset
   with a 4 MiB queue bound. On a single-threaded display connection,
   dispatch runs on readable events; flush backpressure enables POLLOUT.
5. `terminal/` consumes arbitrary byte slices. Decoder state retains up
   to four UTF-8 bytes, 32 CSI arguments and 512 OSC bytes; unsupported
   strings are consumed without building payloads. Replies are queued to
   the PTY. Title events only affect the toplevel. The module has no GUI
   dependencies; non-ASCII widths use libc wcwidth in C.UTF-8.
6. `input/` owns xkb state, repeat timing, mouse, selection and async
   clipboard transfers. Input generates bytes or local actions. Mouse
   reports use legacy or SGR encodings. Clipboard contents are copied
   for writes, allowing subsequent selections during a transfer.

## Memory and rendering

Both grids own arrays of row slices. Scrolling rotates descriptors;
full-screen primary scrolls transfer rows into a lazy history ring.
Expired rows of matching width are reused. History retains original
widths. The line and cell limits apply together. Resize copies visible
columns, moves displaced top rows into history and clamps both cursors.
`terminal::destroy` frees the grids, history, reply queue and decoder.

`render/` resolves a font via Fontconfig and caches grayscale FreeType
bitmaps by rune and style (2048 direct-mapped entries, eight faces).
The C font bridge exposes nested library records. Hare blends pixels in
premultiplied ARGB8888 at a shared baseline, clips to the cell/window
and draws attributes, selection and cursor.

Two memfd mappings have independent row-dirty bits. Each mutation marks
both; painting clears only the chosen slot's bit. New slots receive a
full clear, including padding. A frame callback gates presentation and
`wl_buffer.release` gates writes and reallocation. Busy buffers survive
resize until released. Idle loops do not request frames. This software
path needs neither EGL nor a GPU; profile end-to-end costs before adding
an atlas backend.
