// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
/* libsnvg — API C (implémentée en Rust, userspace/libsnvg/src/ffi_export.rs).
 * Les structures sont celles de kext/SimpleNvGpu/SimpleNvShared.h.
 * Toutes les fonctions renvoient un IOReturn / kern_return_t (0 = succès). */
#pragma once

#include <stdint.h>
#include "../../../kext/SimpleNvGpu/SimpleNvShared.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct snvg_device snvg_device;

int  snvg_open(snvg_device **out);
void snvg_close(snvg_device *dev);
int  snvg_get_info(const snvg_device *dev, SnvgInfo *out);

int  snvg_bo_create(const snvg_device *dev, uint64_t size, uint32_t domain, SnvgBoCreateOut *out);
int  snvg_bo_destroy(const snvg_device *dev, uint32_t handle);
int  snvg_bo_map(const snvg_device *dev, uint32_t handle, void **addr, uint64_t *size);
int  snvg_bo_unmap(const snvg_device *dev, uint32_t handle, void *addr);

int  snvg_vm_bind(const snvg_device *dev, const SnvgVmBindOp *ops, uint32_t count);

int  snvg_channel_create(const snvg_device *dev, uint32_t engine, SnvgChannelCreateOut *out);
int  snvg_channel_destroy(const snvg_device *dev, uint32_t channel);
int  snvg_exec(const snvg_device *dev, uint32_t channel, const SnvgPush *push, uint32_t count,
               uint32_t wait_channel, uint64_t wait_seqno, uint64_t *out_seqno);
int  snvg_sync_wait(const snvg_device *dev, uint32_t channel, uint64_t seqno, uint64_t timeout_ns);

#ifdef __cplusplus
}
#endif
