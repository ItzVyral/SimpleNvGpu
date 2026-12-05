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

static SNMDevice *SNMShared(void) {
    static SNMDevice *dev;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *err = nil;
        dev = [[SNMDevice alloc] initWithError:&err];
        if (!dev) SNM_LOG(@"initialisation impossible : %@", err);
    });
    return dev;
}

static bool SNMEnv(const char *name) {
    const char *v = getenv(name);
    return v && v[0] == '1';
}

extern "C" id<MTLDevice> SNM_MTLCreateSystemDefaultDevice(void) NS_RETURNS_RETAINED;
extern "C" NSArray<id<MTLDevice>> *SNM_MTLCopyAllDevices(void) NS_RETURNS_RETAINED;

extern "C" id<MTLDevice> SNM_MTLCreateSystemDefaultDevice(void) {
    // Les appels faits DEPUIS l'image qui interpose atteignent la fonction d'origine.
    if (SNMEnv("SNM_DISABLE")) return MTLCreateSystemDefaultDevice();
    SNMDevice *d = SNMShared();
    if (!d && SNMEnv("SNM_FALLBACK")) return MTLCreateSystemDefaultDevice();
    return d;
}

extern "C" NSArray<id<MTLDevice>> *SNM_MTLCopyAllDevices(void) {
    if (SNMEnv("SNM_DISABLE")) return MTLCopyAllDevices();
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
