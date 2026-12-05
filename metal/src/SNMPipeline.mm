// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// Bibliothèques, fonctions et pipelines.
//
// Une fonction = un module SPIR-V + sa réflexion JSON (format défini dans
// userspace/air2spirv/src/reflect.rs). Les set layouts utilisent des push
// descriptors : pas de pool de descripteurs à gérer.
#import "SNMCommon.h"
#include <map>
#include <tuple>

static VkDescriptorType SNMDescriptorType(SNMBindingKind k) {
    switch (k) {
        case SNMBindingKind::Buffer:         return VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
        case SNMBindingKind::Texture:        return VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE;
        case SNMBindingKind::StorageTexture: return VK_DESCRIPTOR_TYPE_STORAGE_IMAGE;
        case SNMBindingKind::Sampler:        return VK_DESCRIPTOR_TYPE_SAMPLER;
    }
    return VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
}

// Un seul set push-descriptor : les liaisons de plusieurs étages y sont fusionnées.
static VkDescriptorSetLayout SNMCreateSetLayout(SNMVk *vk,
        const std::vector<std::pair<const std::vector<SNMBinding> *, VkShaderStageFlags>> &stages) {
    std::vector<VkDescriptorSetLayoutBinding> b;
    for (auto &st : stages) {
        for (auto &x : *st.first) {
            VkDescriptorSetLayoutBinding l{};
            l.binding = x.binding;
            l.descriptorType = SNMDescriptorType(x.kind);
            l.descriptorCount = 1;
            l.stageFlags = st.second;
            b.push_back(l);
        }
    }
    VkDescriptorSetLayoutCreateInfo ci{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
    ci.flags = VK_DESCRIPTOR_SET_LAYOUT_CREATE_PUSH_DESCRIPTOR_BIT_KHR;
    ci.bindingCount = (uint32_t)b.size();
    ci.pBindings = b.data();
    VkDescriptorSetLayout layout = VK_NULL_HANDLE;
    vkCreateDescriptorSetLayout(vk->device, &ci, nullptr, &layout);
    return layout;
}

static VkShaderModule SNMCreateModule(SNMVk *vk, const std::vector<uint32_t> &code) {
    VkShaderModuleCreateInfo ci{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
    ci.codeSize = code.size() * sizeof(uint32_t);
    ci.pCode = code.data();
    VkShaderModule m = VK_NULL_HANDLE;
    vkCreateShaderModule(vk->device, &ci, nullptr, &m);
    return m;
}

// ===========================================================================
// SNMFunction
// ===========================================================================

@implementation SNMFunction {
    @package
    __weak SNMDevice *_device;
    NSString         *_name;
    MTLFunctionType   _type;
    NSString         *_label;
}

- (id<MTLDevice>)device { return _device; }
- (NSString *)name { return _name; }
- (MTLFunctionType)functionType { return _type; }
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)label { _label = [label copy]; }
- (MTLPatchType)patchType { return MTLPatchTypeNone; }
- (NSInteger)patchControlPointCount { return -1; }
- (NSArray<MTLVertexAttribute *> *)vertexAttributes { return @[]; }
- (NSArray<MTLAttribute *> *)stageInputAttributes { return @[]; }
- (NSDictionary<NSString *, MTLFunctionConstant *> *)functionConstantsDictionary { return @{}; }
- (MTLFunctionOptions)options { return MTLFunctionOptionNone; }

@end

// Accès aux ivars @package depuis SNMLibrary (même binaire).
static void SNMFunctionSetup(SNMFunction *f, SNMDevice *d, NSString *name, MTLFunctionType t) {
    f->_device = d;
    f->_name = [name copy];
    f->_type = t;
}

// ===========================================================================
// SNMLibrary — charge <dir>/<fonction>.spv + <fonction>.json
// ===========================================================================

@implementation SNMLibrary {
    __weak SNMDevice *_device;
    NSString         *_label;
    NSDictionary<NSString *, SNMFunction *> *_functions;
}

- (instancetype)initWithDevice:(SNMDevice *)device spirvDirectory:(NSString *)dir error:(NSError **)error {
    if (!(self = [super init])) return nil;
    _device = device;
    NSMutableDictionary *fns = [NSMutableDictionary dictionary];
    NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:error];
    if (!files) return nil;

    for (NSString *file in files) {
        if (![file.pathExtension isEqualToString:@"json"]) continue;
        NSString *base = [dir stringByAppendingPathComponent:file.stringByDeletingPathExtension];
        NSData *json = [NSData dataWithContentsOfFile:[base stringByAppendingPathExtension:@"json"]];
        NSData *spv = [NSData dataWithContentsOfFile:[base stringByAppendingPathExtension:@"spv"]];
        if (!json || !spv || spv.length % 4) {
            SNM_LOG(@"%@ : .json/.spv manquant ou invalide, ignoré", base);
            continue;
        }
        NSDictionary *r = [NSJSONSerialization JSONObjectWithData:json options:0 error:nil];
        if (![r isKindOfClass:[NSDictionary class]]) continue;

        NSString *name = r[@"name"] ?: file.stringByDeletingPathExtension;
        NSString *stage = r[@"stage"];
        MTLFunctionType type = [stage isEqualToString:@"vertex"]   ? MTLFunctionTypeVertex
                             : [stage isEqualToString:@"fragment"] ? MTLFunctionTypeFragment
                                                                   : MTLFunctionTypeKernel;
        SNMFunction *f = [SNMFunction new];
        SNMFunctionSetup(f, device, name, type);
        f->entryPoint = r[@"entry"] ?: @"main";
        f->spirv.resize(spv.length / 4);
        memcpy(f->spirv.data(), spv.bytes, spv.length);
        for (NSDictionary *b in r[@"bindings"]) {
            NSString *kind = b[@"kind"];
            SNMBinding sb{};
            sb.kind = [kind isEqualToString:@"buffer"]          ? SNMBindingKind::Buffer
                    : [kind isEqualToString:@"texture"]         ? SNMBindingKind::Texture
                    : [kind isEqualToString:@"storage_texture"] ? SNMBindingKind::StorageTexture
                                                                : SNMBindingKind::Sampler;
            sb.index = [b[@"index"] unsignedIntValue];
            sb.binding = [b[@"binding"] unsignedIntValue];
            f->bindings.push_back(sb);
        }
        fns[name] = f;
    }
    _functions = fns;
    SNM_LOG(@"bibliothèque chargée depuis %@ : %@", dir, [fns.allKeys componentsJoinedByString:@", "]);
    return self;
}

