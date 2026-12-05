#!/usr/bin/env bash
# Build and package Yharnam Together (bbhost edition) as a portable Linux / Steam Deck tarball.
# Runs on Ubuntu 24.04 (glibc 2.39) so the resulting binary runs on SteamOS 3.6+, Ubuntu 24.04+,
# Fedora 39+, Arch, NixOS, and other modern Linux distributions.
set -euo pipefail

cd "$(dirname "$0")/.."
SRC=$PWD
PREFIX_ONLY=0
if [ "${1:-}" = "--prefix-only" ]; then
    PREFIX_ONLY=1
fi
if [ "$PREFIX_ONLY" = 0 ]; then
    YT_ROOT=${BB_YT_ROOT:?Set BB_YT_ROOT to the BBSC-Yharnam-Together checkout}
fi
YT_VERSION=${YT_VERSION:-1.5.0}
W=${CI_WORK:-$SRC/build-yt-linux}
P=$W/prefix
OUT=${OUT_DIR:-$SRC/dist}

VK_TAG=${VK_TAG:-v1.4.350}
SDL_TAG=${SDL_TAG:-release-3.4.16}
FFMPEG_VER=${FFMPEG_VER:-7.1.1}
FMT_VER=${FMT_VER:-11.1.4}
ZYCORE_TAG=${ZYCORE_TAG:-v1.5.2}
ZYDIS_TAG=${ZYDIS_TAG:-v4.1.1}
VMA_TAG=${VMA_TAG:-v3.2.1}
JOBS=$(nproc)

# Rebuild cached prefix if restored into a different directory path.
if [ -f "$P/lib/pkgconfig/libavcodec.pc" ] && ! grep -q "^prefix=$P\$" "$P/lib/pkgconfig/libavcodec.pc"; then
    echo "Cached prefix path mismatch; rebuilding prefix"
    rm -rf "$P"
fi
mkdir -p "$W/src" "$P" "$OUT"

if [ "${CI_APT:-1}" = 1 ]; then
    SUDO=$(command -v sudo || true)
    export DEBIAN_FRONTEND=noninteractive
    $SUDO apt-get update -q
    $SUDO apt-get install -y -q --no-install-recommends \
        clang lld llvm cmake ninja-build pkg-config make nasm curl git \
        libstdc++-14-dev libcurl4-openssl-dev libvulkan-dev zlib1g-dev spirv-tools \
        python3 xz-utils ca-certificates patchelf \
        libboost-dev nlohmann-json3-dev libprotobuf-dev protobuf-compiler \
        libssl-dev libxxhash-dev glslang-tools \
        libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxi-dev libxfixes-dev \
        libxss-dev libxtst-dev libxkbcommon-dev libwayland-dev wayland-protocols \
        libegl-dev libdecor-0-dev libpulse-dev libasound2-dev libpipewire-0.3-dev \
        libdbus-1-dev libudev-dev libdrm-dev libgbm-dev
fi

export CC=clang CXX=clang++

fetch() {
    local name=$1 url=$2 glob=$3
    if ! ls -d "$W/src"/$glob >/dev/null 2>&1; then
        echo "=== Fetching $name ==="
        curl -sSL --retry 3 -m 600 -o "$W/src/$name.tar" "$url"
        tar xf "$W/src/$name.tar" -C "$W/src" --no-same-owner
        rm -f "$W/src/$name.tar"
    fi
}

# 1. Vulkan-Headers
if [ ! -f "$P/include/vulkan/vulkan_core.h" ]; then
    fetch vulkan-headers "https://github.com/KhronosGroup/Vulkan-Headers/archive/refs/tags/$VK_TAG.tar.gz" 'Vulkan-Headers-*'
    d=$(ls -d "$W"/src/Vulkan-Headers-* | head -1)
    cmake -S "$d" -B "$W/vk-headers" -G Ninja -DCMAKE_INSTALL_PREFIX="$P"
    cmake --install "$W/vk-headers"
fi

# 2. SDL3 (static)
if [ ! -f "$P/lib/libSDL3.a" ]; then
    fetch sdl3 "https://github.com/libsdl-org/SDL/archive/refs/tags/$SDL_TAG.tar.gz" 'SDL-*'
    d=$(ls -d "$W"/src/SDL-* | head -1)
    cmake -S "$d" -B "$W/sdl3" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$P" \
        -DCMAKE_INSTALL_LIBDIR=lib -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST_LIBRARY=OFF \
        -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON
    cmake --build "$W/sdl3" -j"$JOBS"
    cmake --install "$W/sdl3"
