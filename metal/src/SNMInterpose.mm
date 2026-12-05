// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// Interception de MTLCreateSystemDefaultDevice / MTLCopyAllDevices par dyld
// interposing (section __DATA,__interpose : mécanisme documenté de dyld).
//
//   DYLD_INSERT_LIBRARIES=/chemin/libSimpleNvMetal.dylib ./MonAppMetal
//
// Ne s'applique qu'aux processus où la bibliothèque est injectée. Les binaires
// système protégés par SIP et les apps « hardened runtime » sans l'entitlement
// com.apple.security.cs.allow-dyld-environment-variables ignorent la variable
// (docs/metal-layer.md § Injection).
//
// Variables :
//   SNM_DISABLE=1   passe directement aux fonctions Apple
//   SNM_FALLBACK=1  si SimpleNvMetal échoue, renvoie le device Apple au lieu de nil
//   SNM_KEEP_SYSTEM_DEVICES=1  MTLCopyAllDevices liste aussi les devices Apple
#import "SNMCommon.h"
#include <dlfcn.h>

// Vrai pendant la création du device sur ce thread : le pilote Vulkan peut
// lui-même appeler Metal (cas de MoltenVK) et doit alors obtenir les vrais devices
// Apple. Sans ce garde-fou : récursion dans dispatch_once, puis trap (constaté en CI).
static thread_local bool tInInit = false;

static SNMDevice *SNMShared(void) {
    static SNMDevice *dev;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tInInit = true;
        NSString *err = nil;
        dev = [[SNMDevice alloc] initWithError:&err];
        tInInit = false;
        if (!dev) SNM_LOG(@"initialisation impossible : %@", err);
    });
    return dev;
}

static bool SNMEnv(const char *name) {
    const char *v = getenv(name);
    return v && v[0] == '1';
}

// L'appel vient-il d'une image qui doit voir le vrai Metal ? (pilote Vulkan
// MoltenVK, loader Vulkan, ou cette bibliothèque elle-même)
static bool SNMCallerIsDriver(const void *ret) {
    Dl_info info;
    if (!ret || !dladdr(ret, &info) || !info.dli_fname) return false;
    const char *f = info.dli_fname;
    return strstr(f, "MoltenVK") || strstr(f, "libvulkan") || strstr(f, "libSimpleNvMetal");
}

static bool SNMPassThrough(const void *ret) {
    return SNMEnv("SNM_DISABLE") || tInInit || SNMCallerIsDriver(ret);
}

extern "C" id<MTLDevice> SNM_MTLCreateSystemDefaultDevice(void) NS_RETURNS_RETAINED;
extern "C" NSArray<id<MTLDevice>> *SNM_MTLCopyAllDevices(void) NS_RETURNS_RETAINED;

extern "C" id<MTLDevice> SNM_MTLCreateSystemDefaultDevice(void) {
    // Les appels faits DEPUIS l'image qui interpose atteignent la fonction d'origine.
    if (SNMPassThrough(__builtin_return_address(0))) return MTLCreateSystemDefaultDevice();
    SNMDevice *d = SNMShared();
    if (!d && SNMEnv("SNM_FALLBACK")) return MTLCreateSystemDefaultDevice();
    return d;
}

extern "C" NSArray<id<MTLDevice>> *SNM_MTLCopyAllDevices(void) {
    if (SNMPassThrough(__builtin_return_address(0))) return MTLCopyAllDevices();
    NSMutableArray *all = [NSMutableArray array];
    SNMDevice *d = SNMShared();
    if (d) [all addObject:d];
    if (SNMEnv("SNM_KEEP_SYSTEM_DEVICES") || (!d && SNMEnv("SNM_FALLBACK")))
        [all addObjectsFromArray:MTLCopyAllDevices()];
    return all;
}

typedef struct { const void *replacement; const void *replacee; } SNMInterpose;

__attribute__((used)) static const SNMInterpose kSNMInterposers[]
    __attribute__((section("__DATA,__interpose"))) = {
    { reinterpret_cast<const void *>(&SNM_MTLCreateSystemDefaultDevice),
      reinterpret_cast<const void *>(&MTLCreateSystemDefaultDevice) },
    { reinterpret_cast<const void *>(&SNM_MTLCopyAllDevices),
      reinterpret_cast<const void *>(&MTLCopyAllDevices) },
};
