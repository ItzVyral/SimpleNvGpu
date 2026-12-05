// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// File de commandes, command buffers et encodeurs.
//
// Modèle de synchronisation (version simple, correcte mais lente) :
//   - chaque command buffer possède son VkCommandPool (pas de contention entre threads) ;
//   - barrière mémoire globale entre deux encodeurs d'un même command buffer ;
//   - toutes les images en layout GENERAL ;
//   - command buffers soumis dans l'ordre du commit (une seule VkQueue) : l'ordre
//     d'exécution entre command buffers suit l'ordre de soumission, et une barrière
//     en tête de chaque command buffer couvre les dépendances inter-buffers.
#import "SNMCommon.h"

// ===========================================================================
// SNMCommandBuffer (déclaration interne)
// ===========================================================================

struct SNMUploadChunk {
    VkBuffer       buffer = VK_NULL_HANDLE;
    VkDeviceMemory memory = VK_NULL_HANDLE;
    uint8_t       *ptr = nullptr;
    VkDeviceSize   size = 0, used = 0;
};

struct SNMUpload { VkBuffer buffer; VkDeviceSize offset; };

@interface SNMCommandBuffer : SNMObject <MTLCommandBuffer> {
@public
    SNMDevice      *dev;
    VkCommandBuffer cmd;
    NSUInteger      encoderCount;
    id              openEncoder;
}
- (instancetype)initWithQueue:(id<MTLCommandQueue>)queue device:(SNMDevice *)device retained:(BOOL)retained;
- (SNMUpload)upload:(const void *)bytes length:(NSUInteger)length;
- (void)keep:(id)resource;
- (void)beginEncoder:(id)encoder;
- (void)endEncoder:(id)encoder;
@end

// ===========================================================================
// SNMCommandQueue
// ===========================================================================

@implementation SNMCommandQueue {
    __weak SNMDevice *_device;
    NSString         *_label;
}

- (instancetype)initWithDevice:(SNMDevice *)device {
    if (!(self = [super init])) return nil;
    _device = device;
    return self;
}

- (id<MTLDevice>)device { return _device; }
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)label { _label = [label copy]; }

- (id<MTLCommandBuffer>)commandBuffer {
    return [[SNMCommandBuffer alloc] initWithQueue:self device:_device retained:YES];
}

- (id<MTLCommandBuffer>)commandBufferWithUnretainedReferences {
    return [[SNMCommandBuffer alloc] initWithQueue:self device:_device retained:NO];
}

- (id<MTLCommandBuffer>)commandBufferWithDescriptor:(MTLCommandBufferDescriptor *)descriptor {
    return [[SNMCommandBuffer alloc] initWithQueue:self device:_device retained:descriptor.retainedReferences];
}

- (void)insertDebugCaptureBoundary {}

@end

// ===========================================================================
// Encodeurs
// ===========================================================================

struct SNMStageState {
    VkBuffer     buffers[kSNMMaxBuffers] = {};
    VkDeviceSize offsets[kSNMMaxBuffers] = {};
    VkImageView  textures[kSNMMaxTextures] = {};
    VkSampler    samplers[kSNMMaxSamplers] = {};
};

// Construit les descripteurs de plusieurs étages et les pousse en UN appel sur
// le set 0 (seul set push-descriptor autorisé par pipeline layout).
struct SNMStageBindings { const std::vector<SNMBinding> *bindings; const SNMStageState *state; };

static void SNMPushDescriptors(SNMDevice *dev, VkCommandBuffer cmd, VkPipelineBindPoint bp,
                               VkPipelineLayout layout, std::initializer_list<SNMStageBindings> stages) {
    size_t total = 0;
    for (auto &s : stages) total += s.bindings->size();
    if (!total) return;
    std::vector<VkWriteDescriptorSet> writes;
    std::vector<VkDescriptorBufferInfo> bufInfos;
    std::vector<VkDescriptorImageInfo> imgInfos;
    bufInfos.reserve(total);   // pointeurs stables : aucune réallocation
    imgInfos.reserve(total);
    for (auto &stage : stages) {
    const SNMStageState &st = *stage.state;
    for (const SNMBinding &b : *stage.bindings) {
        VkWriteDescriptorSet w{VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET};
        w.dstBinding = b.binding;
        w.descriptorCount = 1;
        switch (b.kind) {
            case SNMBindingKind::Buffer:
                if (b.index >= kSNMMaxBuffers || !st.buffers[b.index]) continue;
                bufInfos.push_back({st.buffers[b.index], st.offsets[b.index], VK_WHOLE_SIZE});
                w.descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
                w.pBufferInfo = &bufInfos.back();
                break;
            case SNMBindingKind::Texture:
            case SNMBindingKind::StorageTexture:
                if (b.index >= kSNMMaxTextures || !st.textures[b.index]) continue;
                imgInfos.push_back({VK_NULL_HANDLE, st.textures[b.index], VK_IMAGE_LAYOUT_GENERAL});
                w.descriptorType = b.kind == SNMBindingKind::Texture ? VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE
                                                                     : VK_DESCRIPTOR_TYPE_STORAGE_IMAGE;
                w.pImageInfo = &imgInfos.back();
                break;
            case SNMBindingKind::Sampler:
                if (b.index >= kSNMMaxSamplers || !st.samplers[b.index]) continue;
                imgInfos.push_back({st.samplers[b.index], VK_NULL_HANDLE, VK_IMAGE_LAYOUT_UNDEFINED});
                w.descriptorType = VK_DESCRIPTOR_TYPE_SAMPLER;
                w.pImageInfo = &imgInfos.back();
                break;
        }
        writes.push_back(w);
    }
    }
    if (writes.size() != total)
        SNM_LOG(@"%zu ressource(s) non liée(s) avant le draw/dispatch", total - writes.size());
    if (!writes.empty())
        dev->vk.cmdPushDescriptorSet(cmd, bp, layout, kSNMSet, (uint32_t)writes.size(), writes.data());
}

