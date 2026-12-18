// Project the nested FT_Face and FT_GlyphSlot records into a small ABI.
#include <fontconfig/fontconfig.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_SYNTHESIS_H

FT_Face font_match(FT_Library lib, const char *family, unsigned code) {
	FcPattern *p = FcPatternCreate();
	FcPatternAddString(p, FC_FAMILY, (const FcChar8 *)family);
	if (code) {
		FcCharSet *set = FcCharSetCreate();
		FcCharSetAddChar(set, code);
		FcPatternAddCharSet(p, FC_CHARSET, set);
		FcCharSetDestroy(set);
	}
	FcConfigSubstitute(NULL, p, FcMatchPattern);
	FcDefaultSubstitute(p);
	FcResult result;
	FcPattern *m = FcFontMatch(NULL, p, &result);
	FcPatternDestroy(p);
	if (!m) return NULL;
	FcChar8 *file;
	int index = 0;
	FT_Face face = NULL;
	FcPatternGetInteger(m, FC_INDEX, 0, &index);
	if (FcPatternGetString(m, FC_FILE, 0, &file) == FcResultMatch)
		FT_New_Face(lib, (const char *)file, index, &face);
	FcPatternDestroy(m);
	return face;
}

void font_metrics(FT_Face f, int *width, int *height, int *baseline) {
	FT_Size_Metrics m = f->size->metrics;
	*width = FT_Load_Char(f, 'M', FT_LOAD_DEFAULT) ?
		m.max_advance >> 6 : f->glyph->advance.x >> 6;
	*height = (m.ascender - m.descender) >> 6;
	*baseline = m.ascender >> 6;
}

struct bitmap { int w, h, left, top, pitch; unsigned char *data; };
int font_bitmap(FT_Face f, unsigned code, unsigned flags, struct bitmap *out) {
	if (FT_Load_Char(f, code, FT_LOAD_NO_BITMAP)) return 0;
	FT_GlyphSlot g = f->glyph;
	if (flags & 1) FT_GlyphSlot_Embolden(g);
	if (flags & 2) FT_GlyphSlot_Oblique(g);
	if (FT_Render_Glyph(g, FT_RENDER_MODE_NORMAL)) return 0;
	FT_Bitmap b = g->bitmap;
	if (b.pixel_mode != FT_PIXEL_MODE_GRAY || b.pitch < 0) return 0;
	*out = (struct bitmap){b.width, b.rows, g->bitmap_left, g->bitmap_top,
	                       b.pitch, b.buffer};
	return 1;
}
