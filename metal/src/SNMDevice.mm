// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SNMDevice <MTLDevice> — point d'entrée des applications.
//
// Camouflage (docs/metal-layer.md § Camouflage), via variables d'environnement :
//   SNM_DEVICE_NAME   nom annoncé (défaut « NVIDIA GeForce RTX 5070 Ti »)
//   SNM_CLAIM_METAL3  =1 : annonce MTLGPUFamilyMetal3/Common3 et argument buffers tier 2.
//                     Par défaut on n'annonce QUE ce qui est implémenté (Common1/2, Mac2).
#import "SNMCommon.h"
#import <IOKit/IOKitLib.h>

@implementation SNMDevice {
    NSString *_name;
    uint64_t  _registryID;
    bool      _claimMetal3;
}

static uint64_t SNMLookupRegistryID(void) {
    // ID IORegistry du service du kext, s'il est chargé : rend le device identifiable.
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("SimpleNvGpu"));
    uint64_t rid = 0;
    if (svc) {
        IORegistryEntryGetRegistryEntryID(svc, &rid);
        IOObjectRelease(svc);
    }
    return rid ? rid : 0x534E56475055ULL; // « SNVGPU » : valeur fixe si le kext est absent
}

- (instancetype)initWithError:(NSString **)error {
    if (!(self = [super init])) return nil;
    if (!SNMVkCreate(&vk, error)) return nil;
    const char *n = getenv("SNM_DEVICE_NAME");
    _name = n ? @(n) : @"NVIDIA GeForce RTX 5070 Ti";
    _claimMetal3 = getenv("SNM_CLAIM_METAL3") && strcmp(getenv("SNM_CLAIM_METAL3"), "1") == 0;
    _registryID = SNMLookupRegistryID();
    SNM_LOG(@"MTLDevice « %@ » prêt (Metal 3 annoncé : %s)", _name, _claimMetal3 ? "oui" : "non");
    return self;
}

- (void)dealloc {
    SNMVkDestroy(&vk);
}

// --- Identité ---------------------------------------------------------------

- (NSString *)name { return _name; }
- (uint64_t)registryID { return _registryID; }
- (BOOL)isLowPower { return NO; }
- (BOOL)isHeadless { return NO; }
- (BOOL)isRemovable { return NO; }
- (BOOL)hasUnifiedMemory { return NO; }
- (MTLDeviceLocation)location { return MTLDeviceLocationSlot; }
- (NSUInteger)locationNumber { return 0; }
- (uint64_t)maxTransferRate { return 0; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<SNMDevice %p: %@ via Vulkan %s>", self, _name, vk.props.deviceName];
}

// --- Capacités --------------------------------------------------------------

- (MTLSize)maxThreadsPerThreadgroup {
    const auto &l = vk.props.limits;
    return MTLSizeMake(l.maxComputeWorkGroupSize[0], l.maxComputeWorkGroupSize[1], l.maxComputeWorkGroupSize[2]);
}

- (uint64_t)recommendedMaxWorkingSetSize {
    uint64_t total = 0;
    for (uint32_t i = 0; i < vk.mem.memoryHeapCount; i++)
        if (vk.mem.memoryHeaps[i].flags & VK_MEMORY_HEAP_DEVICE_LOCAL_BIT) total += vk.mem.memoryHeaps[i].size;
    return total;
}

- (NSUInteger)currentAllocatedSize { return 0; } // TODO : comptabiliser les allocations
- (NSUInteger)maxBufferLength { return vk.props.limits.maxStorageBufferRange; }
- (NSUInteger)maxThreadgroupMemoryLength { return vk.props.limits.maxComputeSharedMemorySize; }
- (NSUInteger)maxArgumentBufferSamplerCount { return vk.props.limits.maxSamplerAllocationCount; }
- (BOOL)areProgrammableSamplePositionsSupported { return NO; }
- (BOOL)areRasterOrderGroupsSupported { return NO; }
- (BOOL)isDepth24Stencil8PixelFormatSupported {
    VkFormatProperties fp;
    vkGetPhysicalDeviceFormatProperties(vk.phys, VK_FORMAT_D24_UNORM_S8_UINT, &fp);
    return (fp.optimalTilingFeatures & VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT) != 0;
}
- (MTLReadWriteTextureTier)readWriteTextureSupport { return MTLReadWriteTextureTier1; }
- (MTLArgumentBuffersTier)argumentBuffersSupport {
    return _claimMetal3 ? MTLArgumentBuffersTier2 : MTLArgumentBuffersTier1;
}
- (BOOL)supportsRaytracing { return NO; }
- (BOOL)supportsFunctionPointers { return NO; }
- (BOOL)supports32BitFloatFiltering { return YES; }
- (BOOL)supportsBCTextureCompression {
    VkFormatProperties fp;
    vkGetPhysicalDeviceFormatProperties(vk.phys, VK_FORMAT_BC1_RGBA_UNORM_BLOCK, &fp);
    return (fp.optimalTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT) != 0;
}