static VkBuffer SNMBufferHandle(id<MTLBuffer> b) {
    return [(id)b isKindOfClass:[SNMBuffer class]] ? ((SNMBuffer *)b)->buffer : VK_NULL_HANDLE;
}

static SNMTexture *SNMTex(id<MTLTexture> t) {
    if (!t) return nil;
    if (![(id)t isKindOfClass:[SNMTexture class]]) {
        SNM_LOG(@"texture étrangère (%@) ignorée", NSStringFromClass([(id)t class]));
        return nil;
    }
    return (SNMTexture *)t;
}

// ---------------------------------------------------------------------------
// Render
// ---------------------------------------------------------------------------

@interface SNMRenderEncoder : SNMObject <MTLRenderCommandEncoder>
- (instancetype)initWithCommandBuffer:(SNMCommandBuffer *)cb descriptor:(MTLRenderPassDescriptor *)rp;
@end

@implementation SNMRenderEncoder {
    SNMCommandBuffer       *_cb;
    SNMRenderPipelineState *_pso;
    SNMStageState           _stage[2];   // [0] vertex, [1] fragment
    NSString               *_label;
    VkExtent2D              _extent;
    bool                    _ended;
}

- (instancetype)initWithCommandBuffer:(SNMCommandBuffer *)cb descriptor:(MTLRenderPassDescriptor *)rp {
    if (!(self = [super init])) return nil;
    _cb = cb;
    [cb beginEncoder:self];
    VkCommandBuffer cmd = cb->cmd;

    VkRenderingAttachmentInfo colors[8] = {};
    uint32_t colorCount = 0;
    _extent = {0, 0};
    for (uint32_t i = 0; i < 8; i++) {
        MTLRenderPassColorAttachmentDescriptor *ca = rp.colorAttachments[i];
        SNMTexture *t = SNMTex(ca.texture);
        colors[i].sType = VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO;
        if (!t) continue;
        [cb keep:t];
        colorCount = i + 1;
        colors[i].imageView = [t attachmentViewForLevel:ca.level slice:ca.slice];
        colors[i].imageLayout = VK_IMAGE_LAYOUT_GENERAL;
        colors[i].loadOp = SNMLoadOp(ca.loadAction);
        colors[i].storeOp = SNMStoreOp(ca.storeAction);
        colors[i].clearValue.color.float32[0] = (float)ca.clearColor.red;
        colors[i].clearValue.color.float32[1] = (float)ca.clearColor.green;
        colors[i].clearValue.color.float32[2] = (float)ca.clearColor.blue;
        colors[i].clearValue.color.float32[3] = (float)ca.clearColor.alpha;
        SNMTexture *rt = SNMTex(ca.resolveTexture);
        if (rt && (ca.storeAction == MTLStoreActionMultisampleResolve ||
                   ca.storeAction == MTLStoreActionStoreAndMultisampleResolve)) {
            [cb keep:rt];
            colors[i].resolveMode = VK_RESOLVE_MODE_AVERAGE_BIT;
            colors[i].resolveImageView = [rt attachmentViewForLevel:ca.resolveLevel slice:ca.resolveSlice];
            colors[i].resolveImageLayout = VK_IMAGE_LAYOUT_GENERAL;
        }
        if (!_extent.width) {
            _extent.width = (uint32_t)MAX(t.width >> ca.level, 1u);
            _extent.height = (uint32_t)MAX(t.height >> ca.level, 1u);
        }
    }

    VkRenderingAttachmentInfo depth{VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO};
    VkRenderingAttachmentInfo stencil{VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO};
    SNMTexture *dt = SNMTex(rp.depthAttachment.texture);
    SNMTexture *st = SNMTex(rp.stencilAttachment.texture);
    if (dt) {
        [cb keep:dt];
        MTLRenderPassDepthAttachmentDescriptor *da = rp.depthAttachment;
        depth.imageView = [dt attachmentViewForLevel:da.level slice:da.slice];
        depth.imageLayout = VK_IMAGE_LAYOUT_GENERAL;
        depth.loadOp = SNMLoadOp(da.loadAction);
        depth.storeOp = SNMStoreOp(da.storeAction);
        depth.clearValue.depthStencil.depth = (float)da.clearDepth;
        if (!_extent.width) { _extent.width = (uint32_t)dt.width; _extent.height = (uint32_t)dt.height; }
    }
    if (st) {
        [cb keep:st];
        MTLRenderPassStencilAttachmentDescriptor *sa = rp.stencilAttachment;
        stencil.imageView = [st attachmentViewForLevel:sa.level slice:sa.slice];
        stencil.imageLayout = VK_IMAGE_LAYOUT_GENERAL;
        stencil.loadOp = SNMLoadOp(sa.loadAction);
        stencil.storeOp = SNMStoreOp(sa.storeAction);
        stencil.clearValue.depthStencil.stencil = sa.clearStencil;
    }
    if (rp.renderTargetWidth && rp.renderTargetHeight)
        _extent = {(uint32_t)rp.renderTargetWidth, (uint32_t)rp.renderTargetHeight};

    VkRenderingInfo ri{VK_STRUCTURE_TYPE_RENDERING_INFO};
    ri.renderArea = {{0, 0}, _extent};
    ri.layerCount = 1;
    ri.colorAttachmentCount = colorCount;
    ri.pColorAttachments = colors;
    ri.pDepthAttachment = dt ? &depth : nullptr;
    ri.pStencilAttachment = (st && SNMHasStencil(st.pixelFormat)) ? &stencil : nullptr;
    vkCmdBeginRendering(cmd, &ri);

    // États par défaut de Metal.
    MTLViewport defaultViewport = {0, 0, (double)_extent.width, (double)_extent.height, 0, 1};
    MTLScissorRect defaultScissor = {0, 0, _extent.width, _extent.height};
    [self setViewport:defaultViewport];
    [self setScissorRect:defaultScissor];
    vkCmdSetCullMode(cmd, VK_CULL_MODE_NONE);
    vkCmdSetFrontFace(cmd, SNMFrontFace(MTLWindingClockwise));
    vkCmdSetPrimitiveTopology(cmd, VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST);
    vkCmdSetDepthTestEnable(cmd, VK_FALSE);
    vkCmdSetDepthWriteEnable(cmd, VK_FALSE);
    vkCmdSetDepthCompareOp(cmd, VK_COMPARE_OP_ALWAYS);
    vkCmdSetStencilTestEnable(cmd, VK_FALSE);
    vkCmdSetStencilReference(cmd, VK_STENCIL_FACE_FRONT_AND_BACK, 0);
    float zero[4] = {0, 0, 0, 0};
    vkCmdSetBlendConstants(cmd, zero);
    return self;
}

