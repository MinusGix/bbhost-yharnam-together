// BBSC: Yharnam Together on bbhost. The co-op code (cmake/bbsc_yt.cmake) is BBport's; this file does
// for bbhost what BBport's loader does (bbport/src/probe.c): notes the image's segments, gives the
// hooks' trampolines memory in reach of it, and installs them.
#include "yt/yt_host.h"

#ifdef _WIN32
#include <windows.h>
#else
#include <pthread.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#endif

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <algorithm>
#include <filesystem>
#include <fstream>
#include <string>

#include "bbcoop.h"
#include "core/elf.h"
#include "core/imports.h"
#include "core/memory.h"
#include "hle/hle.h"
#include "hle/modules.h"
#include "log.h"

// bbhost's guest threads (hle/pthread.cpp), for the NP libraries' threads: they call the game's callbacks.
int hle_yt_thread_spawn(void** out, void* entry, void* arg, const char* name);
int hle_yt_thread_join(void* thread, void** result);

extern "C" {

__attribute__((sysv_abi)) typedef void* (*YtThreadEntry)(void*);

std::int32_t runtime_thread_spawn(void** out, YtThreadEntry entry, void* argument, std::uint64_t, const char* name) {
    return hle_yt_thread_spawn(out, reinterpret_cast<void*>(entry), argument, name);
}
std::int32_t runtime_thread_join_spawned(void* thread, void** result) { return hle_yt_thread_join(thread, result); }

// Yharnam Together 1.3.2 keeps the guest mappings it was told about (bloodborne_re.cpp HasMemoryAccess)
// while this counter stays the same; BBport's runtime moves it when its table changes. bbhost has no
// such counter, so it moves at every question: nothing is kept, every check is asked fresh, as before.
const std::uint64_t* runtime_memory_generation() {
    static thread_local std::uint64_t generation = 0;
    ++generation;
    return &generation;
}

// The co-op code asks about game memory thousands of times a tick (bbcoop/memory.cpp): bbhost's own
// list of guest mappings and the thread's own stack answer without a system call. Anything else
// gets 0, so bbcoop/memory.cpp looks at the image's segments and then asks Windows, fresh each time:
// a kept answer about other memory can be out of date by the read (a crash on 2026-11-01).
int runtime_memory_protection(std::uintptr_t address, std::uintptr_t* start, std::uintptr_t* end, std::uint32_t* prot) {
    static const bool slow = [] { const char* e = std::getenv("BB_YT_OFF"); return e && std::strstr(e, "fastmem"); }();
    if (slow) return 0;
    constexpr std::uint32_t kRead = 1, kWrite = 2;
    std::uint64_t lo = 0, hi = 0;
    if (hle_kernel_va_readable_in(address, 1, &lo, &hi)) {
        *start = lo;
        *end = hi;
        *prot = kRead | kWrite;
        return 1;
    }
    // From the stack pointer up: below it the stack may not be committed yet.
#ifdef _WIN32
    ULONG_PTR low = 0, high = 0;
    GetCurrentThreadStackLimits(&low, &high);
    const auto here = reinterpret_cast<std::uintptr_t>(&low);
    if (address >= here && address < high) {
        *start = here;
        *end = high;
        *prot = kRead | kWrite;
        return 1;
    }
#else
    pthread_attr_t attr;
    if (pthread_getattr_np(pthread_self(), &attr) == 0) {
        void* stack_addr = nullptr;
        std::size_t stack_size = 0;
        if (pthread_attr_getstack(&attr, &stack_addr, &stack_size) == 0) {
            const auto high = reinterpret_cast<std::uintptr_t>(stack_addr) + stack_size;
            const auto here = reinterpret_cast<std::uintptr_t>(&attr);
            if (address >= here && address < high) {
                *start = here;
                *end = high;
                *prot = kRead | kWrite;
                pthread_attr_destroy(&attr);
                return 1;
            }
        }
        pthread_attr_destroy(&attr);
    }
#endif
    return 0;
}

std::int32_t runtime_trophy_unlock_from_party(std::int32_t id) {
    host_log("yt: trophy %d unlocked (party)", id);
    return 0;
}

}  // extern "C"

// BBport's registry (shim/core/libraries/libs.h): by NID. Here each goes into bbhost's table by its
// name, over bbhost's own implementation.
namespace Core::Loader {
enum class SymbolType { Function, Object };
class SymbolsResolver {
public:
    void AddSymbol(const char* nid, const char* library, const char* module, SymbolType type, std::uint64_t address);
};
void SymbolsResolver::AddSymbol(const char* nid, const char*, const char*, SymbolType, std::uint64_t address) {
    static const struct { const char* nid; const char* name; } kNames[] = {
#include "yt/yt_nids.inc"
    };
    for (const auto& known : kNames) {
        if (!std::strcmp(known.nid, nid)) {
            register_hle_fn(known.name, reinterpret_cast<void*>(address));
            return;
        }
    }
    host_log("yt: no name for import %s", nid);
}
}  // namespace Core::Loader

