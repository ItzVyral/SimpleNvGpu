// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// Tables de conversion Metal -> Vulkan (enums publics des deux côtés).
#import "SNMCommon.h"

VkFormat SNMPixelFormat(MTLPixelFormat f) {
    switch (f) {
        case MTLPixelFormatR8Unorm:               return VK_FORMAT_R8_UNORM;
        case MTLPixelFormatR8Snorm:               return VK_FORMAT_R8_SNORM;
        case MTLPixelFormatR8Uint:                return VK_FORMAT_R8_UINT;
        case MTLPixelFormatR8Sint:                return VK_FORMAT_R8_SINT;
        case MTLPixelFormatR16Unorm:              return VK_FORMAT_R16_UNORM;
        case MTLPixelFormatR16Float:              return VK_FORMAT_R16_SFLOAT;
        case MTLPixelFormatR16Uint:               return VK_FORMAT_R16_UINT;
        case MTLPixelFormatR16Sint:               return VK_FORMAT_R16_SINT;
        case MTLPixelFormatRG8Unorm:              return VK_FORMAT_R8G8_UNORM;
        case MTLPixelFormatRG8Snorm:              return VK_FORMAT_R8G8_SNORM;
        case MTLPixelFormatR32Float:              return VK_FORMAT_R32_SFLOAT;
        case MTLPixelFormatR32Uint:               return VK_FORMAT_R32_UINT;
        case MTLPixelFormatR32Sint:               return VK_FORMAT_R32_SINT;
        case MTLPixelFormatRG16Unorm:             return VK_FORMAT_R16G16_UNORM;
        case MTLPixelFormatRG16Float:             return VK_FORMAT_R16G16_SFLOAT;
        case MTLPixelFormatRGBA8Unorm:            return VK_FORMAT_R8G8B8A8_UNORM;
        case MTLPixelFormatRGBA8Unorm_sRGB:       return VK_FORMAT_R8G8B8A8_SRGB;
        case MTLPixelFormatRGBA8Snorm:            return VK_FORMAT_R8G8B8A8_SNORM;
        case MTLPixelFormatRGBA8Uint:             return VK_FORMAT_R8G8B8A8_UINT;
        case MTLPixelFormatRGBA8Sint:             return VK_FORMAT_R8G8B8A8_SINT;
        case MTLPixelFormatBGRA8Unorm:            return VK_FORMAT_B8G8R8A8_UNORM;
        case MTLPixelFormatBGRA8Unorm_sRGB:       return VK_FORMAT_B8G8R8A8_SRGB;
        case MTLPixelFormatRGB10A2Unorm:          return VK_FORMAT_A2B10G10R10_UNORM_PACK32;
        case MTLPixelFormatRG11B10Float:          return VK_FORMAT_B10G11R11_UFLOAT_PACK32;
        case MTLPixelFormatRGB9E5Float:           return VK_FORMAT_E5B9G9R9_UFLOAT_PACK32;
        case MTLPixelFormatRG32Float:             return VK_FORMAT_R32G32_SFLOAT;
        case MTLPixelFormatRGBA16Unorm:           return VK_FORMAT_R16G16B16A16_UNORM;
        case MTLPixelFormatRGBA16Float:           return VK_FORMAT_R16G16B16A16_SFLOAT;
        case MTLPixelFormatRGBA32Float:           return VK_FORMAT_R32G32B32A32_SFLOAT;
        case MTLPixelFormatRGBA32Uint:            return VK_FORMAT_R32G32B32A32_UINT;
        case MTLPixelFormatRGBA32Sint:            return VK_FORMAT_R32G32B32A32_SINT;
        case MTLPixelFormatBC1_RGBA:              return VK_FORMAT_BC1_RGBA_UNORM_BLOCK;
        case MTLPixelFormatBC1_RGBA_sRGB:         return VK_FORMAT_BC1_RGBA_SRGB_BLOCK;
        case MTLPixelFormatBC3_RGBA:              return VK_FORMAT_BC3_UNORM_BLOCK;
        case MTLPixelFormatBC3_RGBA_sRGB:         return VK_FORMAT_BC3_SRGB_BLOCK;
        case MTLPixelFormatBC5_RGUnorm:           return VK_FORMAT_BC5_UNORM_BLOCK;
        case MTLPixelFormatBC7_RGBAUnorm:         return VK_FORMAT_BC7_UNORM_BLOCK;
        case MTLPixelFormatBC7_RGBAUnorm_sRGB:    return VK_FORMAT_BC7_SRGB_BLOCK;
        case MTLPixelFormatDepth16Unorm:          return VK_FORMAT_D16_UNORM;
        case MTLPixelFormatDepth32Float:          return VK_FORMAT_D32_SFLOAT;
        case MTLPixelFormatStencil8:              return VK_FORMAT_S8_UINT;
        case MTLPixelFormatDepth24Unorm_Stencil8: return VK_FORMAT_D24_UNORM_S8_UINT;
        case MTLPixelFormatDepth32Float_Stencil8: return VK_FORMAT_D32_SFLOAT_S8_UINT;
        default:                                  return VK_FORMAT_UNDEFINED;
    }
}

