// BBSC: what BBport's overlay and co-op code ask of BBport's renderer and C runtime that bbhost
// answers another way, or that this first bbhost build leaves out (pad rebinding: bbhost's own F10
// controls stand in).
#include "video_core/renderer_vulkan/vk_common.h"

VULKAN_HPP_DEFAULT_DISPATCH_LOADER_DYNAMIC_STORAGE

// The live 3D map's own allocator.
#define VMA_STATIC_VULKAN_FUNCTIONS 0
#define VMA_DYNAMIC_VULKAN_FUNCTIONS 1
#define VMA_IMPLEMENTATION
#include "vk_mem_alloc.h"

#include <cstdint>
#include <cstring>
#include <memory>
#include <span>
#include <string>

#include "bbport_guest_hooks.h"
#include "bbport_map_3d.h"
#include "video_core/renderer_vulkan/vk_shader_util.h"
#include "hle/modules.h"
#include "host/window.h"
#include "log.h"

namespace BbGuestHooks {
HudShift HudEdgeShift() { return {}; }
}  // namespace BbGuestHooks

// The live 3D map's shaders come compiled; here they become modules.
namespace Vulkan {
vk::ShaderModule CompileSPV(std::span<const u32> code, vk::Device device) {
    vk::ShaderModuleCreateInfo info{};
    info.codeSize = code.size_bytes();
    info.pCode = code.data();
    return device.createShaderModule(info).value;
}
}  // namespace Vulkan


extern "C" {

int bbgpu_text_input_begin(const char* initial_utf8, const char* prompt_utf8) {
    host_text_entry_begin(initial_utf8 ? initial_utf8 : "", 64, false, prompt_utf8);
    return 1;
}
int bbgpu_text_input_poll(char* out_utf8, std::uint64_t size) {
    std::string text;
    const int state = host_text_entry_poll(text);
    if (state == 0) return 0;
    if (out_utf8 && size) {
        std::strncpy(out_utf8, text.c_str(), size - 1);
        out_utf8[size - 1] = 0;
    }
    host_text_entry_end();
    return state;
}

int runtime_memory_is_mapped(std::uintptr_t address, std::uint64_t size) { return hle_kernel_va_mapped(address, size) ? 1 : 0; }
void runtime_memory_note_write(std::uintptr_t, std::uint64_t) {}
void runtime_memory_read_backing(std::uintptr_t address, void* data, std::uint64_t size) {
    if (hle_kernel_va_readable(address, size)) {
        std::memcpy(data, reinterpret_cast<const void*>(address), size);
    } else {
        std::memset(data, 0, size);
    }
}

int runtime_pad_input_count(void) { return 0; }
const char* runtime_pad_input_name(int) { return ""; }
int runtime_pad_input_takes_pad(int) { return 0; }
void runtime_pad_binding_text(int, int, char* out, std::size_t size) {
    if (out && size) out[0] = 0;
}
void runtime_pad_reload_controls(void) {}
void runtime_restart(void) { host_log("yt: the overlay asked for a restart: bbhost needs a new start for this setting"); }

}  // extern "C"
