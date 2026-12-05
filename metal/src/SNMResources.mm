// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// Ressources : MTLBuffer, MTLTexture, MTLSamplerState, MTLDepthStencilState.
//
// Choix simplificateur (docs/metal-layer.md § Synchronisation) : toutes les
// images vivent en VK_IMAGE_LAYOUT_GENERAL du début à la fin. Aucune
// transition de layout n'est à suivre ; coût en performance accepté pour l'instant.
#import "SNMCommon.h"
#include <map>

static MTLStorageMode SNMStorageMode(MTLResourceOptions o) {
    return (MTLStorageMode)((o & MTLResourceStorageModeMask) >> MTLResourceStorageModeShift);
}

// ===========================================================================
// SNMBuffer
// ===========================================================================

@implementation SNMBuffer {
    __weak SNMDevice  *_device;
    NSUInteger         _length;
    MTLResourceOptions _options;
    NSString          *_label;
}

- (instancetype)initWithDevice:(SNMDevice *)device length:(NSUInteger)length options:(MTLResourceOptions)options {
    if (!(self = [super init])) return nil;
    _device = device;
    _length = length;
    _options = options;
    SNMVk *vk = &device->vk;

    VkBufferCreateInfo bci{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
    bci.size = length ? length : 4;
    bci.usage = VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT |
                VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT |
                VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | VK_BUFFER_USAGE_INDEX_BUFFER_BIT |
                VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT;
    if (vk->bufferDeviceAddress) bci.usage |= VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT;
    bci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    if (vkCreateBuffer(vk->device, &bci, nullptr, &buffer) != VK_SUCCESS) return nil;

    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(vk->device, buffer, &req);

    const bool hostVisible = SNMStorageMode(options) != MTLStorageModePrivate;
    int32_t type = -1;
    if (hostVisible) {
        // Avec Resizable BAR, un type DEVICE_LOCAL + HOST_VISIBLE existe : on le préfère.
        type = SNMVkMemoryType(vk, req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT |
                               VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
        if (type < 0) type = SNMVkMemoryType(vk, req.memoryTypeBits,
                                             VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    } else {
        type = SNMVkMemoryType(vk, req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    }
    if (type < 0) { vkDestroyBuffer(vk->device, buffer, nullptr); buffer = VK_NULL_HANDLE; return nil; }

    VkMemoryAllocateFlagsInfo flags{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_FLAGS_INFO};
    flags.flags = VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT;
    VkMemoryAllocateInfo mai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    mai.pNext = vk->bufferDeviceAddress ? &flags : nullptr;
    mai.allocationSize = req.size;
    mai.memoryTypeIndex = (uint32_t)type;
    if (vkAllocateMemory(vk->device, &mai, nullptr, &memory) != VK_SUCCESS) {
        vkDestroyBuffer(vk->device, buffer, nullptr);
        buffer = VK_NULL_HANDLE;
        return nil;
    }
    vkBindBufferMemory(vk->device, buffer, memory, 0);
    mapped = nullptr;
    if (hostVisible) vkMapMemory(vk->device, memory, 0, VK_WHOLE_SIZE, 0, &mapped);
    return self;
}

- (void)dealloc {
    SNMDevice *d = _device;
    if (!d) return;
    SNMVkFreeBuffer(&d->vk, buffer, memory);  // vkFreeMemory démappe implicitement
}

- (id<MTLDevice>)device { return _device; }
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)label { _label = [label copy]; }
- (NSUInteger)length { return _length; }
- (void *)contents { return mapped; }
- (MTLResourceOptions)resourceOptions { return _options; }
- (MTLStorageMode)storageMode { return SNMStorageMode(_options); }
- (MTLCPUCacheMode)cpuCacheMode { return MTLCPUCacheModeDefaultCache; }
- (MTLHazardTrackingMode)hazardTrackingMode { return MTLHazardTrackingModeTracked; }
- (NSUInteger)allocatedSize { return _length; }
- (void)didModifyRange:(NSRange)range { /* mémoire cohérente : rien à faire */ }

- (uint64_t)gpuAddress {
    SNMDevice *d = _device;
    if (!d || !d->vk.bufferDeviceAddress) return 0;
    VkBufferDeviceAddressInfo info{VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO};
    info.buffer = buffer;
    return vkGetBufferDeviceAddress(d->vk.device, &info);
}

@end

// ===========================================================================
// SNMTexture
// ===========================================================================

@implementation SNMTexture {
    __weak SNMDevice *_device;
    MTLTextureType    _type;
    MTLPixelFormat    _format;
    NSUInteger        _width, _height, _depth, _mips, _arrayLength, _samples;
    MTLTextureUsage   _usage;
    MTLStorageMode    _storage;
    NSString         *_label;
    std::map<uint64_t, VkImageView> _attachmentViews;
}

- (instancetype)initWithDevice:(SNMDevice *)device descriptor:(MTLTextureDescriptor *)desc {
    if (!(self = [super init])) return nil;
    _device = device;
    _type = desc.textureType;
    _format = desc.pixelFormat;
    _width = desc.width; _height = desc.height; _depth = desc.depth;
    _mips = desc.mipmapLevelCount; _arrayLength = desc.arrayLength; _samples = desc.sampleCount;
    _usage = desc.usage;
    _storage = desc.storageMode;
    SNMVk *vk = &device->vk;

    vkFormat = SNMPixelFormat(_format);
    if (vkFormat == VK_FORMAT_UNDEFINED) {
        SNM_LOG(@"format de pixel %lu non pris en charge", (unsigned long)_format);
        return nil;
    }
    const bool depth = SNMIsDepthFormat(_format);

    VkImageCreateInfo ici{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
    ici.format = vkFormat;
    ici.extent = {(uint32_t)_width, (uint32_t)MAX(_height, 1u), (uint32_t)MAX(_depth, 1u)};
    ici.mipLevels = (uint32_t)MAX(_mips, 1u);
    ici.arrayLayers = (uint32_t)MAX(_arrayLength, 1u);
    ici.samples = (VkSampleCountFlagBits)MAX(_samples, 1u);
    ici.tiling = VK_IMAGE_TILING_OPTIMAL;
    ici.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
    ici.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    VkImageViewType viewType = VK_IMAGE_VIEW_TYPE_2D;
    switch (_type) {
        case MTLTextureType1D:          ici.imageType = VK_IMAGE_TYPE_1D; viewType = VK_IMAGE_VIEW_TYPE_1D; break;
        case MTLTextureType1DArray:     ici.imageType = VK_IMAGE_TYPE_1D; viewType = VK_IMAGE_VIEW_TYPE_1D_ARRAY; break;
        case MTLTextureType2D:
        case MTLTextureType2DMultisample: ici.imageType = VK_IMAGE_TYPE_2D; viewType = VK_IMAGE_VIEW_TYPE_2D; break;
        case MTLTextureType2DArray:
        case MTLTextureType2DMultisampleArray: ici.imageType = VK_IMAGE_TYPE_2D; viewType = VK_IMAGE_VIEW_TYPE_2D_ARRAY; break;
        case MTLTextureTypeCube:
            ici.imageType = VK_IMAGE_TYPE_2D; viewType = VK_IMAGE_VIEW_TYPE_CUBE;
            ici.flags |= VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT; ici.arrayLayers = 6; break;
        case MTLTextureTypeCubeArray:
            ici.imageType = VK_IMAGE_TYPE_2D; viewType = VK_IMAGE_VIEW_TYPE_CUBE_ARRAY;
            ici.flags |= VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT; ici.arrayLayers = 6 * (uint32_t)MAX(_arrayLength, 1u); break;
        case MTLTextureType3D:          ici.imageType = VK_IMAGE_TYPE_3D; viewType = VK_IMAGE_VIEW_TYPE_3D; break;
        default:
            SNM_LOG(@"type de texture %lu non pris en charge", (unsigned long)_type);
            return nil;
    }
    ici.usage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;
    if (_usage & MTLTextureUsageShaderWrite) ici.usage |= VK_IMAGE_USAGE_STORAGE_BIT;
    if (_usage & MTLTextureUsageRenderTarget)
        ici.usage |= depth ? VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT : VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;

    if (vkCreateImage(vk->device, &ici, nullptr, &image) != VK_SUCCESS) return nil;
    VkMemoryRequirements req;
    vkGetImageMemoryRequirements(vk->device, image, &req);
    int32_t type = SNMVkMemoryType(vk, req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    if (type < 0) type = SNMVkMemoryType(vk, req.memoryTypeBits, 0);
    VkMemoryAllocateInfo mai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    mai.allocationSize = req.size;
    mai.memoryTypeIndex = (uint32_t)type;
    if (type < 0 || vkAllocateMemory(vk->device, &mai, nullptr, &memory) != VK_SUCCESS) {
        vkDestroyImage(vk->device, image, nullptr);
        image = VK_NULL_HANDLE;
        return nil;
    }
    vkBindImageMemory(vk->device, image, memory, 0);

    VkImageViewCreateInfo vci{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
    vci.image = image;
    vci.viewType = viewType;
    vci.format = vkFormat;
    vci.subresourceRange = {self.samplingAspect, 0, ici.mipLevels, 0, ici.arrayLayers};
    if (vkCreateImageView(vk->device, &vci, nullptr, &view) != VK_SUCCESS) return nil;

    // Passage unique en GENERAL (voir en-tête).
    VkImage img = image;
    VkImageAspectFlags all = self.allAspects;
    uint32_t mips = ici.mipLevels, layers = ici.arrayLayers;
    SNMVkOneShot(vk, ^(VkCommandBuffer cmd) {
        VkImageMemoryBarrier2 b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2};
        b.srcStageMask = VK_PIPELINE_STAGE_2_NONE;
        b.dstStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT;
        b.dstAccessMask = VK_ACCESS_2_MEMORY_READ_BIT | VK_ACCESS_2_MEMORY_WRITE_BIT;
        b.oldLayout = VK_IMAGE_LAYOUT_UNDEFINED;
        b.newLayout = VK_IMAGE_LAYOUT_GENERAL;
        b.srcQueueFamilyIndex = b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        b.image = img;
        b.subresourceRange = {all, 0, mips, 0, layers};
        VkDependencyInfo di{VK_STRUCTURE_TYPE_DEPENDENCY_INFO};
        di.imageMemoryBarrierCount = 1;
        di.pImageMemoryBarriers = &b;
        vkCmdPipelineBarrier2(cmd, &di);
    });
    return self;
}

- (VkImageAspectFlags)allAspects {
    if (!SNMIsDepthFormat(_format)) return VK_IMAGE_ASPECT_COLOR_BIT;
    if (_format == MTLPixelFormatStencil8) return VK_IMAGE_ASPECT_STENCIL_BIT;
    return VK_IMAGE_ASPECT_DEPTH_BIT | (SNMHasStencil(_format) ? VK_IMAGE_ASPECT_STENCIL_BIT : 0);
}

// Une vue échantillonnée ne peut cibler qu'un seul aspect : profondeur pour D/S.
- (VkImageAspectFlags)samplingAspect {
    if (!SNMIsDepthFormat(_format)) return VK_IMAGE_ASPECT_COLOR_BIT;
    return _format == MTLPixelFormatStencil8 ? VK_IMAGE_ASPECT_STENCIL_BIT : VK_IMAGE_ASPECT_DEPTH_BIT;
}

- (VkImageView)attachmentViewForLevel:(NSUInteger)level slice:(NSUInteger)slice {
    uint64_t key = ((uint64_t)level << 32) | slice;
    auto it = _attachmentViews.find(key);
    if (it != _attachmentViews.end()) return it->second;
    SNMDevice *d = _device;
    VkImageViewCreateInfo vci{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
    vci.image = image;
    vci.viewType = VK_IMAGE_VIEW_TYPE_2D;
    vci.format = vkFormat;
    vci.subresourceRange = {self.allAspects, (uint32_t)level, 1, (uint32_t)slice, 1};
    VkImageView v = VK_NULL_HANDLE;
    vkCreateImageView(d->vk.device, &vci, nullptr, &v);
    _attachmentViews[key] = v;
    return v;
}

- (void)dealloc {
    SNMDevice *d = _device;
    if (!d) return;
    for (auto &kv : _attachmentViews) vkDestroyImageView(d->vk.device, kv.second, nullptr);
    if (view) vkDestroyImageView(d->vk.device, view, nullptr);
    if (image) vkDestroyImage(d->vk.device, image, nullptr);
    if (memory) vkFreeMemory(d->vk.device, memory, nullptr);
}

- (id<MTLDevice>)device { return _device; }
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)label { _label = [label copy]; }
- (MTLTextureType)textureType { return _type; }
- (MTLPixelFormat)pixelFormat { return _format; }
- (NSUInteger)width { return _width; }
- (NSUInteger)height { return _height; }
- (NSUInteger)depth { return _depth; }
- (NSUInteger)mipmapLevelCount { return _mips; }
- (NSUInteger)arrayLength { return _arrayLength; }
- (NSUInteger)sampleCount { return _samples; }
- (MTLTextureUsage)usage { return _usage; }
- (MTLStorageMode)storageMode { return _storage; }
- (BOOL)isFramebufferOnly { return NO; }
- (BOOL)allowGPUOptimizedContents { return YES; }

// --- Copies CPU <-> texture (synchrones, via staging) ---

- (void)replaceRegion:(MTLRegion)region mipmapLevel:(NSUInteger)level slice:(NSUInteger)slice
            withBytes:(const void *)bytes bytesPerRow:(NSUInteger)bpr bytesPerImage:(NSUInteger)bpi {
    SNMDevice *d = _device;
    uint32_t px = SNMPixelFormatBytes(_format);
    if (!d || !px) { SNM_LOG(@"replaceRegion : format compressé/inconnu non pris en charge"); return; }
    NSUInteger depth = MAX(region.size.depth, 1u);
    NSUInteger imageBytes = bpi ? bpi : bpr * region.size.height;
    VkDeviceSize size = imageBytes * depth;
    VkBuffer sb; VkDeviceMemory sm; void *p;
    if (!SNMVkHostBuffer(&d->vk, size, VK_BUFFER_USAGE_TRANSFER_SRC_BIT, &sb, &sm, &p)) return;
    memcpy(p, bytes, size);
    VkImage img = image;
    VkImageAspectFlags aspect = self.samplingAspect;
    SNMVkOneShot(&d->vk, ^(VkCommandBuffer cmd) {
        VkBufferImageCopy c{};
        c.bufferRowLength = (uint32_t)(bpr / px);
        c.bufferImageHeight = (uint32_t)(imageBytes / bpr);
        c.imageSubresource = {aspect, (uint32_t)level, (uint32_t)slice, 1};
        c.imageOffset = {(int32_t)region.origin.x, (int32_t)region.origin.y, (int32_t)region.origin.z};
        c.imageExtent = {(uint32_t)region.size.width, (uint32_t)region.size.height, (uint32_t)depth};
        vkCmdCopyBufferToImage(cmd, sb, img, VK_IMAGE_LAYOUT_GENERAL, 1, &c);
    });
    SNMVkFreeBuffer(&d->vk, sb, sm);
}

- (void)replaceRegion:(MTLRegion)region mipmapLevel:(NSUInteger)level withBytes:(const void *)bytes
          bytesPerRow:(NSUInteger)bpr {
    [self replaceRegion:region mipmapLevel:level slice:0 withBytes:bytes bytesPerRow:bpr bytesPerImage:0];
}

- (void)getBytes:(void *)bytes bytesPerRow:(NSUInteger)bpr bytesPerImage:(NSUInteger)bpi
      fromRegion:(MTLRegion)region mipmapLevel:(NSUInteger)level slice:(NSUInteger)slice {
    SNMDevice *d = _device;
    uint32_t px = SNMPixelFormatBytes(_format);
    if (!d || !px) { SNM_LOG(@"getBytes : format compressé/inconnu non pris en charge"); return; }
    NSUInteger depth = MAX(region.size.depth, 1u);
    NSUInteger imageBytes = bpi ? bpi : bpr * region.size.height;
    VkDeviceSize size = imageBytes * depth;
    VkBuffer sb; VkDeviceMemory sm; void *p;
    if (!SNMVkHostBuffer(&d->vk, size, VK_BUFFER_USAGE_TRANSFER_DST_BIT, &sb, &sm, &p)) return;
    VkImage img = image;
    VkImageAspectFlags aspect = self.samplingAspect;
    SNMVkOneShot(&d->vk, ^(VkCommandBuffer cmd) {
        SNMVkFullBarrier(cmd);  // voir les écritures des command buffers précédents
        VkBufferImageCopy c{};
        c.bufferRowLength = (uint32_t)(bpr / px);
        c.bufferImageHeight = (uint32_t)(imageBytes / bpr);
        c.imageSubresource = {aspect, (uint32_t)level, (uint32_t)slice, 1};
        c.imageOffset = {(int32_t)region.origin.x, (int32_t)region.origin.y, (int32_t)region.origin.z};
        c.imageExtent = {(uint32_t)region.size.width, (uint32_t)region.size.height, (uint32_t)depth};
        vkCmdCopyImageToBuffer(cmd, img, VK_IMAGE_LAYOUT_GENERAL, sb, 1, &c);
    });
    memcpy(bytes, p, size);
    SNMVkFreeBuffer(&d->vk, sb, sm);
}

- (void)getBytes:(void *)bytes bytesPerRow:(NSUInteger)bpr fromRegion:(MTLRegion)region
     mipmapLevel:(NSUInteger)level {
    [self getBytes:bytes bytesPerRow:bpr bytesPerImage:0 fromRegion:region mipmapLevel:level slice:0];
}

@end

// ===========================================================================
// SNMSampler
// ===========================================================================

@implementation SNMSampler {
    __weak SNMDevice *_device;
    NSString         *_label;
}

- (instancetype)initWithDevice:(SNMDevice *)device descriptor:(MTLSamplerDescriptor *)desc {
    if (!(self = [super init])) return nil;
    _device = device;
    _label = [desc.label copy];
    VkSamplerCreateInfo sci{VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};
    sci.magFilter = SNMFilter(desc.magFilter);
    sci.minFilter = SNMFilter(desc.minFilter);
    sci.mipmapMode = SNMMipMode(desc.mipFilter);
    sci.addressModeU = SNMAddressMode(desc.sAddressMode);
    sci.addressModeV = SNMAddressMode(desc.tAddressMode);
    sci.addressModeW = SNMAddressMode(desc.rAddressMode);
    sci.anisotropyEnable = desc.maxAnisotropy > 1;
    sci.maxAnisotropy = (float)desc.maxAnisotropy;
    sci.compareEnable = desc.compareFunction != MTLCompareFunctionNever;
    sci.compareOp = SNMCompareOp(desc.compareFunction);
    sci.minLod = desc.lodMinClamp;
    sci.maxLod = desc.lodMaxClamp;
    sci.borderColor = VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK; // ClampToZero ; TODO : borderColor Metal
    sci.unnormalizedCoordinates = !desc.normalizedCoordinates;
    if (vkCreateSampler(device->vk.device, &sci, nullptr, &sampler) != VK_SUCCESS) return nil;
    return self;
}

- (void)dealloc {
    SNMDevice *d = _device;
    if (d && sampler) vkDestroySampler(d->vk.device, sampler, nullptr);
}

- (id<MTLDevice>)device { return _device; }
- (NSString *)label { return _label; }

@end

// ===========================================================================
// SNMDepthStencilState — appliqué en états dynamiques (Vulkan 1.3)
// ===========================================================================

@implementation SNMDepthStencilState {
    __weak SNMDevice *_device;
    NSString         *_label;
}

- (instancetype)initWithDevice:(SNMDevice *)device descriptor:(MTLDepthStencilDescriptor *)desc {
    if (!(self = [super init])) return nil;
    _device = device;
    _label = [desc.label copy];
    writeEnable = desc.depthWriteEnabled;
    compareOp = SNMCompareOp(desc.depthCompareFunction);
    testEnable = desc.depthWriteEnabled || desc.depthCompareFunction != MTLCompareFunctionAlways;
    // TODO : stencil (frontFaceStencil/backFaceStencil) -> états dynamiques stencil.
    return self;
}

- (id<MTLDevice>)device { return _device; }
- (NSString *)label { return _label; }

@end
