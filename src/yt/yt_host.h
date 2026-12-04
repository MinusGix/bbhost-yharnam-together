// BBSC: Yharnam Together on bbhost: what main.cpp calls.
#pragma once

struct ElfImage;

// After the host's own patches and the plugins': the co-op patches and hooks go into the eboot.
void yt_host_install(ElfImage* image, const char* app0);

// Before the eboot is bound: the co-op network and NP libraries take over those imports.
void yt_host_register(const char* app0, const char* serial, const char* title, const char* version);

// Before bbhost's own patches: the System menu's pages, and the trade and duel questions.
void yt_host_menus(ElfImage* image);

// BBport's loader's command line (what the launcher's run.py starts: boot-linked.bin --app0 <game>
// --user <folder> ...), as bbhost's: a settings file in <folder>\bbhost that names them.
void yt_host_args(int* argc, char*** argv);
