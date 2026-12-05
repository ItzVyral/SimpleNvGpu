// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! Déclarations FFI minimales : IOKit.framework, CoreFoundation et Mach (API C publiques).
//! Signatures recopiées des headers IOKit/IOKitLib.h, mach/*.h (SDK macOS).

#![allow(non_upper_case_globals, non_camel_case_types)]

use std::ffi::{c_char, c_void};

pub type kern_return_t = i32;
pub type mach_port_t = u32;
pub type io_object_t = mach_port_t;
pub type io_service_t = io_object_t;
pub type io_connect_t = io_object_t;
pub type task_port_t = mach_port_t;
pub type mach_vm_address_t = u64;
pub type mach_vm_size_t = u64;
pub type IOOptionBits = u32;
pub type CFMutableDictionaryRef = *mut c_void;
pub type CFDictionaryRef = *const c_void;

pub const KERN_SUCCESS: kern_return_t = 0;
pub const KERN_INVALID_ARGUMENT: kern_return_t = 4;
pub const KERN_FAILURE: kern_return_t = 5;
/// kIOMainPortDefault == MACH_PORT_NULL (IOKitLib.h, macOS 12+).
pub const kIOMainPortDefault: mach_port_t = 0;
/// kIOMapAnywhere (IOTypes.h).
pub const kIOMapAnywhere: IOOptionBits = 0x0000_0001;

#[cfg_attr(target_vendor = "apple", link(name = "IOKit", kind = "framework"))]
extern "C" {
    pub fn IOServiceMatching(name: *const c_char) -> CFMutableDictionaryRef;
    pub fn IOServiceGetMatchingService(mainPort: mach_port_t, matching: CFDictionaryRef) -> io_service_t;
    pub fn IOServiceOpen(service: io_service_t, owningTask: task_port_t, r#type: u32,
                         connect: *mut io_connect_t) -> kern_return_t;
    pub fn IOServiceClose(connect: io_connect_t) -> kern_return_t;
    pub fn IOObjectRelease(object: io_object_t) -> kern_return_t;

    pub fn IOConnectCallMethod(
        connection: mach_port_t, selector: u32,
        input: *const u64, inputCnt: u32,
        inputStruct: *const c_void, inputStructCnt: usize,
        output: *mut u64, outputCnt: *mut u32,
        outputStruct: *mut c_void, outputStructCnt: *mut usize,
    ) -> kern_return_t;

    pub fn IOConnectMapMemory64(connect: io_connect_t, memoryType: u32, intoTask: task_port_t,
                                atAddress: *mut mach_vm_address_t, ofSize: *mut mach_vm_size_t,
                                options: IOOptionBits) -> kern_return_t;
    pub fn IOConnectUnmapMemory64(connect: io_connect_t, memoryType: u32, fromTask: task_port_t,
                                  atAddress: mach_vm_address_t) -> kern_return_t;
}

#[cfg_attr(target_vendor = "apple", link(name = "CoreFoundation", kind = "framework"))]
extern "C" {}

extern "C" {
    /// Port de la tâche courante (mach_task_self() est une macro autour de cette variable).
    pub static mach_task_self_: mach_port_t;
}