- (id<MTLDevice>)device { return _cb->dev; }
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)label { _label = [label copy]; }
- (void)pushDebugGroup:(NSString *)string {}
- (void)popDebugGroup {}
- (void)insertDebugSignpost:(NSString *)string {}

- (void)endEncoding {
    if (_ended) return;
    _ended = true;
    vkCmdEndRendering(_cb->cmd);
    [_cb endEncoder:self];
}

- (void)setRenderPipelineState:(id<MTLRenderPipelineState>)pipelineState {
    if (![(id)pipelineState isKindOfClass:[SNMRenderPipelineState class]]) {
        SNM_LOG(@"pipeline étranger ignoré");
        return;
    }
    _pso = (SNMRenderPipelineState *)pipelineState;
    [_cb keep:_pso];
    vkCmdBindPipeline(_cb->cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, _pso->pipeline);
}

// --- Ressources ---

- (void)setBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset atIndex:(NSUInteger)index stage:(int)s {
    if (index >= kSNMMaxBuffers) return;
    if (buffer) [_cb keep:buffer];
    _stage[s].buffers[index] = SNMBufferHandle(buffer);
    _stage[s].offsets[index] = offset;
}

- (void)setBytes:(const void *)bytes length:(NSUInteger)length atIndex:(NSUInteger)index stage:(int)s {
    if (index >= kSNMMaxBuffers) return;
    SNMUpload u = [_cb upload:bytes length:length];
    _stage[s].buffers[index] = u.buffer;
    _stage[s].offsets[index] = u.offset;
}

- (void)setVertexBuffer:(id<MTLBuffer>)b offset:(NSUInteger)o atIndex:(NSUInteger)i { [self setBuffer:b offset:o atIndex:i stage:0]; }
- (void)setFragmentBuffer:(id<MTLBuffer>)b offset:(NSUInteger)o atIndex:(NSUInteger)i { [self setBuffer:b offset:o atIndex:i stage:1]; }
- (void)setVertexBufferOffset:(NSUInteger)o atIndex:(NSUInteger)i { if (i < kSNMMaxBuffers) _stage[0].offsets[i] = o; }
- (void)setFragmentBufferOffset:(NSUInteger)o atIndex:(NSUInteger)i { if (i < kSNMMaxBuffers) _stage[1].offsets[i] = o; }
- (void)setVertexBytes:(const void *)b length:(NSUInteger)l atIndex:(NSUInteger)i { [self setBytes:b length:l atIndex:i stage:0]; }
- (void)setFragmentBytes:(const void *)b length:(NSUInteger)l atIndex:(NSUInteger)i { [self setBytes:b length:l atIndex:i stage:1]; }

- (void)setTexture:(id<MTLTexture>)texture atIndex:(NSUInteger)index stage:(int)s {
    if (index >= kSNMMaxTextures) return;
    SNMTexture *t = SNMTex(texture);
    if (t) [_cb keep:t];
    _stage[s].textures[index] = t ? t->view : VK_NULL_HANDLE;
}
- (void)setVertexTexture:(id<MTLTexture>)t atIndex:(NSUInteger)i { [self setTexture:t atIndex:i stage:0]; }
- (void)setFragmentTexture:(id<MTLTexture>)t atIndex:(NSUInteger)i { [self setTexture:t atIndex:i stage:1]; }

- (void)setSampler:(id<MTLSamplerState>)sampler atIndex:(NSUInteger)index stage:(int)s {
    if (index >= kSNMMaxSamplers) return;
    bool ok = [(id)sampler isKindOfClass:[SNMSampler class]];
    if (ok) [_cb keep:sampler];
    _stage[s].samplers[index] = ok ? ((SNMSampler *)sampler)->sampler : VK_NULL_HANDLE;
}
- (void)setVertexSamplerState:(id<MTLSamplerState>)s atIndex:(NSUInteger)i { [self setSampler:s atIndex:i stage:0]; }
- (void)setFragmentSamplerState:(id<MTLSamplerState>)s atIndex:(NSUInteger)i { [self setSampler:s atIndex:i stage:1]; }

