# SPDX-License-Identifier: GPL-2.0-or-later
"""bbhost's menu (F10) in Arabic: English -> Arabic with its letters joined, in reading order (bbhost's ImGui
lays the lines right to left itself, third_party/imgui/imgui_bidi.h), as src/host/f10_ar.inc for
src/host/arabic_ui.cpp. Sources: f10_ar_extra.tsv (the menu's own words), keys_ar.tsv (the actions) and the
BBSC launcher's translations of bbhost's settings (bbport/launcher/bbhost_lang.py, path in BBSC_LAUNCHER or
the default below). Run after changing any of them:

    python tools/bbsc/f10_arabic.py
"""
import importlib.util
import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from arabic_shape import shape  # noqa: E402

ROOT = HERE.parents[1]
OUT = ROOT / 'src' / 'host' / 'f10_ar.inc'
LAUNCHER = Path(os.environ.get('BBSC_LAUNCHER', r'D:\BBSC\review\yt-v140\bbport\launcher'))


def tsv(path):
    pairs = {}
    for raw in path.read_text(encoding='utf-8').splitlines():
        if raw.strip() and not raw.lstrip().startswith('#'):
            english, arabic = raw.split('\t')
            pairs[english] = arabic
    return pairs


def c_string(text):
    out = []
    for ch in text:
        if ch in '"\\':
            out.append('\\' + ch)
        elif ch == '\n':
            out.append('\\n')
        elif ch.isascii() and ch.isprintable():
            out.append(ch)
        else:
            out.extend('\\x%02x' % b for b in ch.encode('utf-8'))
            out.append('""')  # ends the hex escape before a following hex digit
    return ''.join(out)


def main():
    pairs = {}
    spec = importlib.util.spec_from_file_location('bbhost_lang', LAUNCHER / 'bbhost_lang.py')
    lang = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(lang)
    pairs.update({e.strip(): a.strip() for e, a in lang.TEXTS['ar'].items() if e.strip()})
    pairs.update(tsv(HERE / 'keys_ar.tsv'))
    pairs.update(tsv(HERE / 'f10_ar_extra.tsv'))
    lines = ['// Made by tools/bbsc/f10_arabic.py: do not edit. {English, Arabic (joined letters, reading order)}.']
    for english, arabic in sorted(pairs.items()):
        lines.append('{"' + c_string(english) + '", "' + c_string(shape(arabic)) + '"},')
    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    print(f'{len(pairs)} texts -> {OUT}')


if __name__ == '__main__':
    main()
