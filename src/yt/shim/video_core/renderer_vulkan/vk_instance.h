// BBSC: what BBport's overlay asks of its renderer's Vulkan instance, here from bbhost's presenter.
#pragma once
#include "common/types.h"
#include "video_core/renderer_vulkan/vk_common.h"

#include <vk_mem_alloc.h>

namespace Vulkan {
class Instance {
public:
    vk::Instance GetInstance() const { return instance; }
    vk::PhysicalDevice GetPhysicalDevice() const { return physical; }
    vk::Device GetDevice() const { return device; }
    vk::Queue GetGraphicsQueue() const { return queue; }
    u32 GetGraphicsQueueFamilyIndex() const { return family; }
    u32 ApiVersion() const { return VK_API_VERSION_1_3; }
    VmaAllocator GetAllocator() const { return allocator; }

    vk::Instance instance;
    vk::PhysicalDevice physical;
    vk::Device device;
    vk::Queue queue;
    u32 family = 0;
    VmaAllocator allocator = nullptr;
};
}  // namespace Vulkan