- (void)useResource:(id<MTLResource>)resource usage:(MTLResourceUsage)usage stages:(MTLRenderStages)stages {
    [_cb keep:resource];   // argument buffers : la résidence est implicite en Vulkan
}

// --- États fixes ---

- (void)setViewport:(MTLViewport)v {
    // Hauteur négative : NDC Y vers le haut comme Metal (voir SNMFormats.mm, kSNMSwapWinding).
    VkViewport vp{(float)v.originX, (float)(v.originY + v.height), (float)v.width, (float)-v.height,
                  (float)v.znear, (float)v.zfar};
    vkCmdSetViewport(_cb->cmd, 0, 1, &vp);
}

- (void)setScissorRect:(MTLScissorRect)r {
    VkRect2D sc{{(int32_t)r.x, (int32_t)r.y}, {(uint32_t)r.width, (uint32_t)r.height}};
    vkCmdSetScissor(_cb->cmd, 0, 1, &sc);
}

- (void)setCullMode:(MTLCullMode)m { vkCmdSetCullMode(_cb->cmd, SNMCullMode(m)); }
- (void)setFrontFacingWinding:(MTLWinding)w { vkCmdSetFrontFace(_cb->cmd, SNMFrontFace(w)); }
- (void)setStencilReferenceValue:(uint32_t)v { vkCmdSetStencilReference(_cb->cmd, VK_STENCIL_FACE_FRONT_AND_BACK, v); }
- (void)setBlendColorRed:(float)r green:(float)g blue:(float)b alpha:(float)a {
    float c[4] = {r, g, b, a};
    vkCmdSetBlendConstants(_cb->cmd, c);
}
- (void)setTriangleFillMode:(MTLTriangleFillMode)mode {
    if (mode != MTLTriangleFillModeFill) SNM_LOG(@"setTriangleFillMode(Lines) non pris en charge (TODO pipeline variante)");
}

- (void)setDepthStencilState:(id<MTLDepthStencilState>)state {
    if (![(id)state isKindOfClass:[SNMDepthStencilState class]]) return;
    SNMDepthStencilState *d = (SNMDepthStencilState *)state;
    vkCmdSetDepthTestEnable(_cb->cmd, d->testEnable);
    vkCmdSetDepthWriteEnable(_cb->cmd, d->writeEnable);
    vkCmdSetDepthCompareOp(_cb->cmd, d->compareOp);
}

// --- Draws ---

- (bool)flush {
    if (!_pso) { SNM_LOG(@"draw sans pipeline"); return false; }
    VkCommandBuffer cmd = _cb->cmd;
    SNMPushDescriptors(_cb->dev, cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, _pso->layout,
                       {{&_pso->stageBindings[0], &_stage[0]}, {&_pso->stageBindings[1], &_stage[1]}});
    for (uint32_t b = 0; b < kSNMMaxBuffers; b++) {
        if (!(_pso->vertexBufferMask & (1u << b))) continue;
        if (!_stage[0].buffers[b]) { SNM_LOG(@"vertex buffer %u manquant", b); return false; }
        vkCmdBindVertexBuffers(cmd, b, 1, &_stage[0].buffers[b], &_stage[0].offsets[b]);
    }
    return true;
}

- (void)drawPrimitives:(MTLPrimitiveType)type vertexStart:(NSUInteger)start vertexCount:(NSUInteger)count
         instanceCount:(NSUInteger)instances baseInstance:(NSUInteger)baseInstance {
    if (![self flush]) return;
    vkCmdSetPrimitiveTopology(_cb->cmd, SNMTopology(type));
    vkCmdDraw(_cb->cmd, (uint32_t)count, (uint32_t)instances, (uint32_t)start, (uint32_t)baseInstance);
}

- (void)drawPrimitives:(MTLPrimitiveType)type vertexStart:(NSUInteger)start vertexCount:(NSUInteger)count
         instanceCount:(NSUInteger)instances {
    [self drawPrimitives:type vertexStart:start vertexCount:count instanceCount:instances baseInstance:0];
}

- (void)drawPrimitives:(MTLPrimitiveType)type vertexStart:(NSUInteger)start vertexCount:(NSUInteger)count {
    [self drawPrimitives:type vertexStart:start vertexCount:count instanceCount:1 baseInstance:0];
}

- (void)drawIndexedPrimitives:(MTLPrimitiveType)type indexCount:(NSUInteger)count indexType:(MTLIndexType)itype
                  indexBuffer:(id<MTLBuffer>)ib indexBufferOffset:(NSUInteger)offset
                instanceCount:(NSUInteger)instances baseVertex:(NSInteger)baseVertex baseInstance:(NSUInteger)baseInstance {
    if (![self flush]) return;
    VkBuffer b = SNMBufferHandle(ib);
    if (!b) { SNM_LOG(@"index buffer invalide"); return; }
    [_cb keep:ib];
    vkCmdSetPrimitiveTopology(_cb->cmd, SNMTopology(type));
    vkCmdBindIndexBuffer(_cb->cmd, b, offset, SNMIndexType(itype));
    vkCmdDrawIndexed(_cb->cmd, (uint32_t)count, (uint32_t)instances, 0, (int32_t)baseVertex, (uint32_t)baseInstance);
}

