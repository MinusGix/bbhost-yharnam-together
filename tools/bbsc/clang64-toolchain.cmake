# bbhost in MSYS2's CLANG64 (libc++, the UCRT, DLLs from clang64\bin): the toolchain BBport uses here.
set(CMAKE_C_COMPILER clang)
set(CMAKE_CXX_COMPILER clang++)
set(CMAKE_RC_COMPILER llvm-windres)
# What libstdc++'s headers bring in by themselves and libc++'s do not.
set(CMAKE_CXX_FLAGS_INIT "-Wno-invalid-constexpr -include cstdlib -include cstring -include cstdio -include algorithm -include string -include vector -include mutex -include functional -include chrono -include atomic -include thread")
set(CMAKE_EXE_LINKER_FLAGS_INIT "-fuse-ld=lld")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "-fuse-ld=lld")
set(MINGW_STD_LIBS "-lkernel32 -luser32 -lgdi32 -lwinspool -lshell32 -lole32 -loleaut32 -luuid -lcomdlg32 -ladvapi32 -lwinpthread")
set(CMAKE_CXX_STANDARD_LIBRARIES "${MINGW_STD_LIBS}" CACHE STRING "Windows link libraries")
set(CMAKE_C_STANDARD_LIBRARIES "${MINGW_STD_LIBS}" CACHE STRING "Windows link libraries")
