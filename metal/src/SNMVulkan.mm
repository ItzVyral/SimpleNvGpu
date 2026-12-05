// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// Contexte Vulkan 1.3 : instance, choix du GPU, device, utilitaires.
#import "SNMCommon.h"
#include <cstring>
#include <cstdlib>

static bool hasExtension(const std::vector<VkExtensionProperties> &list, const char *name) {
    for (auto &e : list) if (strcmp(e.extensionName, name) == 0) return true;
    return false;
}

bool SNMVkCreate(SNMVk *vk, NSString **error) {
    auto fail = [&](NSString *msg) { if (error) *error = msg; SNMVkDestroy(vk); return false; };

    // --- Instance ---
    uint32_t n = 0;
    vkEnumerateInstanceExtensionProperties(nullptr, &n, nullptr);
    std::vector<VkExtensionProperties> instExts(n);
    vkEnumerateInstanceExtensionProperties(nullptr, &n, instExts.data());

    std::vector<const char *> enabledInst;
    VkInstanceCreateFlags instFlags = 0;
    // Requis par le loader macOS pour énumérer les pilotes « portability » (MoltenVK).
    if (hasExtension(instExts, VK_KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME)) {
        enabledInst.push_back(VK_KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME);
        instFlags |= VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR;
    }
    if (hasExtension(instExts, VK_KHR_GET_PHYSICAL_DEVICE_PROPERTIES_2_EXTENSION_NAME))
        enabledInst.push_back(VK_KHR_GET_PHYSICAL_DEVICE_PROPERTIES_2_EXTENSION_NAME);

    VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO};
    app.pApplicationName = "SimpleNvMetal";
    app.applicationVersion = VK_MAKE_VERSION(0, 3, 0);
    app.pEngineName = "SimpleNvMetal";
    app.apiVersion = VK_API_VERSION_1_3;

    VkInstanceCreateInfo ici{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
    ici.flags = instFlags;
    ici.pApplicationInfo = &app;
    ici.enabledExtensionCount = (uint32_t)enabledInst.size();
    ici.ppEnabledExtensionNames = enabledInst.data();
    if (vkCreateInstance(&ici, nullptr, &vk->instance) != VK_SUCCESS)
        return fail(@"vkCreateInstance a échoué (loader Vulkan absent ?)");

    // --- GPU : NVIDIA (0x10DE) en priorité ; autre GPU seulement si SNM_ANY_DEVICE=1 ---
    vkEnumeratePhysicalDevices(vk->instance, &n, nullptr);
    std::vector<VkPhysicalDevice> devs(n);
    vkEnumeratePhysicalDevices(vk->instance, &n, devs.data());
    const bool anyDevice = getenv("SNM_ANY_DEVICE") != nullptr;
    for (VkPhysicalDevice d : devs) {
        VkPhysicalDeviceProperties p;
        vkGetPhysicalDeviceProperties(d, &p);
        if (VK_API_VERSION_MINOR(p.apiVersion) < 3 && VK_API_VERSION_MAJOR(p.apiVersion) == 1) continue;
        if (p.vendorID == 0x10DE) { vk->phys = d; break; }
        if (anyDevice && !vk->phys) vk->phys = d;
    }
    if (!vk->phys) return fail(@"aucun GPU Vulkan 1.3 NVIDIA (SNM_ANY_DEVICE=1 pour tester sur un autre GPU)");

    vkGetPhysicalDeviceProperties(vk->phys, &vk->props);
    vkGetPhysicalDeviceMemoryProperties(vk->phys, &vk->mem);

    VkPhysicalDeviceSubgroupProperties sg{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SUBGROUP_PROPERTIES};
    VkPhysicalDeviceProperties2 p2{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2};
    p2.pNext = &sg;
    vkGetPhysicalDeviceProperties2(vk->phys, &p2);
    if (sg.subgroupSize) vk->subgroupSize = sg.subgroupSize;

    // --- File graphique + compute ---
    vkGetPhysicalDeviceQueueFamilyProperties(vk->phys, &n, nullptr);
    std::vector<VkQueueFamilyProperties> qf(n);
    vkGetPhysicalDeviceQueueFamilyProperties(vk->phys, &n, qf.data());
    bool found = false;
    for (uint32_t i = 0; i < n; i++) {
        if ((qf[i].queueFlags & (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT)) ==
            (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT)) { vk->queueFamily = i; found = true; break; }
    }
    if (!found) return fail(@"pas de file graphique+compute");

    // --- Extensions et fonctionnalités ---
    vkEnumerateDeviceExtensionProperties(vk->phys, nullptr, &n, nullptr);
    std::vector<VkExtensionProperties> devExts(n);
    vkEnumerateDeviceExtensionProperties(vk->phys, nullptr, &n, devExts.data());
    if (!hasExtension(devExts, VK_KHR_PUSH_DESCRIPTOR_EXTENSION_NAME))
        return fail(@"VK_KHR_push_descriptor requis");
    std::vector<const char *> enabledDev = {VK_KHR_PUSH_DESCRIPTOR_EXTENSION_NAME};
    // La spec impose d'activer portability_subset quand le pilote l'expose.
    if (hasExtension(devExts, "VK_KHR_portability_subset")) enabledDev.push_back("VK_KHR_portability_subset");

    VkPhysicalDeviceVulkan12Features f12{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES};
    VkPhysicalDeviceVulkan13Features f13{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES};
    VkPhysicalDeviceFeatures2 f2{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2};
    f2.pNext = &f12;
    f12.pNext = &f13;
    vkGetPhysicalDeviceFeatures2(vk->phys, &f2);
    if (!f13.dynamicRendering || !f13.synchronization2)
        return fail(@"dynamicRendering et synchronization2 requis");

    // On n'active que ce qu'on utilise.
    VkPhysicalDeviceVulkan12Features e12{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES};
    VkPhysicalDeviceVulkan13Features e13{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES};
    VkPhysicalDeviceFeatures2 e2{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2};
    e2.pNext = &e12;
    e12.pNext = &e13;
    e12.bufferDeviceAddress = f12.bufferDeviceAddress;   // MTLBuffer.gpuAddress (Metal 3)
    e12.timelineSemaphore = f12.timelineSemaphore;
    e12.descriptorIndexing = f12.descriptorIndexing;
    e13.dynamicRendering = VK_TRUE;
    e13.synchronization2 = VK_TRUE;
    e2.features.samplerAnisotropy = f2.features.samplerAnisotropy;
    e2.features.independentBlend = f2.features.independentBlend;
    e2.features.depthClamp = f2.features.depthClamp;
    e2.features.fillModeNonSolid = f2.features.fillModeNonSolid;
    e2.features.textureCompressionBC = f2.features.textureCompressionBC;
    vk->bufferDeviceAddress = f12.bufferDeviceAddress;

    float prio = 1.0f;
    VkDeviceQueueCreateInfo qci{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
    qci.queueFamilyIndex = vk->queueFamily;
    qci.queueCount = 1;
    qci.pQueuePriorities = &prio;

    VkDeviceCreateInfo dci{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
    dci.pNext = &e2;
    dci.queueCreateInfoCount = 1;
    dci.pQueueCreateInfos = &qci;
    dci.enabledExtensionCount = (uint32_t)enabledDev.size();
    dci.ppEnabledExtensionNames = enabledDev.data();
    if (vkCreateDevice(vk->phys, &dci, nullptr, &vk->device) != VK_SUCCESS)
        return fail(@"vkCreateDevice a échoué");

    vkGetDeviceQueue(vk->device, vk->queueFamily, 0, &vk->queue);
    vk->cmdPushDescriptorSet = (PFN_vkCmdPushDescriptorSetKHR)
        vkGetDeviceProcAddr(vk->device, "vkCmdPushDescriptorSetKHR");
    if (!vk->cmdPushDescriptorSet) return fail(@"vkCmdPushDescriptorSetKHR introuvable");

    VkCommandPoolCreateInfo pci{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
    pci.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT | VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
    pci.queueFamilyIndex = vk->queueFamily;
    if (vkCreateCommandPool(vk->device, &pci, nullptr, &vk->oneShotPool) != VK_SUCCESS)
        return fail(@"vkCreateCommandPool a échoué");

    SNM_LOG(@"Vulkan : %s (vendor 0x%04x device 0x%04x, API %u.%u.%u, subgroup %u)",
            vk->props.deviceName, vk->props.vendorID, vk->props.deviceID,
            VK_API_VERSION_MAJOR(vk->props.apiVersion), VK_API_VERSION_MINOR(vk->props.apiVersion),
            VK_API_VERSION_PATCH(vk->props.apiVersion), vk->subgroupSize);
    return true;
}

void SNMVkDestroy(SNMVk *vk) {
    if (vk->device) {
        vkDeviceWaitIdle(vk->device);
        if (vk->oneShotPool) vkDestroyCommandPool(vk->device, vk->oneShotPool, nullptr);
        vkDestroyDevice(vk->device, nullptr);
    }
    if (vk->instance) vkDestroyInstance(vk->instance, nullptr);
    vk->oneShotPool = VK_NULL_HANDLE;
    vk->device = VK_NULL_HANDLE;
    vk->instance = VK_NULL_HANDLE;
}

int32_t SNMVkMemoryType(const SNMVk *vk, uint32_t typeBits, VkMemoryPropertyFlags required) {
    for (uint32_t i = 0; i < vk->mem.memoryTypeCount; i++) {
        if ((typeBits & (1u << i)) && (vk->mem.memoryTypes[i].propertyFlags & required) == required)
            return (int32_t)i;
    }
    return -1;
}

bool SNMVkOneShot(SNMVk *vk, void (^record)(VkCommandBuffer cmd)) {
    std::lock_guard<std::mutex> g(vk->oneShotLock);
    VkCommandBufferAllocateInfo ai{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
    ai.commandPool = vk->oneShotPool;
    ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
    ai.commandBufferCount = 1;
    VkCommandBuffer cmd;
    if (vkAllocateCommandBuffers(vk->device, &ai, &cmd) != VK_SUCCESS) return false;

    VkCommandBufferBeginInfo bi{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    vkBeginCommandBuffer(cmd, &bi);
    record(cmd);
    vkEndCommandBuffer(cmd);

    VkFenceCreateInfo fci{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    VkFence fence;
    vkCreateFence(vk->device, &fci, nullptr, &fence);
    VkSubmitInfo si{VK_STRUCTURE_TYPE_SUBMIT_INFO};
    si.commandBufferCount = 1;
    si.pCommandBuffers = &cmd;
    VkResult r;
    {
        std::lock_guard<std::mutex> q(vk->queueLock);
        r = vkQueueSubmit(vk->queue, 1, &si, fence);
    }
    if (r == VK_SUCCESS) r = vkWaitForFences(vk->device, 1, &fence, VK_TRUE, UINT64_MAX);
    vkDestroyFence(vk->device, fence, nullptr);
    vkFreeCommandBuffers(vk->device, vk->oneShotPool, 1, &cmd);
    return r == VK_SUCCESS;
}

bool SNMVkHostBuffer(SNMVk *vk, VkDeviceSize size, VkBufferUsageFlags usage,
                     VkBuffer *buf, VkDeviceMemory *mem, void **mapped) {
    VkBufferCreateInfo bci{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
    bci.size = size ? size : 4;
    bci.usage = usage;
    bci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    if (vkCreateBuffer(vk->device, &bci, nullptr, buf) != VK_SUCCESS) return false;
    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(vk->device, *buf, &req);
    int32_t type = SNMVkMemoryType(vk, req.memoryTypeBits,
                                   VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    if (type < 0) { vkDestroyBuffer(vk->device, *buf, nullptr); return false; }
    VkMemoryAllocateInfo mai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    mai.allocationSize = req.size;
    mai.memoryTypeIndex = (uint32_t)type;
    if (vkAllocateMemory(vk->device, &mai, nullptr, mem) != VK_SUCCESS) {
        vkDestroyBuffer(vk->device, *buf, nullptr);
        return false;
    }
    vkBindBufferMemory(vk->device, *buf, *mem, 0);
    if (vkMapMemory(vk->device, *mem, 0, VK_WHOLE_SIZE, 0, mapped) != VK_SUCCESS) {
        SNMVkFreeBuffer(vk, *buf, *mem);
        return false;
    }
    return true;
}

void SNMVkFreeBuffer(SNMVk *vk, VkBuffer buf, VkDeviceMemory mem) {
    if (buf) vkDestroyBuffer(vk->device, buf, nullptr);
    if (mem) vkFreeMemory(vk->device, mem, nullptr);
}

void SNMVkFullBarrier(VkCommandBuffer cmd) {
    VkMemoryBarrier2 mb{VK_STRUCTURE_TYPE_MEMORY_BARRIER_2};
    mb.srcStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT;
    mb.srcAccessMask = VK_ACCESS_2_MEMORY_WRITE_BIT;
    mb.dstStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT;
    mb.dstAccessMask = VK_ACCESS_2_MEMORY_READ_BIT | VK_ACCESS_2_MEMORY_WRITE_BIT;
    VkDependencyInfo di{VK_STRUCTURE_TYPE_DEPENDENCY_INFO};
    di.memoryBarrierCount = 1;
    di.pMemoryBarriers = &mb;
    vkCmdPipelineBarrier2(cmd, &di);
}