uint32_t SNMPixelFormatBytes(MTLPixelFormat f) {
    switch (f) {
        case MTLPixelFormatR8Unorm: case MTLPixelFormatR8Snorm: case MTLPixelFormatR8Uint:
        case MTLPixelFormatR8Sint: case MTLPixelFormatStencil8:
            return 1;
        case MTLPixelFormatR16Unorm: case MTLPixelFormatR16Float: case MTLPixelFormatR16Uint:
        case MTLPixelFormatR16Sint: case MTLPixelFormatRG8Unorm: case MTLPixelFormatRG8Snorm:
        case MTLPixelFormatDepth16Unorm:
            return 2;
        case MTLPixelFormatR32Float: case MTLPixelFormatR32Uint: case MTLPixelFormatR32Sint:
        case MTLPixelFormatRG16Unorm: case MTLPixelFormatRG16Float: case MTLPixelFormatRGBA8Unorm:
        case MTLPixelFormatRGBA8Unorm_sRGB: case MTLPixelFormatRGBA8Snorm: case MTLPixelFormatRGBA8Uint:
        case MTLPixelFormatRGBA8Sint: case MTLPixelFormatBGRA8Unorm: case MTLPixelFormatBGRA8Unorm_sRGB:
        case MTLPixelFormatRGB10A2Unorm: case MTLPixelFormatRG11B10Float: case MTLPixelFormatRGB9E5Float:
        case MTLPixelFormatDepth32Float: case MTLPixelFormatDepth24Unorm_Stencil8:
            return 4;
        case MTLPixelFormatRG32Float: case MTLPixelFormatRGBA16Unorm: case MTLPixelFormatRGBA16Float:
        case MTLPixelFormatDepth32Float_Stencil8:
            return 8;
        case MTLPixelFormatRGBA32Float: case MTLPixelFormatRGBA32Uint: case MTLPixelFormatRGBA32Sint:
            return 16;
        default:
            return 0;
    }
}

bool SNMIsDepthFormat(MTLPixelFormat f) {
    return f == MTLPixelFormatDepth16Unorm || f == MTLPixelFormatDepth32Float ||
           f == MTLPixelFormatStencil8 || f == MTLPixelFormatDepth24Unorm_Stencil8 ||
           f == MTLPixelFormatDepth32Float_Stencil8;
}

bool SNMHasStencil(MTLPixelFormat f) {
    return f == MTLPixelFormatStencil8 || f == MTLPixelFormatDepth24Unorm_Stencil8 ||
           f == MTLPixelFormatDepth32Float_Stencil8;
}

VkFormat SNMVertexFormat(MTLVertexFormat f) {
    switch (f) {
        case MTLVertexFormatFloat:              return VK_FORMAT_R32_SFLOAT;
        case MTLVertexFormatFloat2:             return VK_FORMAT_R32G32_SFLOAT;
        case MTLVertexFormatFloat3:             return VK_FORMAT_R32G32B32_SFLOAT;
        case MTLVertexFormatFloat4:             return VK_FORMAT_R32G32B32A32_SFLOAT;
        case MTLVertexFormatHalf2:              return VK_FORMAT_R16G16_SFLOAT;
        case MTLVertexFormatHalf4:              return VK_FORMAT_R16G16B16A16_SFLOAT;
        case MTLVertexFormatInt:                return VK_FORMAT_R32_SINT;
        case MTLVertexFormatInt2:               return VK_FORMAT_R32G32_SINT;
        case MTLVertexFormatInt3:               return VK_FORMAT_R32G32B32_SINT;
        case MTLVertexFormatInt4:               return VK_FORMAT_R32G32B32A32_SINT;
        case MTLVertexFormatUInt:               return VK_FORMAT_R32_UINT;
        case MTLVertexFormatUInt2:              return VK_FORMAT_R32G32_UINT;
        case MTLVertexFormatUInt3:              return VK_FORMAT_R32G32B32_UINT;
        case MTLVertexFormatUInt4:              return VK_FORMAT_R32G32B32A32_UINT;
        case MTLVertexFormatUChar4:             return VK_FORMAT_R8G8B8A8_UINT;
        case MTLVertexFormatUChar4Normalized:   return VK_FORMAT_R8G8B8A8_UNORM;
        case MTLVertexFormatChar4Normalized:    return VK_FORMAT_R8G8B8A8_SNORM;
        case MTLVertexFormatUShort2Normalized:  return VK_FORMAT_R16G16_UNORM;
        case MTLVertexFormatShort2Normalized:   return VK_FORMAT_R16G16_SNORM;
        case MTLVertexFormatUShort4Normalized:  return VK_FORMAT_R16G16B16A16_UNORM;
        case MTLVertexFormatShort4Normalized:   return VK_FORMAT_R16G16B16A16_SNORM;
        case MTLVertexFormatUInt1010102Normalized: return VK_FORMAT_A2B10G10R10_UNORM_PACK32;
        default:                                return VK_FORMAT_UNDEFINED;
    }
}

