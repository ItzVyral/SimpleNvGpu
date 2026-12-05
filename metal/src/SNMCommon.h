// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvMetal — implémentation des protocoles Metal PUBLICS au-dessus de Vulkan 1.3.
//
// Principe (docs/metal-layer.md) :
//   app Metal -> MTLCreateSystemDefaultDevice() (intercepté par dyld interposing)
//             -> SNMDevice <MTLDevice> -> Vulkan (NVK sur la RTX ; MoltenVK pour tester ailleurs)
//
// Les objets « descripteurs » (MTLRenderPipelineDescriptor, MTLTextureDescriptor...)
// restent ceux d'Apple : on ne lit que leurs propriétés publiques. Toute méthode de
// protocole non implémentée est interceptée par SNMObject (log + valeur nulle) au
// lieu de faire planter l'application.
#pragma once

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <vulkan/vulkan.h>
#include <mutex>
#include <vector>

#define SNM_LOG(fmt, ...) NSLog(@"[SimpleNvMetal] " fmt, ##__VA_ARGS__)

// ---------------------------------------------------------------------------
// Contexte Vulkan partagé
// ---------------------------------------------------------------------------

struct SNMVk {
    VkInstance       instance = VK_NULL_HANDLE;
    VkPhysicalDevice phys = VK_NULL_HANDLE;
    VkDevice         device = VK_NULL_HANDLE;
    uint32_t         queueFamily = 0;
    VkQueue          queue = VK_NULL_HANDLE;
    std::mutex       queueLock;                  // vkQueueSubmit est synchronisé en externe
    VkCommandPool    oneShotPool = VK_NULL_HANDLE;
    std::mutex       oneShotLock;

    VkPhysicalDeviceProperties       props{};
    VkPhysicalDeviceMemoryProperties mem{};
    uint32_t                         subgroupSize = 32;
    bool                             bufferDeviceAddress = false;

    PFN_vkCmdPushDescriptorSetKHR cmdPushDescriptorSet = nullptr;
};

bool     SNMVkCreate(SNMVk *vk, NSString **error);
void     SNMVkDestroy(SNMVk *vk);
int32_t  SNMVkMemoryType(const SNMVk *vk, uint32_t typeBits, VkMemoryPropertyFlags required);
// Enregistre puis exécute un command buffer et attend sa fin (copies, transitions).
bool     SNMVkOneShot(SNMVk *vk, void (^record)(VkCommandBuffer cmd));
// Buffer hôte temporaire (staging). Libérer avec SNMVkFreeBuffer.
bool     SNMVkHostBuffer(SNMVk *vk, VkDeviceSize size, VkBufferUsageFlags usage,
                         VkBuffer *buf, VkDeviceMemory *mem, void **mapped);
void     SNMVkFreeBuffer(SNMVk *vk, VkBuffer buf, VkDeviceMemory mem);
// Barrière mémoire globale (sémantique de suivi des dépendances de Metal, version simple).
void     SNMVkFullBarrier(VkCommandBuffer cmd);

// ---------------------------------------------------------------------------
// Conversions Metal -> Vulkan (SNMFormats.mm)
// ---------------------------------------------------------------------------

VkFormat             SNMPixelFormat(MTLPixelFormat f);
uint32_t             SNMPixelFormatBytes(MTLPixelFormat f);   // 0 = compressé / inconnu
bool                 SNMIsDepthFormat(MTLPixelFormat f);
bool                 SNMHasStencil(MTLPixelFormat f);
VkFormat             SNMVertexFormat(MTLVertexFormat f);
VkCompareOp          SNMCompareOp(MTLCompareFunction f);
VkBlendFactor        SNMBlendFactor(MTLBlendFactor f);
VkBlendOp            SNMBlendOp(MTLBlendOperation op);
VkColorComponentFlags SNMWriteMask(MTLColorWriteMask m);
VkPrimitiveTopology  SNMTopology(MTLPrimitiveType t);
VkCullModeFlags      SNMCullMode(MTLCullMode m);
VkFrontFace          SNMFrontFace(MTLWinding w);
VkFilter             SNMFilter(MTLSamplerMinMagFilter f);
VkSamplerMipmapMode  SNMMipMode(MTLSamplerMipFilter f);
VkSamplerAddressMode SNMAddressMode(MTLSamplerAddressMode m);
VkAttachmentLoadOp   SNMLoadOp(MTLLoadAction a);
VkAttachmentStoreOp  SNMStoreOp(MTLStoreAction a);
VkIndexType          SNMIndexType(MTLIndexType t);

