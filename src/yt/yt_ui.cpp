// BBSC: BBport's overlay (cmake/bbsc_yt.cmake) on bbhost's presenter and window pump: its own ImGui
// context beside the menus' (host/ingame_menu.cpp).
#include "video_core/renderer_vulkan/vk_common.h"

#include "yt/yt_ui.h"

#include <SDL3/SDL.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <SDL3/SDL_vulkan.h>
#endif

#include "bbcoop.h"
#include "bbport_game_menu.h"
#include "bbport_overlay.h"
#include "bbport_save_editor.h"
#include "imgui.h"
#include "log.h"
#include <cstdio>
#include <cstdlib>
#include <string>
#include "video_core/renderer_vulkan/vk_instance.h"

thread_local ImGuiContext* MyImGuiTLS = nullptr;

namespace {

// A test switch: BB_YT_OFF names the seams to leave out, to tell which one a bug comes from.
bool yt_off(const char* name) {
    static const std::string off = [] { const char* e = std::getenv("BB_YT_OFF"); return std::string{e ? e : ""}; }();
    return off.find(name) != std::string::npos;
}

ImGuiContext* g_ctx = nullptr;
Vulkan::Instance g_instance;
bool g_ready = false;

}  // namespace

void yt_ui_init(VkInstance instance, VkPhysicalDevice phys, VkDevice device, std::uint32_t family, VkQueue queue,
                VkFormat format, std::uint32_t image_count) {
    if (g_ready) return;  // a rebuilt swapchain: same device, same format
    g_instance.instance = instance;
    g_instance.physical = phys;
    g_instance.device = device;
    g_instance.queue = queue;
    g_instance.family = family;
#ifdef _WIN32
    VULKAN_HPP_DEFAULT_DISPATCHER.init(reinterpret_cast<PFN_vkGetInstanceProcAddr>(
        GetProcAddress(GetModuleHandleA("vulkan-1.dll"), "vkGetInstanceProcAddr")));
#else
    VULKAN_HPP_DEFAULT_DISPATCHER.init(
        reinterpret_cast<PFN_vkGetInstanceProcAddr>(SDL_Vulkan_GetVkGetInstanceProcAddr()));
#endif
    VULKAN_HPP_DEFAULT_DISPATCHER.init(vk::Instance{instance}, vk::Device{device});
    VmaVulkanFunctions functions{};
    functions.vkGetInstanceProcAddr = VULKAN_HPP_DEFAULT_DISPATCHER.vkGetInstanceProcAddr;
    functions.vkGetDeviceProcAddr = VULKAN_HPP_DEFAULT_DISPATCHER.vkGetDeviceProcAddr;
    VmaAllocatorCreateInfo allocator{};
    allocator.physicalDevice = phys;
    allocator.device = device;
    allocator.instance = instance;
    allocator.vulkanApiVersion = VK_API_VERSION_1_3;
    allocator.pVulkanFunctions = &functions;
    if (vmaCreateAllocator(&allocator, &g_instance.allocator) != VK_SUCCESS) {
        host_log("yt: no allocator for the live 3D map");
    }
    ImGui::SetCurrentContext(nullptr);
    BbOverlay::Init(g_instance, static_cast<vk::Format>(format), image_count);
    g_ctx = ImGui::GetCurrentContext();
    g_ready = g_ctx != nullptr;
    host_log("yt: overlay %s", g_ready ? "ready" : "failed");
}

bool yt_ui_visible() {
    if (!g_ready) return false;
    if (!yt_off("poll")) BbGameMenu::Poll();  // what changed on the port's System menu pages
    ImGui::SetCurrentContext(g_ctx);
    return BbOverlay::Visible();
}

void yt_ui_record(VkCommandBuffer cmd, VkImageView view, VkExtent2D extent, VkRect2D game) {
    if (!g_ready) return;
    ImGui::SetCurrentContext(g_ctx);
    BbOverlay::Render(vk::CommandBuffer{cmd}, vk::ImageView{view}, vk::Extent2D{extent.width, extent.height},
                      vk::Rect2D{vk::Offset2D{game.offset.x, game.offset.y},
                                 vk::Extent2D{game.extent.width, game.extent.height}});
}