VkCompareOp SNMCompareOp(MTLCompareFunction f) {
    switch (f) {
        case MTLCompareFunctionNever:        return VK_COMPARE_OP_NEVER;
        case MTLCompareFunctionLess:         return VK_COMPARE_OP_LESS;
        case MTLCompareFunctionEqual:        return VK_COMPARE_OP_EQUAL;
        case MTLCompareFunctionLessEqual:    return VK_COMPARE_OP_LESS_OR_EQUAL;
        case MTLCompareFunctionGreater:      return VK_COMPARE_OP_GREATER;
        case MTLCompareFunctionNotEqual:     return VK_COMPARE_OP_NOT_EQUAL;
        case MTLCompareFunctionGreaterEqual: return VK_COMPARE_OP_GREATER_OR_EQUAL;
        case MTLCompareFunctionAlways:       return VK_COMPARE_OP_ALWAYS;
    }
    return VK_COMPARE_OP_ALWAYS;
}

VkBlendFactor SNMBlendFactor(MTLBlendFactor f) {
    switch (f) {
        case MTLBlendFactorZero:                     return VK_BLEND_FACTOR_ZERO;
        case MTLBlendFactorOne:                      return VK_BLEND_FACTOR_ONE;
        case MTLBlendFactorSourceColor:              return VK_BLEND_FACTOR_SRC_COLOR;
        case MTLBlendFactorOneMinusSourceColor:      return VK_BLEND_FACTOR_ONE_MINUS_SRC_COLOR;
        case MTLBlendFactorSourceAlpha:              return VK_BLEND_FACTOR_SRC_ALPHA;
        case MTLBlendFactorOneMinusSourceAlpha:      return VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
        case MTLBlendFactorDestinationColor:         return VK_BLEND_FACTOR_DST_COLOR;
        case MTLBlendFactorOneMinusDestinationColor: return VK_BLEND_FACTOR_ONE_MINUS_DST_COLOR;
        case MTLBlendFactorDestinationAlpha:         return VK_BLEND_FACTOR_DST_ALPHA;
        case MTLBlendFactorOneMinusDestinationAlpha: return VK_BLEND_FACTOR_ONE_MINUS_DST_ALPHA;
        case MTLBlendFactorSourceAlphaSaturated:     return VK_BLEND_FACTOR_SRC_ALPHA_SATURATE;
        case MTLBlendFactorBlendColor:               return VK_BLEND_FACTOR_CONSTANT_COLOR;
        case MTLBlendFactorOneMinusBlendColor:       return VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_COLOR;
        case MTLBlendFactorBlendAlpha:               return VK_BLEND_FACTOR_CONSTANT_ALPHA;
        case MTLBlendFactorOneMinusBlendAlpha:       return VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_ALPHA;
        case MTLBlendFactorSource1Color:             return VK_BLEND_FACTOR_SRC1_COLOR;
        case MTLBlendFactorOneMinusSource1Color:     return VK_BLEND_FACTOR_ONE_MINUS_SRC1_COLOR;
        case MTLBlendFactorSource1Alpha:             return VK_BLEND_FACTOR_SRC1_ALPHA;
        case MTLBlendFactorOneMinusSource1Alpha:     return VK_BLEND_FACTOR_ONE_MINUS_SRC1_ALPHA;
        default:                                     return VK_BLEND_FACTOR_ONE;
    }
}

VkBlendOp SNMBlendOp(MTLBlendOperation op) {
    switch (op) {
        case MTLBlendOperationAdd:             return VK_BLEND_OP_ADD;
        case MTLBlendOperationSubtract:        return VK_BLEND_OP_SUBTRACT;
        case MTLBlendOperationReverseSubtract: return VK_BLEND_OP_REVERSE_SUBTRACT;
        case MTLBlendOperationMin:             return VK_BLEND_OP_MIN;
        case MTLBlendOperationMax:             return VK_BLEND_OP_MAX;
        default:                               return VK_BLEND_OP_ADD;
    }
}

