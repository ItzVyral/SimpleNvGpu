// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// Test « triangle » (phase 4) : rendu hors écran 64x64, relecture, vérification.
//
// Le même binaire s'exécute :
//   - sur Metal d'Apple (référence) : ./triangle
//   - via SimpleNvMetal :            DYLD_INSERT_LIBRARIES=../../build/libSimpleNvMetal.dylib \
//                                    SNM_SPIRV_DIR=build/spirv [SNM_ANY_DEVICE=1] ./triangle
// Pour Apple Metal, les shaders viennent de build/triangle.metallib (compilé depuis
// shaders/triangle.metal). Pour SimpleNvMetal, de SNM_SPIRV_DIR (GLSL -> SPIR-V).
//
// Le triangle est volontairement asymétrique (pointe en haut) : le test détecte
// une image retournée (viewport) et vérifie le culling (sens de rotation).

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static const int W = 64, H = 64;

static int check(uint8_t *px, int x, int y, uint8_t r, uint8_t g, uint8_t b, const char *what) {
    uint8_t *p = px + (y * W + x) * 4;
    int ok = abs(p[0] - r) < 8 && abs(p[1] - g) < 8 && abs(p[2] - b) < 8;
    printf("  %-28s (%2d,%2d) = %3u %3u %3u %3u  -> %s\n", what, x, y, p[0], p[1], p[2], p[3], ok ? "OK" : "ÉCHEC");
    return ok;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        if (!dev) { printf("aucun MTLDevice\n"); return 1; }
        printf("device : %s (%s)\n", dev.name.UTF8String, NSStringFromClass([(id)dev class]).UTF8String);
        printf("Metal3 annoncé : %s\n", [dev supportsFamily:MTLGPUFamilyMetal3] ? "oui" : "non");

        NSError *err = nil;
        NSString *libPath = [[NSFileManager defaultManager].currentDirectoryPath
                             stringByAppendingPathComponent:@"build/triangle.metallib"];
        id<MTLLibrary> lib = [dev newLibraryWithURL:[NSURL fileURLWithPath:libPath] error:&err];
        if (!lib) { printf("bibliothèque : %s\n", err.localizedDescription.UTF8String); return 1; }

        // Positions lues par vertex_id depuis buffer(0) : pas de vertex descriptor.
        const float verts[] = { 0.0f, 0.8f,   -0.8f, -0.8f,   0.8f, -0.8f };  // anti-horaire en NDC (Y haut)
        id<MTLBuffer> vb = [dev newBufferWithBytes:verts length:sizeof(verts) options:MTLResourceStorageModeShared];

        MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
        pd.vertexFunction = [lib newFunctionWithName:@"vertex_main"];
        pd.fragmentFunction = [lib newFunctionWithName:@"fragment_main"];
        pd.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
        id<MTLRenderPipelineState> pso = [dev newRenderPipelineStateWithDescriptor:pd error:&err];
        if (!pso) { printf("pipeline : %s\n", err.localizedDescription.UTF8String); return 1; }

        MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                      width:W height:H mipmapped:NO];
        td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
        td.storageMode = MTLStorageModeManaged;
        id<MTLTexture> rt = [dev newTextureWithDescriptor:td];

        id<MTLCommandQueue> q = [dev newCommandQueue];

        // Passe 0 : sans culling -> forme et orientation verticale de l'image.
        // Passes 1 et 2 : culling Back avec front = CCW puis CW -> exactement une
        // des deux doit afficher le triangle. Laquelle dépend de la convention de
        // Metal : comparer la ligne « orientation » entre run-apple et run-snm.
        struct { MTLCullMode cull; MTLWinding front; const char *name; } passes[3] = {
            { MTLCullModeNone, MTLWindingCounterClockwise, "cull none" },
            { MTLCullModeBack, MTLWindingCounterClockwise, "cull back, front CCW" },
            { MTLCullModeBack, MTLWindingClockwise,        "cull back, front CW" },
        };
        int allOk = 1, visible[3] = {0, 0, 0};
        for (int pass = 0; pass < 3; pass++) {
            id<MTLCommandBuffer> cb = [q commandBuffer];
            MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
            rp.colorAttachments[0].texture = rt;
            rp.colorAttachments[0].loadAction = MTLLoadActionClear;
            rp.colorAttachments[0].storeAction = MTLStoreActionStore;
            rp.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 1, 1);  // fond bleu
            id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
            [enc setRenderPipelineState:pso];
            [enc setCullMode:passes[pass].cull];
            [enc setFrontFacingWinding:passes[pass].front];
            [enc setVertexBuffer:vb offset:0 atIndex:0];
            [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            [enc endEncoding];
            if (rt.storageMode == MTLStorageModeManaged) {
                id<MTLBlitCommandEncoder> bl = [cb blitCommandEncoder];
                [bl synchronizeResource:rt];
                [bl endEncoding];
            }
            [cb commit];
            [cb waitUntilCompleted];
            if (cb.status != MTLCommandBufferStatusCompleted) {
                printf("command buffer en erreur : %s\n", cb.error.localizedDescription.UTF8String);
                return 1;
            }

            uint8_t px[W * H * 4];
            [rt getBytes:px bytesPerRow:W * 4 fromRegion:MTLRegionMake2D(0, 0, W, H) mipmapLevel:0];
            uint8_t *center = px + (32 * W + 32) * 4;
            visible[pass] = center[0] > 200 && center[2] < 50;
            printf("passe %d (%s) : triangle %s\n", pass, passes[pass].name, visible[pass] ? "visible" : "absent");
            if (pass == 0) {
                // Pointe en haut (y=0 en haut de l'image) : (10,8) hors triangle, (10,56) dedans.
                // Image retournée verticalement -> ces deux tests s'inversent.
                allOk &= check(px, 32, 14, 255, 0, 0, "près de la pointe (rouge)");
                allOk &= check(px, 32, 50, 255, 0, 0, "près de la base (rouge)");
                allOk &= check(px, 10, 56, 255, 0, 0, "base gauche (rouge)");
                allOk &= check(px, 10,  8,   0, 0, 255, "à gauche de la pointe (bleu)");
                allOk &= check(px,  2,  2,   0, 0, 255, "coin haut-gauche (bleu)");
            }
        }
        if (visible[1] == visible[2]) {
            printf("culling incohérent : les deux orientations donnent le même résultat\n");
            allOk = 0;
        }
        // Référence mesurée sur Metal d'Apple (CI, 2026-12-05) : avec ces sommets
        // anti-horaires et front = CCW, le triangle est de face (visible).
        printf("orientation : face avant = %s (référence Apple : CCW)\n", visible[1] ? "CCW" : "CW");
        if (!visible[1]) allOk = 0;
        printf("%s\n", allOk ? "TRIANGLE OK" : "TRIANGLE ÉCHEC (voir docs/metal-layer.md § Diagnostic)");
        return allOk ? 0 : 2;
    }
}