- (void)drawIndexedPrimitives:(MTLPrimitiveType)type indexCount:(NSUInteger)count indexType:(MTLIndexType)itype
                  indexBuffer:(id<MTLBuffer>)ib indexBufferOffset:(NSUInteger)offset instanceCount:(NSUInteger)instances {
    [self drawIndexedPrimitives:type indexCount:count indexType:itype indexBuffer:ib indexBufferOffset:offset
                  instanceCount:instances baseVertex:0 baseInstance:0];
}

- (void)drawIndexedPrimitives:(MTLPrimitiveType)type indexCount:(NSUInteger)count indexType:(MTLIndexType)itype
                  indexBuffer:(id<MTLBuffer>)ib indexBufferOffset:(NSUInteger)offset {
    [self drawIndexedPrimitives:type indexCount:count indexType:itype indexBuffer:ib indexBufferOffset:offset
                  instanceCount:1 baseVertex:0 baseInstance:0];
}

@end

// ---------------------------------------------------------------------------
// Compute
// ---------------------------------------------------------------------------

@interface SNMComputeEncoder : SNMObject <MTLComputeCommandEncoder>
- (instancetype)initWithCommandBuffer:(SNMCommandBuffer *)cb;
@end

@implementation SNMComputeEncoder {
    SNMCommandBuffer        *_cb;
    SNMComputePipelineState *_pso;
    SNMStageState            _st;
    NSString                *_label;
    bool                     _ended;
}

- (instancetype)initWithCommandBuffer:(SNMCommandBuffer *)cb {
    if (!(self = [super init])) return nil;
    _cb = cb;
    [cb beginEncoder:self];
    return self;
}

- (id<MTLDevice>)device { return _cb->dev; }
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)label { _label = [label copy]; }
- (MTLDispatchType)dispatchType { return MTLDispatchTypeSerial; }
- (void)pushDebugGroup:(NSString *)string {}
- (void)popDebugGroup {}
- (void)insertDebugSignpost:(NSString *)string {}

- (void)endEncoding {
    if (_ended) return;
    _ended = true;
    [_cb endEncoder:self];
}

- (void)setComputePipelineState:(id<MTLComputePipelineState>)state {
    if (![(id)state isKindOfClass:[SNMComputePipelineState class]]) { SNM_LOG(@"pipeline compute étranger"); return; }
    _pso = (SNMComputePipelineState *)state;
    [_cb keep:_pso];
}

- (void)setBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset atIndex:(NSUInteger)index {
    if (index >= kSNMMaxBuffers) return;
    if (buffer) [_cb keep:buffer];
    _st.buffers[index] = SNMBufferHandle(buffer);
    _st.offsets[index] = offset;
}

- (void)setBufferOffset:(NSUInteger)offset atIndex:(NSUInteger)index {
    if (index < kSNMMaxBuffers) _st.offsets[index] = offset;
}

- (void)setBytes:(const void *)bytes length:(NSUInteger)length atIndex:(NSUInteger)index {
    if (index >= kSNMMaxBuffers) return;
    SNMUpload u = [_cb upload:bytes length:length];
    _st.buffers[index] = u.buffer;
    _st.offsets[index] = u.offset;
}

- (void)setTexture:(id<MTLTexture>)texture atIndex:(NSUInteger)index {
    if (index >= kSNMMaxTextures) return;
    SNMTexture *t = SNMTex(texture);
    if (t) [_cb keep:t];
    _st.textures[index] = t ? t->view : VK_NULL_HANDLE;
}

- (void)setSamplerState:(id<MTLSamplerState>)sampler atIndex:(NSUInteger)index {
    if (index >= kSNMMaxSamplers) return;
    bool ok = [(id)sampler isKindOfClass:[SNMSampler class]];
    if (ok) [_cb keep:sampler];
    _st.samplers[index] = ok ? ((SNMSampler *)sampler)->sampler : VK_NULL_HANDLE;
}

- (void)useResource:(id<MTLResource>)resource usage:(MTLResourceUsage)usage { [_cb keep:resource]; }

- (void)dispatchThreadgroups:(MTLSize)groups threadsPerThreadgroup:(MTLSize)tg {
    if (!_pso) { SNM_LOG(@"dispatch sans pipeline"); return; }
    VkPipeline p = [_pso pipelineForThreadgroup:tg];
    if (!p) { SNM_LOG(@"pas de variante pour %lux%lux%lu", tg.width, tg.height, tg.depth); return; }
    VkCommandBuffer cmd = _cb->cmd;
    vkCmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_COMPUTE, p);
    SNMPushDescriptors(_cb->dev, cmd, VK_PIPELINE_BIND_POINT_COMPUTE, _pso->layout, {{&_pso->bindings, &_st}});
    vkCmdDispatch(cmd, (uint32_t)groups.width, (uint32_t)groups.height, (uint32_t)groups.depth);
}

// Grille non uniforme : on arrondit au threadgroup supérieur. Le shader traduit
// doit borner l'accès (air2spirv injecte le test ; docs/air2spirv.md).
- (void)dispatchThreads:(MTLSize)threads threadsPerThreadgroup:(MTLSize)tg {
    MTLSize g = MTLSizeMake((threads.width + tg.width - 1) / tg.width,
                            (threads.height + tg.height - 1) / tg.height,
                            (threads.depth + tg.depth - 1) / tg.depth);
    [self dispatchThreadgroups:g threadsPerThreadgroup:tg];
}

- (void)memoryBarrierWithScope:(MTLBarrierScope)scope { SNMVkFullBarrier(_cb->cmd); }

@end

// ---------------------------------------------------------------------------
// Blit
// ---------------------------------------------------------------------------