- (BOOL)supportsFamily:(MTLGPUFamily)family {
    switch (family) {
        case MTLGPUFamilyCommon1:
        case MTLGPUFamilyCommon2:
        case MTLGPUFamilyMac2:
            return YES;
        case MTLGPUFamilyCommon3:
        case MTLGPUFamilyMetal3:
            return _claimMetal3;
        default:
            return NO;
    }
}

- (BOOL)supportsTextureSampleCount:(NSUInteger)count {
    VkSampleCountFlags f = vk.props.limits.framebufferColorSampleCounts;
    return (count == 1) || (count <= 64 && (f & (VkSampleCountFlags)count));
}

- (NSUInteger)minimumLinearTextureAlignmentForPixelFormat:(MTLPixelFormat)format {
    return 256; // valeur prudente ; TODO : dériver de optimalBufferCopyOffsetAlignment
}

- (NSUInteger)minimumTextureBufferAlignmentForPixelFormat:(MTLPixelFormat)format {
    return (NSUInteger)vk.props.limits.minTexelBufferOffsetAlignment;
}

// --- Fabriques ---------------------------------------------------------------

- (id<MTLCommandQueue>)newCommandQueue {
    return [[SNMCommandQueue alloc] initWithDevice:self];
}

- (id<MTLCommandQueue>)newCommandQueueWithMaxCommandBufferCount:(NSUInteger)maxCommandBufferCount {
    return [[SNMCommandQueue alloc] initWithDevice:self];
}

- (id<MTLBuffer>)newBufferWithLength:(NSUInteger)length options:(MTLResourceOptions)options {
    return [[SNMBuffer alloc] initWithDevice:self length:length options:options];
}

- (id<MTLBuffer>)newBufferWithBytes:(const void *)pointer length:(NSUInteger)length
                            options:(MTLResourceOptions)options {
    SNMBuffer *b = [[SNMBuffer alloc] initWithDevice:self length:length options:options];
    if (!b) return nil;
    if (b->mapped) {
        memcpy(b->mapped, pointer, length);
        return b;
    }
    // Buffer privé : passage par un staging.
    VkBuffer sb; VkDeviceMemory sm; void *p;
    if (!SNMVkHostBuffer(&vk, length, VK_BUFFER_USAGE_TRANSFER_SRC_BIT, &sb, &sm, &p)) return nil;
    memcpy(p, pointer, length);
    VkBuffer dst = b->buffer;
    SNMVkOneShot(&vk, ^(VkCommandBuffer cmd) {
        VkBufferCopy c{0, 0, length};
        vkCmdCopyBuffer(cmd, sb, dst, 1, &c);
    });
    SNMVkFreeBuffer(&vk, sb, sm);
    return b;
}

- (id<MTLBuffer>)newBufferWithBytesNoCopy:(void *)pointer length:(NSUInteger)length
                                  options:(MTLResourceOptions)options
                              deallocator:(void (^)(void *, NSUInteger))deallocator {
    // TODO : VK_EXT_external_memory_host permettrait d'importer la mémoire de l'app.
    SNM_LOG(@"newBufferWithBytesNoCopy : copie de repli (pas de partage mémoire)");
    id<MTLBuffer> b = [self newBufferWithBytes:pointer length:length options:options];
    if (deallocator) deallocator(pointer, length);
    return b;
}

- (id<MTLTexture>)newTextureWithDescriptor:(MTLTextureDescriptor *)descriptor {
    return [[SNMTexture alloc] initWithDevice:self descriptor:descriptor];
}

- (id<MTLSamplerState>)newSamplerStateWithDescriptor:(MTLSamplerDescriptor *)descriptor {
    return [[SNMSampler alloc] initWithDevice:self descriptor:descriptor];
}

- (id<MTLDepthStencilState>)newDepthStencilStateWithDescriptor:(MTLDepthStencilDescriptor *)descriptor {
    return [[SNMDepthStencilState alloc] initWithDevice:self descriptor:descriptor];
}

// --- Bibliothèques de shaders --------------------------------------------------
// Ordre : SNM_SPIRV_DIR (SPIR-V fourni à la main) puis air2spirv (.air/.ll).
// Le format conteneur .metallib n'est pas documenté : non lu (TODO, docs/air2spirv.md).