bool yt_ui_event(const SDL_Event& e) {
    if (!g_ready) return false;
    ImGui::SetCurrentContext(g_ctx);
    return BbOverlay::HandleEvent(e);
}

void yt_ui_tick(SDL_Window* window) {
    if (!g_ready) return;
    ImGui::SetCurrentContext(g_ctx);
    BbOverlay::UpdateTextInput(window);
    BbOverlay::Tick();
    BbOverlay::TestTick();
}

bool yt_ui_menu_open() { return !yt_off("pointer") && g_ready && BbOverlay::MenuOpen(); }
bool yt_ui_camera_mouse(float dx, float dy) { return !yt_off("mouse") && bbcoop_camera_mouse(dx, dy) != 0; }
bool yt_ui_sound_held() { return !yt_off("sound") && bbcoop_sound_held() != 0; }
void yt_ui_trophy(int id) {
    if (!yt_off("trophy")) bbcoop_trophy_unlocked(id);
}

extern "C" void bbhost_yt_game_menu(unsigned char* image, std::uint64_t size) {
    BbGameMenu::PatchImage(image, size);
    BbSaveEditor::SetImage(image);
    std::fflush(stdout);  // what went in or not, in the console log even if the game later dies
}

extern "C" void bbgpu_game_thread_tick(void);

void yt_ui_pad(std::uint32_t* buttons, std::uint8_t* lx, std::uint8_t* ly, std::uint8_t* rx, std::uint8_t* ry,
               std::uint8_t* l2, std::uint8_t* r2) {
    constexpr std::uint32_t kOptions = 0x8, kCircle = 0x2000;
    static bool hold_after_capture = false;
    bbgpu_game_thread_tick();
    if (yt_ui_captures_input()) {
        *buttons = 0;
        *lx = *ly = *rx = *ry = 128;
        *l2 = *r2 = 0;
        hold_after_capture = true;
        if (bbcoop_cutscene_skip()) *buttons = kOptions;
        if (bbcoop_team_menu_back()) *buttons |= kCircle;
        return;
    }
    // The touchpad held opens the map, a double tap pings; a single tap is the game's, late.
    if (!yt_off("touch")) {
        constexpr std::uint32_t kTouchpad = 0x100000;
        constexpr std::uint64_t kHold = 450, kTap = 120, kDouble = 250;
        static std::uint64_t since = 0, lone_until = 0, tap_until = 0;
        static bool fired = false;
#ifdef _WIN32
        const std::uint64_t now = GetTickCount64();
#else
        const std::uint64_t now = SDL_GetTicks();
#endif
        const bool down = (*buttons & kTouchpad) != 0;
        if (lone_until && now >= lone_until) {
            tap_until = lone_until + kTap;
            lone_until = 0;
        }
        if (down) {
            if (!since) {
                since = now;
                fired = false;
                if (lone_until) {
                    lone_until = 0;
                    fired = true;
                    bbcoop_ping_aim();
                }
            }
            if (!fired && now - since >= kHold) {
                fired = true;
                bbcoop_map_from_pad();
            }
        } else if (since) {
            if (!fired) lone_until = now + kDouble;
            since = 0;
        }
        *buttons &= ~kTouchpad;
        if (!down && now < tap_until) *buttons |= kTouchpad;
    }
    std::uint8_t sticks[4] = {*lx, *ly, *rx, *ry};
    bbcoop_party_death_pad(buttons, sticks, l2, r2);
    bbcoop_free_camera_pad(buttons, sticks, l2, r2);
    *lx = sticks[0];
    *ly = sticks[1];
    *rx = sticks[2];
    *ry = sticks[3];
    if (hold_after_capture) {
        if (*buttons) *buttons = 0;
        else hold_after_capture = false;
    }
    const int vote = bbcoop_cutscene_vote_pad((*buttons & kOptions) != 0);
    if (vote == 1) *buttons &= ~kOptions;
    else if (vote == 2) *buttons |= kOptions;
    if (bbcoop_cutscene_skip()) *buttons |= kOptions;
    if (bbcoop_team_menu_back()) *buttons |= kCircle;
}

bool yt_ui_captures_input() { return g_ready && BbOverlay::CapturesInput(); }