@interface SNMBlitEncoder : SNMObject <MTLBlitCommandEncoder>
- (instancetype)initWithCommandBuffer:(SNMCommandBuffer *)cb;
@end

@implementation SNMBlitEncoder {
    SNMCommandBuffer *_cb;
    NSString         *_label;
    bool              _ended;
}

- (instancetype)initWithCommandBuffer:(SNMCommandBuffer *)cb {
    if (!(self = [super init])) return nil;
    _cb = cb;
    [cb beginEncoder:self];
    return self;
}

- (id<MTLDevice>)device { return _cb->dev; }
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)label { _label = [label copy]; }
- (void)pushDebugGroup:(NSString *)string {}
- (void)popDebugGroup {}
- (void)insertDebugSignpost:(NSString *)string {}

- (void)endEncoding {
    if (_ended) return;
    _ended = true;
    [_cb endEncoder:self];
}

- (void)copyFromBuffer:(id<MTLBuffer>)src sourceOffset:(NSUInteger)so toBuffer:(id<MTLBuffer>)dst
     destinationOffset:(NSUInteger)dO size:(NSUInteger)size {
    VkBuffer s = SNMBufferHandle(src), d = SNMBufferHandle(dst);
    if (!s || !d || !size) return;
    [_cb keep:src]; [_cb keep:dst];
    VkBufferCopy c{so, dO, size};
    vkCmdCopyBuffer(_cb->cmd, s, d, 1, &c);
}

- (void)fillBuffer:(id<MTLBuffer>)buffer range:(NSRange)range value:(uint8_t)value {
    VkBuffer b = SNMBufferHandle(buffer);
    if (!b) return;
    if ((range.location | range.length) & 3) {
        SNM_LOG(@"fillBuffer : plage non alignée sur 4 (TODO compute de repli)");
        return;
    }
    [_cb keep:buffer];
    uint32_t v = value * 0x01010101u;
    vkCmdFillBuffer(_cb->cmd, b, range.location, range.length, v);
}

- (void)copyFromBuffer:(id<MTLBuffer>)src sourceOffset:(NSUInteger)so sourceBytesPerRow:(NSUInteger)bpr
   sourceBytesPerImage:(NSUInteger)bpi sourceSize:(MTLSize)size toTexture:(id<MTLTexture>)dst
      destinationSlice:(NSUInteger)slice destinationLevel:(NSUInteger)level destinationOrigin:(MTLOrigin)origin {
    VkBuffer s = SNMBufferHandle(src);
    SNMTexture *t = SNMTex(dst);
    uint32_t px = t ? SNMPixelFormatBytes(t.pixelFormat) : 0;
    if (!s || !t || !px) { SNM_LOG(@"copie buffer->texture non prise en charge"); return; }
    [_cb keep:src]; [_cb keep:dst];
    VkBufferImageCopy c{};
    c.bufferOffset = so;
    c.bufferRowLength = (uint32_t)(bpr / px);
    c.bufferImageHeight = bpi ? (uint32_t)(bpi / bpr) : 0;
    c.imageSubresource = {SNMIsDepthFormat(t.pixelFormat) ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT,
                          (uint32_t)level, (uint32_t)slice, 1};
    c.imageOffset = {(int32_t)origin.x, (int32_t)origin.y, (int32_t)origin.z};
    c.imageExtent = {(uint32_t)size.width, (uint32_t)size.height, (uint32_t)MAX(size.depth, 1u)};
    vkCmdCopyBufferToImage(_cb->cmd, s, t->image, VK_IMAGE_LAYOUT_GENERAL, 1, &c);
}

- (void)copyFromTexture:(id<MTLTexture>)src sourceSlice:(NSUInteger)slice sourceLevel:(NSUInteger)level
           sourceOrigin:(MTLOrigin)origin sourceSize:(MTLSize)size toBuffer:(id<MTLBuffer>)dst
      destinationOffset:(NSUInteger)dO destinationBytesPerRow:(NSUInteger)bpr
    destinationBytesPerImage:(NSUInteger)bpi {
    SNMTexture *t = SNMTex(src);
    VkBuffer d = SNMBufferHandle(dst);
    uint32_t px = t ? SNMPixelFormatBytes(t.pixelFormat) : 0;
    if (!d || !t || !px) { SNM_LOG(@"copie texture->buffer non prise en charge"); return; }
    [_cb keep:src]; [_cb keep:dst];
    VkBufferImageCopy c{};
    c.bufferOffset = dO;
    c.bufferRowLength = (uint32_t)(bpr / px);
    c.bufferImageHeight = bpi ? (uint32_t)(bpi / bpr) : 0;
    c.imageSubresource = {SNMIsDepthFormat(t.pixelFormat) ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT,
                          (uint32_t)level, (uint32_t)slice, 1};
    c.imageOffset = {(int32_t)origin.x, (int32_t)origin.y, (int32_t)origin.z};
    c.imageExtent = {(uint32_t)size.width, (uint32_t)size.height, (uint32_t)MAX(size.depth, 1u)};
    vkCmdCopyImageToBuffer(_cb->cmd, t->image, VK_IMAGE_LAYOUT_GENERAL, d, 1, &c);
}

