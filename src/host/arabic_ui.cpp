// BBSC (2026-11-08): bbhost's own menus (F10, F9, the setup window) in Arabic while the game's text is Arabic -
// an Arabic translation of the game in one of its language slots (hle_fs_text_is_arabic). Every text the table
// (src/host/f10_ar.inc, made by tools/bbsc/f10_arabic.py) knows is swapped where Dear ImGui sizes and draws it
// (third_party/imgui/imgui_translate.h); the right-to-left lines are imgui_bidi.h's. A text it does not know (a
// number, a key's name, a patch's notes) stays as it is.
#include "host/arabic_ui.h"

#include "hle/fs.h"
#include "imgui_translate.h"

#include <string_view>
#include <unordered_map>

namespace {

struct Pair {
    const char* english;
    const char* arabic;
};
const Pair kPairs[] = {
#include "host/f10_ar.inc"
};

const std::unordered_map<std::string_view, std::string_view>& table() {
    static const auto map = [] {
        std::unordered_map<std::string_view, std::string_view> m;
        for (const Pair& p : kPairs) m.emplace(p.english, p.arabic);
        return m;
    }();
    return map;
}

const char* translate(const char* begin, const char* end, const char** out_end) {
    if (begin == end || !hle_fs_text_is_arabic()) return nullptr;
    const auto& m = table();
    const auto it = m.find(std::string_view(begin, static_cast<std::size_t>(end - begin)));
    if (it == m.end()) return nullptr;
    *out_end = it->second.data() + it->second.size();
    return it->second.data();
}

}  // namespace

void arabic_ui_install() { GImTranslate = &translate; }
