// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! API C de libsnvg, consommée par le backend NVK `nvkmd/snvg` (docs/nvk-port.md).
//! Prototypes : userspace/libsnvg/include/snvg.h. Toutes les fonctions renvoient
//! un IOReturn (0 = succès).
//!
//! # Safety
//! Tous les pointeurs doivent être soit nuls (refusés avec KERN_INVALID_ARGUMENT),
//! soit valides pour la durée de l'appel ; `dev` doit venir de `snvg_open` et ne
//! plus être utilisé après `snvg_close`.

#![allow(clippy::missing_safety_doc)] // contrat commun documenté ci-dessus

use std::ffi::c_void;

use crate::sys::*;
use crate::*;

/// Handle opaque côté C.
pub struct snvg_device(Device);

#[no_mangle]
pub unsafe extern "C" fn snvg_open(out: *mut *mut snvg_device) -> i32 {
    if out.is_null() { return KERN_INVALID_ARGUMENT; }
    match Device::open() {
        Ok(d) => { unsafe { *out = Box::into_raw(Box::new(snvg_device(d))) }; 0 }
        Err(e) => e.0,
    }
}

#[no_mangle]
pub unsafe extern "C" fn snvg_close(dev: *mut snvg_device) {
    if !dev.is_null() { drop(unsafe { Box::from_raw(dev) }); }
}

#[no_mangle]
pub unsafe extern "C" fn snvg_get_info(dev: *const snvg_device, out: *mut Info) -> i32 {
    let (Some(d), false) = (unsafe { dev.as_ref() }, out.is_null()) else { return KERN_INVALID_ARGUMENT };
    match d.0.info() { Ok(i) => { unsafe { *out = i }; 0 } Err(e) => e.0 }
}

#[no_mangle]
pub unsafe extern "C" fn snvg_bo_create(dev: *const snvg_device, size: u64, domain: u32, out: *mut BoCreateOut) -> i32 {
    let (Some(d), false) = (unsafe { dev.as_ref() }, out.is_null()) else { return KERN_INVALID_ARGUMENT };
    let dom = match domain { 1 => BoDomain::Sysmem, 2 => BoDomain::Vram, _ => return KERN_INVALID_ARGUMENT };
    match d.0.bo_create(size, dom) { Ok(o) => { unsafe { *out = o }; 0 } Err(e) => e.0 }
}

#[no_mangle]
pub unsafe extern "C" fn snvg_bo_destroy(dev: *const snvg_device, handle: u32) -> i32 {
    let Some(d) = (unsafe { dev.as_ref() }) else { return KERN_INVALID_ARGUMENT };
    d.0.bo_destroy(handle).err().map_or(0, |e| e.0)
}

/// Mappe le BO dans le processus. Le mapping reste valide jusqu'à snvg_bo_unmap.
#[no_mangle]
pub unsafe extern "C" fn snvg_bo_map(dev: *const snvg_device, handle: u32, addr: *mut *mut c_void, size: *mut u64) -> i32 {
    let Some(d) = (unsafe { dev.as_ref() }) else { return KERN_INVALID_ARGUMENT };
    if addr.is_null() || size.is_null() { return KERN_INVALID_ARGUMENT; }
    let mut a: mach_vm_address_t = 0;
    let mut s: mach_vm_size_t = 0;
    let kr = unsafe {
        IOConnectMapMemory64(d.0.raw_connection(), handle, mach_task_self_, &mut a, &mut s, kIOMapAnywhere)
    };
    if kr == 0 { unsafe { *addr = a as *mut c_void; *size = s; } }
    kr
}

#[no_mangle]
pub unsafe extern "C" fn snvg_bo_unmap(dev: *const snvg_device, handle: u32, addr: *mut c_void) -> i32 {
    let Some(d) = (unsafe { dev.as_ref() }) else { return KERN_INVALID_ARGUMENT };
    unsafe { IOConnectUnmapMemory64(d.0.raw_connection(), handle, mach_task_self_, addr as mach_vm_address_t) }
}

#[no_mangle]
pub unsafe extern "C" fn snvg_vm_bind(dev: *const snvg_device, ops: *const VmBindOp, count: u32) -> i32 {
    let Some(d) = (unsafe { dev.as_ref() }) else { return KERN_INVALID_ARGUMENT };
    if ops.is_null() { return KERN_INVALID_ARGUMENT; }
    let ops = unsafe { std::slice::from_raw_parts(ops, count as usize) };
    d.0.vm_bind(ops).err().map_or(0, |e| e.0)
}

#[no_mangle]
pub unsafe extern "C" fn snvg_channel_create(dev: *const snvg_device, engine: u32, out: *mut ChannelCreateOut) -> i32 {
    let (Some(d), false) = (unsafe { dev.as_ref() }, out.is_null()) else { return KERN_INVALID_ARGUMENT };
    let e = match engine { 1 => Engine::Graphics, 2 => Engine::Compute, 3 => Engine::Copy, _ => return KERN_INVALID_ARGUMENT };
    match d.0.channel_create(e) { Ok(o) => { unsafe { *out = o }; 0 } Err(err) => err.0 }
}

#[no_mangle]
pub unsafe extern "C" fn snvg_channel_destroy(dev: *const snvg_device, channel: u32) -> i32 {
    let Some(d) = (unsafe { dev.as_ref() }) else { return KERN_INVALID_ARGUMENT };
    d.0.channel_destroy(channel).err().map_or(0, |e| e.0)
}

#[no_mangle]
pub unsafe extern "C" fn snvg_exec(dev: *const snvg_device, channel: u32, push: *const Push, count: u32,
                            wait_channel: u32, wait_seqno: u64, out_seqno: *mut u64) -> i32 {
    let Some(d) = (unsafe { dev.as_ref() }) else { return KERN_INVALID_ARGUMENT };
    if push.is_null() || out_seqno.is_null() { return KERN_INVALID_ARGUMENT; }
    let push = unsafe { std::slice::from_raw_parts(push, count as usize) };
    let wait = if wait_channel != 0 { Some((wait_channel, wait_seqno)) } else { None };
    match d.0.exec(channel, push, wait) { Ok(s) => { unsafe { *out_seqno = s }; 0 } Err(e) => e.0 }
}

#[no_mangle]
pub unsafe extern "C" fn snvg_sync_wait(dev: *const snvg_device, channel: u32, seqno: u64, timeout_ns: u64) -> i32 {
    let Some(d) = (unsafe { dev.as_ref() }) else { return KERN_INVALID_ARGUMENT };
    d.0.sync_wait(channel, seqno, timeout_ns).err().map_or(0, |e| e.0)
}