- (void)copyFromTexture:(id<MTLTexture>)src sourceSlice:(NSUInteger)ss sourceLevel:(NSUInteger)sl
           sourceOrigin:(MTLOrigin)so sourceSize:(MTLSize)size toTexture:(id<MTLTexture>)dst
       destinationSlice:(NSUInteger)ds destinationLevel:(NSUInteger)dl destinationOrigin:(MTLOrigin)dO {
    SNMTexture *s = SNMTex(src), *d = SNMTex(dst);
    if (!s || !d) return;
    [_cb keep:src]; [_cb keep:dst];
    VkImageAspectFlags aspect = SNMIsDepthFormat(s.pixelFormat) ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT;
    VkImageCopy c{};
    c.srcSubresource = {aspect, (uint32_t)sl, (uint32_t)ss, 1};
    c.srcOffset = {(int32_t)so.x, (int32_t)so.y, (int32_t)so.z};
    c.dstSubresource = {aspect, (uint32_t)dl, (uint32_t)ds, 1};
    c.dstOffset = {(int32_t)dO.x, (int32_t)dO.y, (int32_t)dO.z};
    c.extent = {(uint32_t)size.width, (uint32_t)size.height, (uint32_t)MAX(size.depth, 1u)};
    vkCmdCopyImage(_cb->cmd, s->image, VK_IMAGE_LAYOUT_GENERAL, d->image, VK_IMAGE_LAYOUT_GENERAL, 1, &c);
}

- (void)synchronizeResource:(id<MTLResource>)resource { /* mémoire cohérente */ }

- (void)generateMipmapsForTexture:(id<MTLTexture>)texture {
    // TODO : chaîne de vkCmdBlitImage niveau par niveau.
    SNM_LOG(@"generateMipmapsForTexture non implémenté");
}

@end

// ===========================================================================
// SNMCommandBuffer
// ===========================================================================

@implementation SNMCommandBuffer {
    __weak id<MTLCommandQueue> _queue;
    VkCommandPool              _pool;
    VkFence                    _fence;
    BOOL                       _retained;
    NSMutableArray            *_keep;
    std::vector<SNMUploadChunk> _chunks;
    NSMutableArray<MTLCommandBufferHandler> *_scheduled, *_completed;
    MTLCommandBufferStatus     _status;
    NSError                   *_error;
    NSString                  *_label;
    dispatch_group_t           _group;
    CFTimeInterval             _gpuStart, _gpuEnd;
}

