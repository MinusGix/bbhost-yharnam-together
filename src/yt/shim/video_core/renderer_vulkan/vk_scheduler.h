// BBSC: BBport's overlay takes this lock around its uploads; on bbhost nothing else holds it.
#pragma once
#include <mutex>

namespace Vulkan {
class Scheduler {
public:
    static inline std::mutex submit_mutex;
};
}  // namespace Vulkan
