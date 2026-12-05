// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SNMObject — filet de sécurité : une méthode de protocole Metal non implémentée
// est loguée et renvoie 0/nil au lieu de lever « unrecognized selector ».
#import "SNMCommon.h"
#import <objc/runtime.h>

NSError *SNMError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"SimpleNvMetal" code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"erreur"}];
}

static const char *SNMFindTypes(Protocol *proto, SEL sel, int depth) {
    if (!proto || depth > 8) return nullptr;
    for (int required = 1; required >= 0; required--) {
        struct objc_method_description d = protocol_getMethodDescription(proto, sel, (BOOL)required, YES);
        if (d.types) return d.types;
    }
    unsigned n = 0;
    Protocol *__unsafe_unretained *parents = protocol_copyProtocolList(proto, &n);
    const char *found = nullptr;
    for (unsigned i = 0; i < n && !found; i++) found = SNMFindTypes(parents[i], sel, depth + 1);
    free(parents);
    return found;
}

@implementation SNMObject

- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    NSMethodSignature *sig = [super methodSignatureForSelector:sel];
    if (sig) return sig;
    for (Class c = [self class]; c; c = class_getSuperclass(c)) {
        unsigned n = 0;
        Protocol *__unsafe_unretained *protos = class_copyProtocolList(c, &n);
        const char *types = nullptr;
        for (unsigned i = 0; i < n && !types; i++) types = SNMFindTypes(protos[i], sel, 0);
        free(protos);
        if (types) return [NSMethodSignature signatureWithObjCTypes:types];
    }
    return nil;
}

- (void)forwardInvocation:(NSInvocation *)inv {
    static NSMutableSet<NSString *> *seen;
    static std::mutex lock;
    NSString *key = [NSString stringWithFormat:@"-[%@ %@]", NSStringFromClass([self class]),
                     NSStringFromSelector(inv.selector)];
    {
        std::lock_guard<std::mutex> g(lock);
        if (!seen) seen = [NSMutableSet set];
        if (![seen containsObject:key]) {
            [seen addObject:key];
            SNM_LOG(@"NON IMPLÉMENTÉ : %@ (renvoie 0/nil)", key);
        }
    }
    NSUInteger len = inv.methodSignature.methodReturnLength;
    if (len) {
        void *zero = calloc(1, len);
        [inv setReturnValue:zero];
        free(zero);
    }
}

@end