VkColorComponentFlags SNMWriteMask(MTLColorWriteMask m) {
    VkColorComponentFlags f = 0;
    if (m & MTLColorWriteMaskRed)   f |= VK_COLOR_COMPONENT_R_BIT;
    if (m & MTLColorWriteMaskGreen) f |= VK_COLOR_COMPONENT_G_BIT;
    if (m & MTLColorWriteMaskBlue)  f |= VK_COLOR_COMPONENT_B_BIT;
    if (m & MTLColorWriteMaskAlpha) f |= VK_COLOR_COMPONENT_A_BIT;
    return f;
}

VkPrimitiveTopology SNMTopology(MTLPrimitiveType t) {
    switch (t) {
        case MTLPrimitiveTypePoint:         return VK_PRIMITIVE_TOPOLOGY_POINT_LIST;
        case MTLPrimitiveTypeLine:          return VK_PRIMITIVE_TOPOLOGY_LINE_LIST;
        case MTLPrimitiveTypeLineStrip:     return VK_PRIMITIVE_TOPOLOGY_LINE_STRIP;
        case MTLPrimitiveTypeTriangle:      return VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
        case MTLPrimitiveTypeTriangleStrip: return VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP;
    }
    return VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
}

VkCullModeFlags SNMCullMode(MTLCullMode m) {
    switch (m) {
        case MTLCullModeNone:  return VK_CULL_MODE_NONE;
        case MTLCullModeFront: return VK_CULL_MODE_FRONT_BIT;
        case MTLCullModeBack:  return VK_CULL_MODE_BACK_BIT;
    }
    return VK_CULL_MODE_NONE;
}

// Le viewport est inversé (hauteur négative) pour garder la convention Metal
// « Y vers le haut » en NDC. Mesuré en CI avec le test triangle (MoltenVK,
// 2026-12-05) : sans inversion du winding, le culling correspond à Metal d'Apple
// (face avant CCW visible) ; avec inversion, il était à l'envers.
static const bool kSNMSwapWinding = false;

VkFrontFace SNMFrontFace(MTLWinding w) {
    bool cw = (w == MTLWindingClockwise);
    if (kSNMSwapWinding) cw = !cw;
    return cw ? VK_FRONT_FACE_CLOCKWISE : VK_FRONT_FACE_COUNTER_CLOCKWISE;
}

VkFilter SNMFilter(MTLSamplerMinMagFilter f) {
    return f == MTLSamplerMinMagFilterLinear ? VK_FILTER_LINEAR : VK_FILTER_NEAREST;
}

VkSamplerMipmapMode SNMMipMode(MTLSamplerMipFilter f) {
    return f == MTLSamplerMipFilterLinear ? VK_SAMPLER_MIPMAP_MODE_LINEAR : VK_SAMPLER_MIPMAP_MODE_NEAREST;
}

VkSamplerAddressMode SNMAddressMode(MTLSamplerAddressMode m) {
    switch (m) {
        case MTLSamplerAddressModeClampToEdge:        return VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
        case MTLSamplerAddressModeMirrorClampToEdge:  return VK_SAMPLER_ADDRESS_MODE_MIRROR_CLAMP_TO_EDGE;
        case MTLSamplerAddressModeRepeat:             return VK_SAMPLER_ADDRESS_MODE_REPEAT;
        case MTLSamplerAddressModeMirrorRepeat:       return VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT;
        case MTLSamplerAddressModeClampToZero:        return VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER;
        case MTLSamplerAddressModeClampToBorderColor: return VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER;
    }
    return VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
}

VkAttachmentLoadOp SNMLoadOp(MTLLoadAction a) {
    switch (a) {
        case MTLLoadActionClear:    return VK_ATTACHMENT_LOAD_OP_CLEAR;
        case MTLLoadActionLoad:     return VK_ATTACHMENT_LOAD_OP_LOAD;
        case MTLLoadActionDontCare: return VK_ATTACHMENT_LOAD_OP_DONT_CARE;
    }
    return VK_ATTACHMENT_LOAD_OP_LOAD;
}

VkAttachmentStoreOp SNMStoreOp(MTLStoreAction a) {
    switch (a) {
        case MTLStoreActionStore:
        case MTLStoreActionStoreAndMultisampleResolve:
            return VK_ATTACHMENT_STORE_OP_STORE;
        default:
            return VK_ATTACHMENT_STORE_OP_DONT_CARE;
    }
}

VkIndexType SNMIndexType(MTLIndexType t) {
    return t == MTLIndexTypeUInt16 ? VK_INDEX_TYPE_UINT16 : VK_INDEX_TYPE_UINT32;
}