extern "C" void bbnet_register(void);
extern "C" void bbnet_configure(const char* app0, const char* serial, const char* title, const char* app_ver);

namespace Libraries::Kernel {

__attribute__((sysv_abi)) unsigned long long sceKernelGetProcessTime() {
#ifdef _WIN32
    static const unsigned long long start = GetTickCount64();
    return (GetTickCount64() - start) * 1000;
#else
    auto now_us = []() -> unsigned long long {
        struct timespec ts {};
        clock_gettime(CLOCK_MONOTONIC, &ts);
        return static_cast<unsigned long long>(ts.tv_sec) * 1000000ULL +
               static_cast<unsigned long long>(ts.tv_nsec) / 1000ULL;
    };
    static const unsigned long long start = now_us();
    return now_us() - start;
#endif
}
__attribute__((sysv_abi)) int sceKernelUsleep(unsigned int microseconds) {
#ifdef _WIN32
    Sleep((microseconds + 999) / 1000);
#else
    usleep(microseconds);
#endif
    return 0;
}
__attribute__((sysv_abi)) int* __Error() {
    static thread_local int value = 0;
    return &value;
}
__attribute__((sysv_abi)) int sceKernelGetCompiledSdkVersion(int* version) {
    if (version) *version = 0x4508101;
    return 0;
}

}  // namespace Libraries::Kernel