- (id<MTLDevice>)device { return _device; }
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)label { _label = [label copy]; }
- (NSArray<NSString *> *)functionNames { return _functions.allKeys; }
- (MTLLibraryType)type { return MTLLibraryTypeExecutable; }
- (NSString *)installName { return nil; }

- (id<MTLFunction>)newFunctionWithName:(NSString *)functionName {
    return _functions[functionName];
}

- (id<MTLFunction>)newFunctionWithName:(NSString *)name constantValues:(MTLFunctionConstantValues *)values
                                 error:(NSError **)error {
    // TODO : constantes de fonction -> constantes de spécialisation SPIR-V.
    SNM_LOG(@"constantes de fonction ignorées pour %@", name);
    id<MTLFunction> f = _functions[name];
    if (!f && error) *error = SNMError(10, [NSString stringWithFormat:@"fonction %@ introuvable", name]);
    return f;
}

@end

// ===========================================================================
// SNMRenderPipelineState
// ===========================================================================

@implementation SNMRenderPipelineState {
    __weak SNMDevice *_device;
    NSString         *_label;
}

- (instancetype)initWithDevice:(SNMDevice *)device descriptor:(MTLRenderPipelineDescriptor *)desc
                         error:(NSError **)error {
    if (!(self = [super init])) return nil;
    _device = device;
    _label = [desc.label copy];
    SNMVk *vk = &device->vk;

    id vf = desc.vertexFunction, ff = desc.fragmentFunction;
    if (![vf isKindOfClass:[SNMFunction class]] || (ff && ![ff isKindOfClass:[SNMFunction class]])) {
        if (error) *error = SNMError(20, @"fonctions de shader étrangères à SimpleNvMetal");
        return nil;
    }
    SNMFunction *vfn = vf, *ffn = ff;
    stageBindings[0] = vfn->bindings;
    if (ffn) stageBindings[1] = ffn->bindings;

    setLayout = SNMCreateSetLayout(vk, {{&stageBindings[0], VK_SHADER_STAGE_VERTEX_BIT},
                                        {&stageBindings[1], VK_SHADER_STAGE_FRAGMENT_BIT}});
    VkPipelineLayoutCreateInfo plci{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
    plci.setLayoutCount = 1;
    plci.pSetLayouts = &setLayout;
    if (vkCreatePipelineLayout(vk->device, &plci, nullptr, &layout) != VK_SUCCESS) {
        if (error) *error = SNMError(21, @"vkCreatePipelineLayout");
        return nil;
    }

    // --- Étages ---
    VkShaderModule vm = SNMCreateModule(vk, vfn->spirv);
    VkShaderModule fm = ffn ? SNMCreateModule(vk, ffn->spirv) : VK_NULL_HANDLE;
    std::string ventry = vfn->entryPoint.UTF8String, fentry = ffn ? ffn->entryPoint.UTF8String : "";
    VkPipelineShaderStageCreateInfo stages[2] = {
        {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, nullptr, 0, VK_SHADER_STAGE_VERTEX_BIT, vm, ventry.c_str(), nullptr},
        {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, nullptr, 0, VK_SHADER_STAGE_FRAGMENT_BIT, fm, fentry.c_str(), nullptr},
    };

    // --- Entrées de vertex (MTLVertexDescriptor) ---
    std::vector<VkVertexInputAttributeDescription> attrs;
    std::vector<VkVertexInputBindingDescription> binds;
    vertexBufferMask = 0;
    MTLVertexDescriptor *vd = desc.vertexDescriptor;
    if (vd) {
        for (uint32_t i = 0; i < 31; i++) {
            MTLVertexAttributeDescriptor *a = vd.attributes[i];
            if (a.format == MTLVertexFormatInvalid) continue;
            attrs.push_back({i, (uint32_t)a.bufferIndex, SNMVertexFormat(a.format), (uint32_t)a.offset});
            vertexBufferMask |= 1u << a.bufferIndex;
        }
        for (uint32_t b = 0; b < 31; b++) {
            if (!(vertexBufferMask & (1u << b))) continue;
            MTLVertexBufferLayoutDescriptor *l = vd.layouts[b];
            if (l.stepFunction == MTLVertexStepFunctionConstant || l.stepRate > 1)
                SNM_LOG(@"vertex layout %u : stepFunction/stepRate non pris en charge (TODO divisor)", b);
            binds.push_back({b, (uint32_t)l.stride,
                             l.stepFunction == MTLVertexStepFunctionPerInstance ? VK_VERTEX_INPUT_RATE_INSTANCE
                                                                                : VK_VERTEX_INPUT_RATE_VERTEX});
        }
    }
    VkPipelineVertexInputStateCreateInfo vis{VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
    vis.vertexBindingDescriptionCount = (uint32_t)binds.size();
    vis.pVertexBindingDescriptions = binds.data();
    vis.vertexAttributeDescriptionCount = (uint32_t)attrs.size();
    vis.pVertexAttributeDescriptions = attrs.data();

    VkPipelineInputAssemblyStateCreateInfo ias{VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
    switch (desc.inputPrimitiveTopology) {
        case MTLPrimitiveTopologyClassPoint: ias.topology = VK_PRIMITIVE_TOPOLOGY_POINT_LIST; break;
        case MTLPrimitiveTopologyClassLine:  ias.topology = VK_PRIMITIVE_TOPOLOGY_LINE_LIST; break;
        default:                             ias.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST; break;
    }

    VkPipelineViewportStateCreateInfo vps{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
    vps.viewportCount = 1;
    vps.scissorCount = 1;

    VkPipelineRasterizationStateCreateInfo rs{VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
    rs.rasterizerDiscardEnable = !desc.rasterizationEnabled;
    rs.polygonMode = VK_POLYGON_MODE_FILL;
    rs.lineWidth = 1.0f;

    VkPipelineMultisampleStateCreateInfo ms{VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};
    ms.rasterizationSamples = (VkSampleCountFlagBits)MAX(desc.rasterSampleCount, 1u);
    ms.alphaToCoverageEnable = desc.alphaToCoverageEnabled;

    VkPipelineDepthStencilStateCreateInfo ds{VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO};
    ds.depthCompareOp = VK_COMPARE_OP_ALWAYS;  // dynamiques, voir encodeur

    // --- Attachements couleur ---
    std::vector<VkFormat> colorFormats;
    std::vector<VkPipelineColorBlendAttachmentState> blends;
    for (uint32_t i = 0; i < 8; i++) {
        MTLRenderPipelineColorAttachmentDescriptor *c = desc.colorAttachments[i];
        if (c.pixelFormat == MTLPixelFormatInvalid) continue;
        colorFormats.resize(i + 1, VK_FORMAT_UNDEFINED);
        blends.resize(i + 1, VkPipelineColorBlendAttachmentState{});
        colorFormats[i] = SNMPixelFormat(c.pixelFormat);
        VkPipelineColorBlendAttachmentState &b = blends[i];
        b.blendEnable = c.blendingEnabled;
        b.srcColorBlendFactor = SNMBlendFactor(c.sourceRGBBlendFactor);
        b.dstColorBlendFactor = SNMBlendFactor(c.destinationRGBBlendFactor);
        b.colorBlendOp = SNMBlendOp(c.rgbBlendOperation);
        b.srcAlphaBlendFactor = SNMBlendFactor(c.sourceAlphaBlendFactor);
        b.dstAlphaBlendFactor = SNMBlendFactor(c.destinationAlphaBlendFactor);
        b.alphaBlendOp = SNMBlendOp(c.alphaBlendOperation);
        b.colorWriteMask = SNMWriteMask(c.writeMask);
    }
    VkPipelineColorBlendStateCreateInfo cbs{VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};
    cbs.attachmentCount = (uint32_t)blends.size();
    cbs.pAttachments = blends.data();

    VkDynamicState dyn[] = {
        VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR, VK_DYNAMIC_STATE_CULL_MODE,
        VK_DYNAMIC_STATE_FRONT_FACE, VK_DYNAMIC_STATE_PRIMITIVE_TOPOLOGY,
        VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE, VK_DYNAMIC_STATE_DEPTH_WRITE_ENABLE,
        VK_DYNAMIC_STATE_DEPTH_COMPARE_OP, VK_DYNAMIC_STATE_STENCIL_TEST_ENABLE,
        VK_DYNAMIC_STATE_STENCIL_REFERENCE, VK_DYNAMIC_STATE_BLEND_CONSTANTS,
    };
    VkPipelineDynamicStateCreateInfo dys{VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO};
    dys.dynamicStateCount = sizeof(dyn) / sizeof(dyn[0]);
    dys.pDynamicStates = dyn;

    VkPipelineRenderingCreateInfo rci{VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO};
    rci.colorAttachmentCount = (uint32_t)colorFormats.size();
    rci.pColorAttachmentFormats = colorFormats.data();
    rci.depthAttachmentFormat = SNMIsDepthFormat(desc.depthAttachmentPixelFormat) &&
                                desc.depthAttachmentPixelFormat != MTLPixelFormatStencil8
                                    ? SNMPixelFormat(desc.depthAttachmentPixelFormat) : VK_FORMAT_UNDEFINED;
    rci.stencilAttachmentFormat = SNMHasStencil(desc.stencilAttachmentPixelFormat)
                                      ? SNMPixelFormat(desc.stencilAttachmentPixelFormat) : VK_FORMAT_UNDEFINED;

    VkGraphicsPipelineCreateInfo gpci{VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO};
    gpci.pNext = &rci;
    gpci.stageCount = ffn ? 2 : 1;
    gpci.pStages = stages;
    gpci.pVertexInputState = &vis;
    gpci.pInputAssemblyState = &ias;
    gpci.pViewportState = &vps;
    gpci.pRasterizationState = &rs;
    gpci.pMultisampleState = &ms;
    gpci.pDepthStencilState = &ds;
    gpci.pColorBlendState = &cbs;
    gpci.pDynamicState = &dys;
    gpci.layout = layout;
    VkResult r = vkCreateGraphicsPipelines(vk->device, VK_NULL_HANDLE, 1, &gpci, nullptr, &pipeline);
    vkDestroyShaderModule(vk->device, vm, nullptr);
    if (fm) vkDestroyShaderModule(vk->device, fm, nullptr);
    if (r != VK_SUCCESS) {
        if (error) *error = SNMError(22, [NSString stringWithFormat:@"vkCreateGraphicsPipelines : %d", r]);
        return nil;
    }
    return self;
}

- (void)dealloc {
    SNMDevice *d = _device;
    if (!d) return;
    if (pipeline) vkDestroyPipeline(d->vk.device, pipeline, nullptr);
    if (layout) vkDestroyPipelineLayout(d->vk.device, layout, nullptr);
    if (setLayout) vkDestroyDescriptorSetLayout(d->vk.device, setLayout, nullptr);
}

- (id<MTLDevice>)device { return _device; }
- (NSString *)label { return _label; }
- (MTLResourceID)gpuResourceID { return MTLResourceID{(uint64_t)(uintptr_t)pipeline}; }

@end

// ===========================================================================
// SNMComputePipelineState
// ===========================================================================

@implementation SNMComputePipelineState {
    __weak SNMDevice *_device;
    SNMFunction      *_function;
    VkShaderModule    _module;
    std::map<std::tuple<uint32_t, uint32_t, uint32_t>, VkPipeline> _variants;
    std::mutex        _lock;
}

- (instancetype)initWithDevice:(SNMDevice *)device function:(SNMFunction *)fn error:(NSError **)error {
    if (!(self = [super init])) return nil;
    _device = device;
    _function = fn;
    bindings = fn->bindings;
    SNMVk *vk = &device->vk;
    setLayout = SNMCreateSetLayout(vk, {{&bindings, VK_SHADER_STAGE_COMPUTE_BIT}});
    VkPipelineLayoutCreateInfo plci{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
    plci.setLayoutCount = 1;
    plci.pSetLayouts = &setLayout;
    if (vkCreatePipelineLayout(vk->device, &plci, nullptr, &layout) != VK_SUCCESS) {
        if (error) *error = SNMError(30, @"vkCreatePipelineLayout");
        return nil;
    }
    _module = SNMCreateModule(vk, fn->spirv);
    if (!_module) {
        if (error) *error = SNMError(31, @"module SPIR-V invalide");
        return nil;
    }
    // Variante par défaut (vérifie que le SPIR-V est accepté par le pilote).
    if (![self pipelineForThreadgroup:MTLSizeMake(64, 1, 1)]) {
        if (error) *error = SNMError(32, @"vkCreateComputePipelines a échoué");
        return nil;
    }
    return self;
}

- (VkPipeline)pipelineForThreadgroup:(MTLSize)size {
    std::lock_guard<std::mutex> g(_lock);
    auto key = std::make_tuple((uint32_t)size.width, (uint32_t)size.height, (uint32_t)size.depth);
    auto it = _variants.find(key);
    if (it != _variants.end()) return it->second;

    SNMDevice *d = _device;
    uint32_t data[3] = {std::get<0>(key), std::get<1>(key), std::get<2>(key)};
    VkSpecializationMapEntry entries[3] = {{0, 0, 4}, {1, 4, 4}, {2, 8, 4}};
    VkSpecializationInfo spec{3, entries, sizeof(data), data};
    std::string entry = _function->entryPoint.UTF8String;
    VkComputePipelineCreateInfo ci{VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO};
    ci.stage = {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, nullptr, 0, VK_SHADER_STAGE_COMPUTE_BIT,
                _module, entry.c_str(), &spec};
    ci.layout = layout;
    VkPipeline p = VK_NULL_HANDLE;
    if (vkCreateComputePipelines(d->vk.device, VK_NULL_HANDLE, 1, &ci, nullptr, &p) != VK_SUCCESS) return VK_NULL_HANDLE;
    _variants[key] = p;
    return p;
}

- (void)dealloc {
    SNMDevice *d = _device;
    if (!d) return;
    for (auto &kv : _variants) vkDestroyPipeline(d->vk.device, kv.second, nullptr);
    if (_module) vkDestroyShaderModule(d->vk.device, _module, nullptr);
    if (layout) vkDestroyPipelineLayout(d->vk.device, layout, nullptr);
    if (setLayout) vkDestroyDescriptorSetLayout(d->vk.device, setLayout, nullptr);
}

- (id<MTLDevice>)device { return _device; }
- (NSString *)label { return _function.name; }
- (NSUInteger)maxTotalThreadsPerThreadgroup {
    SNMDevice *d = _device;
    return d ? d->vk.props.limits.maxComputeWorkGroupInvocations : 0;
}
- (NSUInteger)threadExecutionWidth {
    SNMDevice *d = _device;
    return d ? d->vk.subgroupSize : 32;   // 32 = taille de warp NVIDIA
}
- (NSUInteger)staticThreadgroupMemoryLength { return 0; }

@end
