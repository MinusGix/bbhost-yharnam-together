// BBSC: BBport's overlay on bbhost's presenter and window pump.
#pragma once

#include <vulkan/vulkan.h>

#include <cstdint>

union SDL_Event;
struct SDL_Window;

// Presenter, with its swapchain.
void yt_ui_init(VkInstance instance, VkPhysicalDevice phys, VkDevice device, std::uint32_t family, VkQueue queue,
                VkFormat format, std::uint32_t image_count);
// Presenter: anything to draw this frame; then draws over `view` (colour-attachment layout, not in
// a rendering). `game`: where the game's picture is.
bool yt_ui_visible();
void yt_ui_record(VkCommandBuffer cmd, VkImageView view, VkExtent2D extent, VkRect2D game);
// Pump thread: true when the overlay took the event.
bool yt_ui_event(const SDL_Event& e);
void yt_ui_tick(SDL_Window* window);
// The game's pad read (its thread), what BBport's C runtime does there: the overlay holds the pad
// neutral while it is up, and party death, the free camera and the cutscene vote see the rest.
void yt_ui_pad(std::uint32_t* buttons, std::uint8_t* lx, std::uint8_t* ly, std::uint8_t* rx, std::uint8_t* ry,
               std::uint8_t* l2, std::uint8_t* r2);
// The screens that want the pointer are up: the mouse does not turn the camera.
bool yt_ui_menu_open();
// A co-op camera (spectating, the free camera) took the mouse's motion.
bool yt_ui_camera_mouse(float dx, float dy);
// The team's loading screen holds the game's sound.
bool yt_ui_sound_held();
// The game unlocked a trophy: the party gets it too.
void yt_ui_trophy(int id);
// The overlay holds the game's input.
bool yt_ui_captures_input();