- (NSString *)spirvOverrideDir {
    const char *d = getenv("SNM_SPIRV_DIR");
    return d ? @(d) : nil;
}

- (id<MTLLibrary>)newDefaultLibrary {
    NSString *dir = [self spirvOverrideDir];
    if (dir) return [[SNMLibrary alloc] initWithDevice:self spirvDirectory:dir error:nil];
    SNM_LOG(@"newDefaultLibrary : default.metallib non pris en charge, définir SNM_SPIRV_DIR");
    return nil;
}

- (id<MTLLibrary>)newDefaultLibraryWithBundle:(NSBundle *)bundle error:(NSError **)error {
    id<MTLLibrary> lib = [self newDefaultLibrary];
    if (!lib && error) *error = SNMError(1, @"metallib non pris en charge (SNM_SPIRV_DIR requis)");
    return lib;
}

- (id<MTLLibrary>)newLibraryWithURL:(NSURL *)url error:(NSError **)error {
    NSString *dir = [self spirvOverrideDir];
    if (dir) return [[SNMLibrary alloc] initWithDevice:self spirvDirectory:dir error:error];

    NSString *ext = url.pathExtension.lowercaseString;
    if (![ext isEqualToString:@"air"] && ![ext isEqualToString:@"ll"]) {
        if (error) *error = SNMError(2, @"seuls .air/.ll sont traduits (metallib : TODO)");
        return nil;
    }
    // Traduction hors processus par l'outil Rust air2spirv.
    NSString *out = [NSTemporaryDirectory() stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"snm-%@", NSUUID.UUID.UUIDString]];
    const char *tool = getenv("SNM_AIR2SPIRV");
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:tool ? @(tool) : @"/usr/local/bin/air2spirv"];
    task.arguments = @[url.path, @"-o", out];
    NSError *launchErr = nil;
    if (![task launchAndReturnError:&launchErr]) {
        if (error) *error = launchErr;
        return nil;
    }
    [task waitUntilExit];
    if (task.terminationStatus != 0) {
        if (error) *error = SNMError(3, [NSString stringWithFormat:
            @"air2spirv a échoué (code %d) : traducteur non implémenté ?", task.terminationStatus]);
        return nil;
    }
    return [[SNMLibrary alloc] initWithDevice:self spirvDirectory:out error:error];
}

- (id<MTLLibrary>)newLibraryWithData:(dispatch_data_t)data error:(NSError **)error {
    NSString *dir = [self spirvOverrideDir];
    if (dir) return [[SNMLibrary alloc] initWithDevice:self spirvDirectory:dir error:error];
    if (error) *error = SNMError(4, @"newLibraryWithData : metallib non pris en charge");
    return nil;
}

- (id<MTLLibrary>)newLibraryWithSource:(NSString *)source options:(MTLCompileOptions *)options
                                 error:(NSError **)error {
    // Compiler du MSL demanderait le compilateur Metal d'Apple (privé côté runtime).
    // Piste : `xcrun metal -c` hors ligne puis newLibraryWithURL(.air).
    if (error) *error = SNMError(5, @"compilation MSL à l'exécution non prise en charge");
    return nil;
}

- (void)newLibraryWithSource:(NSString *)source options:(MTLCompileOptions *)options
           completionHandler:(MTLNewLibraryCompletionHandler)completionHandler {
    NSError *err = nil;
    id<MTLLibrary> lib = [self newLibraryWithSource:source options:options error:&err];
    completionHandler(lib, err);
}

// --- Pipelines ----------------------------------------------------------------

- (id<MTLRenderPipelineState>)newRenderPipelineStateWithDescriptor:(MTLRenderPipelineDescriptor *)descriptor
                                                             error:(NSError **)error {
    return [[SNMRenderPipelineState alloc] initWithDevice:self descriptor:descriptor error:error];
}

- (id<MTLComputePipelineState>)newComputePipelineStateWithFunction:(id<MTLFunction>)function
                                                             error:(NSError **)error {
    if (![(id)function isKindOfClass:[SNMFunction class]]) {
        if (error) *error = SNMError(6, @"fonction étrangère à SimpleNvMetal");
        return nil;
    }
    return [[SNMComputePipelineState alloc] initWithDevice:self function:(SNMFunction *)function error:error];
}

- (id<MTLComputePipelineState>)newComputePipelineStateWithDescriptor:(MTLComputePipelineDescriptor *)descriptor
                                                             options:(MTLPipelineOption)options
                                                          reflection:(MTLAutoreleasedComputePipelineReflection *)reflection
                                                               error:(NSError **)error {
    if (reflection) *reflection = nil;
    return [self newComputePipelineStateWithFunction:descriptor.computeFunction error:error];
}

@end
