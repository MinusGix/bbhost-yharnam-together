# SPDX-License-Identifier: GPL-2.0-or-later
"""tools/pc_option_messages_ar.tsv (Arabic as it is read) -> tools/pc_option_messages_ar_game.tsv, the same
messages as the game's font is given Arabic text (BBSC 2026-11-08): the letters joined (Presentation Forms-B,
arabic_shape.py) and every line reversed into display order, numbers and Latin words kept as they read -
the way the community Arabic translation stores the game's own text. src/engine/menu_assets.cpp uses the
result in a language whose menu text is Arabic. Run after editing the Arabic table:

    python tools/bbsc/arabic_messages.py
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from arabic_shape import shape  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'tools' / 'pc_option_messages_ar.tsv'
OUT = ROOT / 'tools' / 'pc_option_messages_ar_game.tsv'


def rtl(c):
    o = ord(c)
    return (0x0590 <= o <= 0x08FF and not 0x0660 <= o <= 0x0669) or 0xFB1D <= o <= 0xFDFF or 0xFE70 <= o <= 0xFEFF


def strong(c):
    if rtl(c):
        return 2
    o = ord(c)
    if c.isascii() and c.isalnum():
        return 1
    if o >= 0xC0 and not 0x2000 <= o <= 0x2BFF and c.isalpha():
        return 1
    return 0


MIRROR = {'(': ')', ')': '(', '[': ']', ']': '[', '{': '}', '}': '{', '<': '>', '>': '<', '«': '»', '»': '«'}


def display_line(line):
    """One line (joined letters, reading order) in display order for a left-to-right drawing."""
    n = len(line)
    d = [strong(c) for c in line]
    if 2 not in d:
        return line
    for i, c in enumerate(line):  # signs that belong to a number
        before = i > 0 and line[i - 1].isdigit()
        after = i + 1 < n and line[i + 1].isdigit()
        if d[i] == 0 and ((c == '%' and before) or (c in '+-' and after) or (c in '.,:/×' and before and after)):
            d[i] = 1
    i = 0
    while i < n:  # neutrals: their neighbours' direction when both agree, else right to left
        if d[i]:
            i += 1
            continue
        j = i
        while j < n and not d[j]:
            j += 1
        left, right = (d[i - 1] if i else 2), (d[j] if j < n else 2)
        for k in range(i, j):
            d[k] = left if left == right else 2
        i = j
    level = [1 if x == 2 else 2 for x in d]
    order = list(range(n))
    for lv in (2, 1):
        i = 0
        while i < n:
            if level[order[i]] < lv:
                i += 1
                continue
            j = i
            while j < n and level[order[j]] >= lv:
                j += 1
            order[i:j] = order[i:j][::-1]
            i = j
    return ''.join(MIRROR.get(line[k], line[k]) if level[k] == 1 else line[k] for k in order)


def game_text(text):
    return '\\n'.join(display_line(shape(part)) for part in text.split('\\n'))


def main():
    out = ['# Made by tools/bbsc/arabic_messages.py from pc_option_messages_ar.tsv: do not edit.',
           '# The Arabic messages as the game draws them (joined letters, each line in display order).']
    count = 0
    for raw in SRC.read_text(encoding='utf-8').splitlines():
        if not raw.strip() or raw.lstrip().startswith('#'):
            continue
        parts = raw.split('\t')
        out.append('\t'.join([parts[0]] + [game_text(p) for p in parts[1:]]))
        count += 1
    OUT.write_text('\n'.join(out) + '\n', encoding='utf-8', newline='\n')
    print(f'{count} Arabic messages -> {OUT}')
    keys_inc()


KEYS_SRC = ROOT / 'tools' / 'bbsc' / 'keys_ar.tsv'
KEYS_OUT = ROOT / 'src' / 'engine' / 'keys_ar.inc'


def c_string16(text):
    """A u"..." literal's inside: plain ASCII as it is, everything else as \\uXXXX."""
    out = []
    for ch in text:
        if ch in '"\\':
            out.append('\\' + ch)
        elif ch.isascii() and ch.isprintable():
            out.append(ch)
        else:
            out.append('\\u%04x' % ord(ch))
    return ''.join(out)


def keys_inc():
    """keys_ar.tsv -> keys_ar.inc: {"English", u"Arabic as the game draws it"}, for option_menu.cpp."""
    out = ['// Made by tools/bbsc/arabic_messages.py from tools/bbsc/keys_ar.tsv: do not edit.']
    count = 0
    for raw in KEYS_SRC.read_text(encoding='utf-8').splitlines():
        if not raw.strip() or raw.lstrip().startswith('#'):
            continue
        english, arabic = raw.split('\t')
        out.append('{"' + c_string16(english) + '", u"' + c_string16(display_line(shape(arabic))) + '"},')
        count += 1
    KEYS_OUT.write_text('\n'.join(out) + '\n', encoding='utf-8', newline='\n')
    print(f'{count} Key Bindings texts -> {KEYS_OUT}')


if __name__ == '__main__':
    main()
