// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// Équivalent du fichier <produit>_info.c que Xcode génère pour les kexts.
// Nécessaire uniquement pour la compilation via le Makefile.
#include <mach/mach_types.h>
#include <mach/kmod.h>

extern kern_return_t _start(kmod_info_t *ki, void *data);
extern kern_return_t _stop(kmod_info_t *ki, void *data);

__attribute__((visibility("default")))
KMOD_EXPLICIT_DECL(com.simplenvgpu.SimpleNvGpu, "0.3.0", _start, _stop)

// Kext C++ IOKit pur : pas de fonctions start/stop C.
__private_extern__ kmod_start_func_t *_realmain = 0;
__private_extern__ kmod_stop_func_t  *_antimain = 0;
__private_extern__ int _kext_apple_cc = __APPLE_CC__;