- (instancetype)initWithQueue:(id<MTLCommandQueue>)queue device:(SNMDevice *)device retained:(BOOL)retained {
    if (!(self = [super init])) return nil;
    _queue = queue;
    dev = device;
    _retained = retained;
    _keep = [NSMutableArray array];
    _scheduled = [NSMutableArray array];
    _completed = [NSMutableArray array];
    _group = dispatch_group_create();
    _status = MTLCommandBufferStatusNotEnqueued;

    VkCommandPoolCreateInfo pci{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
    pci.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT;
    pci.queueFamilyIndex = dev->vk.queueFamily;
    if (vkCreateCommandPool(dev->vk.device, &pci, nullptr, &_pool) != VK_SUCCESS) return nil;
    VkCommandBufferAllocateInfo ai{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
    ai.commandPool = _pool;
    ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
    ai.commandBufferCount = 1;
    if (vkAllocateCommandBuffers(dev->vk.device, &ai, &cmd) != VK_SUCCESS) return nil;
    VkCommandBufferBeginInfo bi{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    vkBeginCommandBuffer(cmd, &bi);
    SNMVkFullBarrier(cmd);   // dépendances avec les command buffers précédents
    return self;
}

- (void)releaseVulkan {
    VkDevice d = dev->vk.device;
    for (auto &c : _chunks) SNMVkFreeBuffer(&dev->vk, c.buffer, c.memory);
    _chunks.clear();
    if (_fence) { vkDestroyFence(d, _fence, nullptr); _fence = VK_NULL_HANDLE; }
    if (_pool) { vkDestroyCommandPool(d, _pool, nullptr); _pool = VK_NULL_HANDLE; cmd = VK_NULL_HANDLE; }
}

- (void)dealloc {
    if (_status == MTLCommandBufferStatusCommitted || _status == MTLCommandBufferStatusScheduled)
        dispatch_group_wait(_group, DISPATCH_TIME_FOREVER);
    [self releaseVulkan];
}

// --- Services pour les encodeurs ---

- (void)keep:(id)resource {
    if (_retained && resource) [_keep addObject:resource];
}

- (SNMUpload)upload:(const void *)bytes length:(NSUInteger)length {
    VkDeviceSize align = MAX(dev->vk.props.limits.minStorageBufferOffsetAlignment, (VkDeviceSize)16);
    if (_chunks.empty() || ((_chunks.back().used + align - 1) & ~(align - 1)) + length > _chunks.back().size) {
        SNMUploadChunk c;
        c.size = MAX((VkDeviceSize)(256 * 1024), (VkDeviceSize)length);
        void *p = nullptr;
        if (!SNMVkHostBuffer(&dev->vk, c.size, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_VERTEX_BUFFER_BIT |
                             VK_BUFFER_USAGE_INDEX_BUFFER_BIT | VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT,
                             &c.buffer, &c.memory, &p)) {
            SNM_LOG(@"upload : allocation impossible");
            return {VK_NULL_HANDLE, 0};
        }
        c.ptr = (uint8_t *)p;
        _chunks.push_back(c);
    }
    SNMUploadChunk &c = _chunks.back();
    VkDeviceSize off = (c.used + align - 1) & ~(align - 1);
    memcpy(c.ptr + off, bytes, length);
    c.used = off + length;
    return {c.buffer, off};
}

- (void)beginEncoder:(id)encoder {
    if (openEncoder) {
        SNM_LOG(@"encodeur ouvert alors qu'un autre l'est déjà : fermeture forcée");
        [openEncoder endEncoding];
    }
    if (encoderCount++ > 0) SNMVkFullBarrier(cmd);
    openEncoder = encoder;
}

- (void)endEncoder:(id)encoder {
    if (openEncoder == encoder) openEncoder = nil;
}

// --- MTLCommandBuffer ---

- (id<MTLDevice>)device { return dev; }
- (id<MTLCommandQueue>)commandQueue { return _queue; }
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)label { _label = [label copy]; }
- (BOOL)retainedReferences { return _retained; }
- (MTLCommandBufferStatus)status { @synchronized(self) { return _status; } }
- (NSError *)error { return _error; }
- (MTLCommandBufferErrorOption)errorOptions { return MTLCommandBufferErrorOptionNone; }
- (CFTimeInterval)GPUStartTime { return _gpuStart; }
- (CFTimeInterval)GPUEndTime { return _gpuEnd; }
- (CFTimeInterval)kernelStartTime { return _gpuStart; }
- (CFTimeInterval)kernelEndTime { return _gpuEnd; }
- (void)pushDebugGroup:(NSString *)string {}
- (void)popDebugGroup {}

- (void)enqueue {
    @synchronized(self) { if (_status == MTLCommandBufferStatusNotEnqueued) _status = MTLCommandBufferStatusEnqueued; }
}

- (void)addScheduledHandler:(MTLCommandBufferHandler)block {
    @synchronized(self) { [_scheduled addObject:[block copy]]; }
}

- (void)addCompletedHandler:(MTLCommandBufferHandler)block {
    @synchronized(self) { [_completed addObject:[block copy]]; }
}

- (id<MTLRenderCommandEncoder>)renderCommandEncoderWithDescriptor:(MTLRenderPassDescriptor *)rp {
    return [[SNMRenderEncoder alloc] initWithCommandBuffer:self descriptor:rp];
}

- (id<MTLComputeCommandEncoder>)computeCommandEncoder {
    return [[SNMComputeEncoder alloc] initWithCommandBuffer:self];
}

- (id<MTLComputeCommandEncoder>)computeCommandEncoderWithDispatchType:(MTLDispatchType)type {
    return [[SNMComputeEncoder alloc] initWithCommandBuffer:self];  // exécution série : conforme
}

- (id<MTLBlitCommandEncoder>)blitCommandEncoder {
    return [[SNMBlitEncoder alloc] initWithCommandBuffer:self];
}

- (void)presentDrawable:(id<MTLDrawable>)drawable {
    // CAMetalLayer exige un vrai MTLDevice Apple : présentation à l'écran = TODO
    // (docs/metal-layer.md § Présentation : recopie CPU vers IOSurface).
    SNM_LOG(@"presentDrawable non pris en charge");
}

- (void)runHandlers:(NSArray<MTLCommandBufferHandler> *)handlers {
    for (MTLCommandBufferHandler h in handlers) h(self);
}

- (void)commit {
    @synchronized(self) {
        if (_status == MTLCommandBufferStatusCommitted || _status >= MTLCommandBufferStatusScheduled) return;
        _status = MTLCommandBufferStatusCommitted;
    }
    if (openEncoder) {
        SNM_LOG(@"commit avec un encodeur ouvert : fermeture forcée");
        [openEncoder endEncoding];
    }
    vkEndCommandBuffer(cmd);

    VkFenceCreateInfo fci{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    vkCreateFence(dev->vk.device, &fci, nullptr, &_fence);
    VkSubmitInfo si{VK_STRUCTURE_TYPE_SUBMIT_INFO};
    si.commandBufferCount = 1;
    si.pCommandBuffers = &cmd;
    VkResult r;
    {
        std::lock_guard<std::mutex> g(dev->vk.queueLock);
        r = vkQueueSubmit(dev->vk.queue, 1, &si, _fence);
    }
    _gpuStart = [NSProcessInfo processInfo].systemUptime;

    NSArray *scheduled, *completed;
    @synchronized(self) {
        _status = (r == VK_SUCCESS) ? MTLCommandBufferStatusScheduled : MTLCommandBufferStatusError;
        if (r != VK_SUCCESS) _error = SNMError(MTLCommandBufferErrorInternal, [NSString stringWithFormat:@"vkQueueSubmit : %d", r]);
        scheduled = [_scheduled copy];
        completed = [_completed copy];
    }
    [self runHandlers:scheduled];

    dispatch_group_enter(_group);
    VkFence fence = _fence;
    VkDevice device = dev->vk.device;
    bool submitted = (r == VK_SUCCESS);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (submitted) {
            VkResult w = vkWaitForFences(device, 1, &fence, VK_TRUE, UINT64_MAX);
            @synchronized(self) {
                if (w == VK_SUCCESS) {
                    self->_status = MTLCommandBufferStatusCompleted;
                } else {
                    self->_status = MTLCommandBufferStatusError;
                    self->_error = SNMError(MTLCommandBufferErrorTimeout, @"vkWaitForFences (GPU perdu ?)");
                }
            }
        }
        self->_gpuEnd = [NSProcessInfo processInfo].systemUptime;
        [self runHandlers:completed];
        [self->_keep removeAllObjects];
        dispatch_group_leave(self->_group);
    });
}

- (void)waitUntilScheduled {
    // Le statut passe à Scheduled de façon synchrone dans -commit.
}

- (void)waitUntilCompleted {
    MTLCommandBufferStatus s = self.status;
    if (s == MTLCommandBufferStatusNotEnqueued || s == MTLCommandBufferStatusEnqueued) return;
    dispatch_group_wait(_group, DISPATCH_TIME_FOREVER);
}

@end
