BBSC: Yharnam Together on bbhost

A fork of droogie's bbhost (github.com/droogie/bbhost, upstream commit 8d8f07db, GPL-3.0 or later).
What it adds: src/yt/, cmake/bbsc_yt.cmake and small seams in main.cpp, hle/system.cpp, hle/fs.cpp,
hle/pthread.cpp, host/window.cpp, core/elf.cpp. The co-op code itself comes from the Yharnam Together
source at commit 8e1d3bc6 (set BB_YT_ROOT to that checkout).

Build on Windows, in an MSYS2 CLANG64 shell (packages as for BBport, plus zydis, protobuf, nlohmann-json):
  L="-lkernel32 -luser32 -lgdi32 -lwinspool -lshell32 -lole32 -loleaut32 -luuid -lcomdlg32 -ladvapi32 -lwinpthread"
  cmake -S . -B build -G Ninja -DCMAKE_TOOLCHAIN_FILE=tools/bbsc/clang64-toolchain.cmake -DCMAKE_BUILD_TYPE=RelWithDebInfo \
        -DBB_YT_ROOT=<Yharnam Together checkout> "-DCMAKE_CXX_STANDARD_LIBRARIES=$L" "-DCMAKE_C_STANDARD_LIBRARIES=$L"
  cmake --build build --target bbhost
  python rebase_dlls.py build/bbhost.exe <folder>   (the DLLs, moved above the game's memory windows)

The UI needs the shaders' headers from a BBport build of that checkout (bbport/out/gpu/include).
In a package the exe is bin/bb-probe.exe: the launcher starts it as it starts BBport.