namespace {

constexpr std::size_t kCoopCodeBytes = 1024 * 1024;

// Executable memory within 2 GiB of the image, above it (below it are the guest's windows).
void* code_near(std::uint64_t image_end) {
    std::uint64_t at = (image_end + 0xFFFFull) & ~0xFFFFull;
    for (std::uint64_t tries = 0; tries < 0x7000; ++tries, at += 0x10000) {
#ifdef _WIN32
        if (void* p = VirtualAlloc(reinterpret_cast<void*>(at), kCoopCodeBytes, MEM_RESERVE | MEM_COMMIT,
                                   PAGE_EXECUTE_READWRITE)) {
            return p;
        }
#else
        void* p = mmap(reinterpret_cast<void*>(at), kCoopCodeBytes, PROT_READ | PROT_WRITE | PROT_EXEC,
                       MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
        if (p != MAP_FAILED) {
            return p;
        }
#endif
    }
    return nullptr;
}

void set_env_var(const char* name, const char* value) {
#ifdef _WIN32
    SetEnvironmentVariableA(name, value);
    _putenv_s(name, value);
#else
    setenv(name, value, 1);
#endif
}

}  // namespace

void yt_host_register(const char* app0, const char* serial, const char* title, const char* version) {
    bbnet_configure(app0, serial, title, version);  // first: registering starts the NP threads
    bbnet_register();
    host_log("yt: network and NP imports are the co-op's");
}

extern "C" void bbhost_yt_game_menu(unsigned char* image, std::uint64_t size);

void yt_host_menus(ElfImage* image) {
    // The co-op patches these two inside (AddSouls' hook, the kill reward's echo rate): a rewritten
    // one would leave those never running, so they stay the game's (decomp_install reads this next).
    {
        std::string off = "PlayerIns::vf122,sub_1cfc860";
        if (const char* more = std::getenv("BBHOST_DECOMP_OFF"); more && more[0]) off += std::string{","} + more;
        set_env_var("BBHOST_DECOMP_OFF", off.c_str());
    }
    if (const char* off = std::getenv("BB_YT_GAME_MENU"); off && off[0] == '0') return;  // a test switch
    std::uint64_t end = 0;
    for (const ElfSegment& s : image->segments) {
        if (s.flags & 1) guest_protect_rwx(&image->mem, image->mem.slide + s.va, s.memsz);
        if (s.va + s.memsz > end) end = s.va + s.memsz;
    }
    if (const char* off = std::getenv("BB_YT_GAME_MENU"); off && off[0] == '0') return;  // a test switch
    bbhost_yt_game_menu(reinterpret_cast<unsigned char*>(image->mem.slide), end);
    host_log("yt: game menus in");
}

void yt_host_install(ElfImage* image, const char* app0) {
    std::uint64_t end = 0;
    for (const ElfSegment& s : image->segments) {
        const std::uint32_t flags = (s.flags & 1 ? 1u : 0u) | (s.flags & 2 ? 2u : 0u) | (s.flags & 4 ? 4u : 0u);
        bbcoop_note_segment(image->mem.slide + s.va, s.memsz, flags);
        if (s.flags & 1) guest_protect_rwx(&image->mem, image->mem.slide + s.va, s.memsz);  // the co-op code patches at run time too
        if (s.va + s.memsz > end) end = s.va + s.memsz;
    }
    void* code = code_near(image->mem.slide + image->mem.size);
    host_log("yt: image at 0x%llx, %llu MiB; hooks' code at %p", static_cast<unsigned long long>(image->mem.slide),
             static_cast<unsigned long long>(end >> 20), code);
    bbcoop_install(reinterpret_cast<unsigned char*>(image->mem.slide), end, code, code ? kCoopCodeBytes : 0, app0);
}

extern "C" int bbport_prepare_map(const char* dvdroot, const char* user_dir);

void yt_host_args(int* argc, char*** argv) {
    // The launcher's Prepare the 3D map: draws the map's pictures and ends, no game.
    if (*argc == 4 && !std::strcmp((*argv)[1], "--prepare-map")) {
        std::fflush(nullptr);
        const int result = bbport_prepare_map((*argv)[2], (*argv)[3]);
        std::fflush(nullptr);
        // Not through the DLLs' exit handlers: the host's threads, already running, can hold them up.
#ifdef _WIN32
        TerminateProcess(GetCurrentProcess(), static_cast<UINT>(result));
#else
        _exit(result);
#endif
    }
    std::string app0, user;
    for (int i = 1; i + 1 < *argc; ++i) {
        if (!std::strcmp((*argv)[i], "--app0")) app0 = (*argv)[i + 1];
        if (!std::strcmp((*argv)[i], "--user")) user = (*argv)[i + 1];
    }
    if (app0.empty() || user.empty()) return;  // bbhost's own command line
    std::error_code ec;
    const std::filesystem::path dir = std::filesystem::path{user} / "bbhost";
    std::filesystem::create_directories(dir, ec);
    const auto slashes = [](std::string text) {
        std::replace(text.begin(), text.end(), char(0x5C), '/');
        return text;
    };
    const std::string settings = (dir / "bbsc-yt.toml").string();
    std::ofstream toml{settings, std::ios::trunc};
    toml << "# Written by BBSC: Yharnam Together at every start; the launcher decides these.\n"
         << "[paths]\napp0 = \"" << slashes(app0) << "\"\neboot = \"" << slashes(app0) << "/eboot.bin\"\ndata = \""
         << slashes(dir.string()) << "\"\n"
         << "[online]\nrequire_account = false\n[world]\nfive_players = false\n[startup]\nsetup_window = false\n[update]\ncheck = false\n";
    // bbhost's own default is the game's 30; the launcher's frame rate is what counts here.
    const char* fps_env = std::getenv("BB_FPS");
    const char* limit_env = std::getenv("BB_FPS_LIMIT");
    const std::string fps = fps_env ? fps_env : "60";
    const int limit = limit_env ? std::atoi(limit_env) : 0;
    const int cap = fps == "30" ? 30 : fps == "90" ? 90 : fps == "uncap" ? (limit > 0 ? limit : 120) : 60;
    const char* yt_off = std::getenv("BB_YT_OFF");
    if (!yt_off || !std::strstr(yt_off, "fpscap")) toml << "[video]\nfps_cap = " << cap << "\n";
    toml.close();
    // One save for both: bbhost's save folder is the launcher's (user\savedata\1\CUSA00207), where
    // the character's backups and the co-op's per-save files already are.
    const std::filesystem::path saves = dir / "saves" / "SPRJ0005";
    const std::filesystem::path theirs = std::filesystem::path{user} / "savedata" / "1" / "CUSA00207" / "SPRJ0005";
    std::filesystem::create_directories(theirs, ec);
    if (!std::filesystem::exists(saves, ec)) {
        std::filesystem::create_directories(saves.parent_path(), ec);
#ifdef _WIN32
        std::string command = "cmd /c mklink /J \"" + saves.string() + "\" \"" + theirs.string() + "\"";
        STARTUPINFOA si{};
        si.cb = sizeof(si);
        PROCESS_INFORMATION pi{};
        if (CreateProcessA(nullptr, command.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
            WaitForSingleObject(pi.hProcess, 10000);
            CloseHandle(pi.hThread);
            CloseHandle(pi.hProcess);
        }
#else
        std::filesystem::create_directory_symlink(theirs, saves, ec);
#endif
        host_log("yt: saves: %s -> %s", saves.string().c_str(), theirs.string().c_str());
    }
    set_env_var("BBHOST_CONFIG_DIR", dir.string().c_str());
    static std::string program = (*argv)[0], flag = "--config", path = settings;
    static char* args[] = {program.data(), flag.data(), path.data(), nullptr};
    *argc = 3;
    *argv = args;
    host_log("yt: started by the launcher: game %s, user folder %s", app0.c_str(), user.c_str());
}
