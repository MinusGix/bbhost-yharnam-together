// BBSC 2026-11-08: whole texts swapped for a translation where Dear ImGui sizes and draws them (MIT, as the rest
// of this folder). The host sets GImTranslate; it returns the translation of [begin, end) (UTF-8, its end in
// *out_end) or nullptr to keep the text. imgui_draw.cpp asks it in ImFontCalcTextSizeEx and ImFont::RenderText
// (imgui_bidi.h's hooks), so a label's size and its drawing agree; ids (the ## parts) are untouched.
#pragma once

extern const char* (*GImTranslate)(const char* begin, const char* end, const char** out_end);