// ---------------------------------------------------------------------------
// Convention de liaison (identique à userspace/air2spirv/src/reflect.rs)
// Vulkan n'autorise qu'UN set « push descriptor » par pipeline layout
// (VUID-VkPipelineLayoutCreateInfo-pSetLayouts-00293) : tout est dans le set 0,
// les liaisons de l'étage fragment sont décalées de 64.
// ---------------------------------------------------------------------------

enum : uint32_t {
    kSNMSet               = 0,
    kSNMFragmentOffset    = 64,
    kSNMMaxBuffers        = 31,
    kSNMMaxTextures       = 16,
    kSNMMaxSamplers       = 16,
    kSNMTextureBindingBase = 32,
    kSNMSamplerBindingBase = 48,
};

enum class SNMBindingKind { Buffer, Texture, StorageTexture, Sampler };

struct SNMBinding {
    SNMBindingKind kind;
    uint32_t       index;     // index Metal
    uint32_t       binding;   // binding Vulkan
};

// ---------------------------------------------------------------------------
// Classes
// ---------------------------------------------------------------------------

@class SNMDevice;

// Base : méthodes de protocole non implémentées -> log + retour nul.
@interface SNMObject : NSObject
@end

@interface SNMDevice : SNMObject <MTLDevice> {
@public
    SNMVk vk;
}
- (nullable instancetype)initWithError:(NSString *_Nullable *_Nullable)error;
@end

@interface SNMBuffer : SNMObject <MTLBuffer> {
@public
    VkBuffer       buffer;
    VkDeviceMemory memory;
    void          *mapped;
}
- (nullable instancetype)initWithDevice:(SNMDevice *)device length:(NSUInteger)length
                                options:(MTLResourceOptions)options;
@end

@interface SNMTexture : SNMObject <MTLTexture> {
@public
    VkImage        image;
    VkImageView    view;            // vue d'échantillonnage (profondeur seule pour D/S)
    VkDeviceMemory memory;
    VkFormat       vkFormat;
}
- (nullable instancetype)initWithDevice:(SNMDevice *)device descriptor:(MTLTextureDescriptor *)desc;
// Vue d'attachement (toutes les aspects) pour un niveau/tranche donné, mise en cache.
- (VkImageView)attachmentViewForLevel:(NSUInteger)level slice:(NSUInteger)slice;
@end

@interface SNMSampler : SNMObject <MTLSamplerState> {
@public
    VkSampler sampler;
}
- (nullable instancetype)initWithDevice:(SNMDevice *)device descriptor:(MTLSamplerDescriptor *)desc;
@end

@interface SNMDepthStencilState : SNMObject <MTLDepthStencilState> {
@public
    bool        testEnable;
    bool        writeEnable;
    VkCompareOp compareOp;
}
- (instancetype)initWithDevice:(SNMDevice *)device descriptor:(MTLDepthStencilDescriptor *)desc;
@end

@interface SNMFunction : SNMObject <MTLFunction> {
@public
    std::vector<uint32_t>   spirv;
    std::vector<SNMBinding> bindings;
    NSString               *entryPoint;
}
@end

@interface SNMLibrary : SNMObject <MTLLibrary>
- (nullable instancetype)initWithDevice:(SNMDevice *)device spirvDirectory:(NSString *)dir
                                  error:(NSError *_Nullable *_Nullable)error;
@end

@interface SNMRenderPipelineState : SNMObject <MTLRenderPipelineState> {
@public
    VkPipeline              pipeline;
    VkPipelineLayout        layout;
    VkDescriptorSetLayout   setLayout;          // set 0 unique (vertex + fragment)
    std::vector<SNMBinding> stageBindings[2];   // [0] vertex, [1] fragment
    uint32_t                vertexBufferMask;   // index Metal utilisés comme vertex input
}
- (nullable instancetype)initWithDevice:(SNMDevice *)device descriptor:(MTLRenderPipelineDescriptor *)desc
                                  error:(NSError *_Nullable *_Nullable)error;
@end

@interface SNMComputePipelineState : SNMObject <MTLComputePipelineState> {
@public
    VkPipelineLayout        layout;
    VkDescriptorSetLayout   setLayout;
    std::vector<SNMBinding> bindings;
}
- (nullable instancetype)initWithDevice:(SNMDevice *)device function:(SNMFunction *)fn
                                  error:(NSError *_Nullable *_Nullable)error;
// Variante de pipeline pour une taille de threadgroup (constantes de spécialisation 0..2).
- (VkPipeline)pipelineForThreadgroup:(MTLSize)size;
@end

@interface SNMCommandQueue : SNMObject <MTLCommandQueue>
- (instancetype)initWithDevice:(SNMDevice *)device;
@end

NSError *SNMError(NSInteger code, NSString *message);