fi

# 3. FFmpeg (static movie decoders only)
if [ ! -f "$P/lib/libavcodec.a" ]; then
    fetch ffmpeg "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VER.tar.xz" 'ffmpeg-*'
    d=$(ls -d "$W"/src/ffmpeg-* | head -1)
    mkdir -p "$W/ffmpeg"
    (cd "$W/ffmpeg" && "$d/configure" --prefix="$P" --cc=clang --cxx=clang++ --enable-static --disable-shared \
        --enable-pic --disable-programs --disable-doc --disable-network --disable-everything \
        --enable-decoder=h264,hevc,aac,mp3 --enable-demuxer=mov,mp3,aac --enable-parser=h264,hevc,aac \
        --enable-protocol=file --enable-swscale --enable-swresample --disable-avdevice --disable-avfilter \
        --disable-postproc --disable-debug --disable-vaapi --disable-vdpau --disable-xlib --disable-libdrm \
        --disable-iconv --disable-zlib --disable-bzlib --disable-lzma --extra-cflags=-O2 \
        && make -j"$JOBS" && make install)
    sed -i 's/ -latomic/ -l:libatomic.a/' "$P"/lib/pkgconfig/*.pc
fi

# 4. fmt (static)
if [ ! -f "$P/lib/libfmt.a" ]; then
    fetch fmt "https://github.com/fmtlib/fmt/archive/refs/tags/$FMT_VER.tar.gz" 'fmt-*'
    d=$(ls -d "$W"/src/fmt-* | head -1)
    cmake -S "$d" -B "$W/fmt" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$P" \
        -DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF -DFMT_TEST=OFF -DFMT_DOC=OFF \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON
    cmake --build "$W/fmt" -j"$JOBS"
    cmake --install "$W/fmt"
fi

# 5. Zydis + bundled Zycore (static)
if [ ! -f "$P/lib/libZydis.a" ]; then
    if [ ! -d "$W/src/zydis" ]; then
        echo "=== Cloning zydis $ZYDIS_TAG (with Zycore submodule) ==="
        git clone --depth 1 --recurse-submodules --shallow-submodules -b "$ZYDIS_TAG" \
            https://github.com/zyantific/zydis.git "$W/src/zydis"
    fi
    cmake -S "$W/src/zydis" -B "$W/zydis" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$P" \
        -DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF \
        -DZYDIS_BUILD_TOOLS=OFF -DZYDIS_BUILD_EXAMPLES=OFF -DZYDIS_BUILD_MAN=OFF \
        -DZYCORE_BUILD_TESTS=OFF -DZYCORE_BUILD_EXAMPLES=OFF \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON
    cmake --build "$W/zydis" -j"$JOBS"
    cmake --install "$W/zydis"
fi
# Ensure Zycore's CMake config is installed for zydis-config.cmake's find_dependency(Zycore)
if [ ! -f "$P/lib/cmake/zycore/zycore-config.cmake" ]; then
    fetch zycore "https://github.com/zyantific/zycore-c/archive/refs/tags/$ZYCORE_TAG.tar.gz" 'zycore-c-*'
    d=$(ls -d "$W"/src/zycore-c-* | head -1)
    cmake -S "$d" -B "$W/zycore" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$P" \
        -DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF -DZYCORE_BUILD_TESTS=OFF \
        -DZYCORE_BUILD_EXAMPLES=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON
    cmake --build "$W/zycore" -j"$JOBS"
    cmake --install "$W/zycore"
fi

# 6. VulkanMemoryAllocator (header-only)
if [ ! -f "$P/include/vk_mem_alloc.h" ]; then
    fetch vma "https://github.com/GPUOpen-LibrariesAndSDKs/VulkanMemoryAllocator/archive/refs/tags/$VMA_TAG.tar.gz" 'VulkanMemoryAllocator-*'
    d=$(ls -d "$W"/src/VulkanMemoryAllocator-* | head -1)
    cmake -S "$d" -B "$W/vma" -G Ninja -DCMAKE_INSTALL_PREFIX="$P" -DVMA_BUILD_DOCUMENTATION=OFF
    cmake --install "$W/vma"
fi

# 7. Pinned DXC release library (libdxcompiler.so)
DXC_CACHE="$P/dxc-cache" bash tools/fetch_dxc.sh linux "$P/dxc"

if [ "$PREFIX_ONLY" = 1 ]; then
    echo "=== Static dependency prefix ready at $P ==="
    exit 0
fi

# 8. Configure & build bbhost (Yharnam Together edition)
export PKG_CONFIG_PATH="$P/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
echo "=== Configuring bbhost (YT_ROOT=$YT_ROOT) ==="
cmake -S "$SRC" -B "$W/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_PREFIX_PATH="$P" \
    -DVulkan_INCLUDE_DIR="$P/include" \
    -DBB_YT_ROOT="$YT_ROOT" \
    -DBB_PRODUCTION=ON \
    -DBBHOST_LTO=ON \
    -DProtobuf_USE_STATIC_LIBS=ON \
    -DCMAKE_EXE_LINKER_FLAGS="-static-libstdc++ -static-libgcc -fuse-ld=lld" \
    -DCMAKE_MODULE_LINKER_FLAGS="-static-libgcc -fuse-ld=lld"

echo "=== Building bbhost ==="
cmake --build "$W/build" --target bbhost -j"$JOBS"

# 9. Assemble portable Linux / Steam Deck bundle
PKG_NAME="YharnamTogether-v${YT_VERSION}-bbhost-linux"
TARBALL_NAME="${PKG_NAME}-portable.tar.gz"
STAGE="$W/stage/$PKG_NAME"
rm -rf "$STAGE"
mkdir -p "$STAGE/bin/lib" "$STAGE/launcher" "$STAGE/scripts" "$STAGE/tools"

# Strip binary
llvm-objcopy --strip-all "$W/build/bbhost" "$STAGE/bin/bbhost" 2>/dev/null \
    || strip -s -o "$STAGE/bin/bbhost" "$W/build/bbhost"
chmod 755 "$STAGE/bin/bbhost"

# Bundle any non-universal shared libraries into bin/lib and set $ORIGIN RPATH
is_system_lib() {
    case "$1" in
        linux-vdso.so*|ld-linux-*.so*|libc.so.*|libm.so.*|libdl.so.*|libpthread.so.*|librt.so.*|libresolv.so.*) return 0 ;;
        libvulkan.so.*|libstdc++.so.*|libgcc_s.so.*|libz.so.*|libcurl.so.*|libssl.so.*|libcrypto.so.*) return 0 ;;
        *) return 1 ;;
    esac
}

bundle_deps() {
    local target=$1
    local line so_name so_path
    while IFS= read -r line; do
        [[ "$line" == *"=> /"* ]] || continue
        so_name=$(awk '{print $1}' <<<"$line")
        so_path=$(awk '{print $3}' <<<"$line")
        [ -f "$so_path" ] || continue
        if is_system_lib "$so_name"; then
            continue
        fi
        if [ ! -f "$STAGE/bin/lib/$so_name" ]; then
            echo "Bundling $so_name <- $so_path"
            cp -L "$so_path" "$STAGE/bin/lib/$so_name"
            chmod 755 "$STAGE/bin/lib/$so_name"
            patchelf --set-rpath '$ORIGIN' "$STAGE/bin/lib/$so_name" || true
            bundle_deps "$STAGE/bin/lib/$so_name"
        fi
    done < <(ldd "$target" 2>/dev/null || true)
}

bundle_deps "$STAGE/bin/bbhost"
patchelf --set-rpath '$ORIGIN/lib' "$STAGE/bin/bbhost"
rmdir "$STAGE/bin/lib" 2>/dev/null || true

echo "=== Dynamic dependencies of packaged bin/bbhost ==="
readelf -d "$STAGE/bin/bbhost" | grep -E 'NEEDED|RPATH|RUNPATH' || true
ldd "$STAGE/bin/bbhost" || true
echo "=== Max GLIBC symbol version ==="
objdump -T "$STAGE/bin/bbhost" | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1 || true

# DXC + licenses + engine metadata + optional pre-built pipeline list
cp -a "$P/dxc/libdxcompiler.so" "$STAGE/bin/"
[ -d "$P/dxc/licenses" ] && cp -a "$P/dxc/licenses" "$STAGE/bin/"
cp "$W/build/engine-version.txt" "$STAGE/bin/engine-version.txt"
printf 'bbhost (%s)\n' "$(cat "$W/build/engine-version.txt")" > "$STAGE/bin/bbhost-engine.txt"
printf '%s\n' "$YT_VERSION" > "$STAGE/VERSION.txt"
PIPELINE_LIST_CACHE="$P/pipeline-list" bash tools/fetch_pipeline_list.sh "$STAGE/bin" || echo "Warning: skipped pipeline-list.bin"

# bbhost patch manifests + license
cp -a "$SRC/patches" "$STAGE/patches"
cp "$SRC/LICENSE" "$STAGE/LICENSE"

# Yharnam Together launcher, scripts, run.sh, and boss event patcher
cp "$YT_ROOT/bbport/run.sh" "$STAGE/run.sh"
chmod 755 "$STAGE/run.sh"
cp -a "$YT_ROOT/bbport/launcher/." "$STAGE/launcher/"
rm -rf "$STAGE/launcher/__pycache__" "$STAGE/launcher/bbport_launcher_win.py"
chmod 755 "$STAGE/launcher/bb-launcher.sh" "$STAGE/launcher/bbport_launcher.py" "$STAGE/launcher/bbport_coop_web.py"
cp -a "$YT_ROOT/bbport/scripts/." "$STAGE/scripts/"
rm -rf "$STAGE/scripts/__pycache__"
cp "$YT_ROOT/tools/re/party_boss_events.py" "$STAGE/tools/party_boss_events.py"

# Top-level launcher entrypoint
cat > "$STAGE/Play-Yharnam-Together.sh" <<'EOF'
#!/usr/bin/env bash
here=$(cd -- "$(dirname -- "$0")" && pwd)
exec "$here/launcher/bb-launcher.sh" "$@"
EOF
chmod 755 "$STAGE/Play-Yharnam-Together.sh"

# User-friendly README for Linux & Steam Deck
cat > "$STAGE/README-Linux-SteamDeck.txt" <<EOF
Bloodborne Seamless Co-op — Yharnam Together v${YT_VERSION} (bbhost edition, Linux / Steam Deck)
================================================================================================

A portable Linux & Steam Deck build of Yharnam Together (bbhost edition).
No game files are included — you must supply your own Bloodborne 1.09 game folder
(containing eboot.bin, dvdroot_ps4/, sce_sys/param.sfo with APP_VER 01.09).

Quick Start (Linux Desktop)
---------------------------
1. Extract this archive somewhere writable (e.g. ~/Games/YharnamTogether).
2. Run:
       ./Play-Yharnam-Together.sh
   (Uses a GTK4 launcher if installed, or automatically opens a built-in browser UI
   using only Python 3 — zero extra packages needed.)
3. Pick your Bloodborne 1.09 folder (e.g. CUSA03173).
4. In the Co-op tab, sign in or create a free account on https://seamlesshunt.com.
5. Click Play!

Quick Start (Steam Deck)
------------------------
First-time setup (Desktop Mode, once):
1. Switch to Desktop Mode (Steam button -> Power -> Switch to Desktop).
2. Extract this archive into ~/Games/YharnamTogether (right-click -> Extract here in Dolphin).
3. Copy your Bloodborne 1.09 game folder (e.g. CUSA03173) onto the Deck or SD card.
4. Double-click Play-Yharnam-Together.sh (or run it from Konsole) — your browser opens the
   Yharnam Together setup page:
   - Click Browse / paste the path to your Bloodborne 1.09 folder.
   - Sign in or create a free account on seamlesshunt.com (Public server).
   - Click Save Settings.
5. Add to Steam for Game Mode:
   - Open Steam -> Games -> Add a Non-Steam Game to My Library... -> Browse ->
     set filter to All Files -> select Play-Yharnam-Together.sh -> Add Selected Programs.
   - Right-click it in Steam -> Properties:
     - Rename it to "Bloodborne Co-op" (or whatever you like).
     - Set Launch Options to:   --play

Playing in Game Mode:
- Launch "Bloodborne Co-op" from your Non-Steam Library!
- Always launch through Steam on the Deck so controller inputs don't double-fire.
- In-game System -> Steam Deck lets you toggle 30 fps (1280x800) or 60 fps (960x600 FSR1).
- In-game co-op menu / party overlay: press Tab (or map it to a back paddle) / System menu.

Requirements
------------
- x86-64 Linux with glibc 2.39+ (SteamOS 3.6+, Ubuntu 24.04+, Fedora 39+, Arch, NixOS, etc.)
- Vulkan 1.3 GPU driver (Mesa RADV / Intel ANV / NVIDIA proprietary)
- Python 3 (pre-installed on SteamOS and virtually all Linux distros)
EOF

# Create tarball + sha256
(cd "$W/stage" && tar czf "$OUT/$TARBALL_NAME" --owner=0 --group=0 "$PKG_NAME")
(cd "$OUT" && sha256sum "$TARBALL_NAME" > "$TARBALL_NAME.sha256")
ls -lh "$OUT/$TARBALL_NAME" "$OUT/$TARBALL_NAME.sha256"
