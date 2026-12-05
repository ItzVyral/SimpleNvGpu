// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! libsnvg — accès au kext SimpleNvGpu depuis userspace.
//!
//! Utilise uniquement l'API C publique d'IOKit.framework (IOServiceMatching,
//! IOServiceOpen, IOConnectCallMethod, IOConnectMapMemory64). Les structures
//! `#[repr(C)]` reflètent exactement `kext/SimpleNvGpu/SimpleNvShared.h` :
//! toute modification d'un côté doit être reportée de l'autre (les tests de
//! taille ci-dessous le vérifient).
//!
//! Interface C exportée (pour NVK, voir docs/nvk-port.md) : section `ffi_export`.

#![allow(non_camel_case_types)]

use std::ffi::{c_char, c_void, CString};
use std::fmt;

pub mod sys;
pub mod ffi_export;

use sys::*;

// ---------------------------------------------------------------------------
// ABI (miroir de SimpleNvShared.h)
// ---------------------------------------------------------------------------

pub const ABI_VERSION: u32 = 3;
pub const SERVICE_CLASS: &str = "SimpleNvGpu";

#[repr(u32)]
#[derive(Clone, Copy, Debug)]
pub enum Method {
    GetInfo = 0,
    UploadFirmware = 1,
    GspPrepare = 2,
    GspBoot = 3,
    ReadReg = 4,
    BoCreate = 5,
    BoDestroy = 6,
    VmBind = 7,
    ChannelCreate = 8,
    ChannelDestroy = 9,
    Exec = 10,
    SyncWait = 11,
}

#[repr(u32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FwKind { GspRm = 0, BooterLoad = 1, BooterUnload = 2, Fmc = 3, Vbios = 4 }

impl FwKind {
    pub const ALL: [FwKind; 5] = [FwKind::GspRm, FwKind::BooterLoad, FwKind::BooterUnload, FwKind::Fmc, FwKind::Vbios];
    pub fn name(self) -> &'static str {
        match self {
            FwKind::GspRm => "gsp-rm",
            FwKind::BooterLoad => "booter-load",
            FwKind::BooterUnload => "booter-unload",
            FwKind::Fmc => "fmc",
            FwKind::Vbios => "vbios",
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default)]
pub struct Info {
    pub abi_version: u32,
    pub phase: u32,
    pub vendor_id: u16,
    pub device_id: u16,
    pub subsys_vendor_id: u16,
    pub subsys_id: u16,
    pub class_rev: u32,
    pub pmc_boot0: u32,
    pub pmc_boot42: u32,
    pub chipset: u32,
    pub bar0_size: u64,
    pub bar1_size: u64,
    pub bar1_phys: u64,
    pub gsp_state: u32,
    pub fw_loaded_mask: u32,
    pub irq_count: u32,
    pub fb_state: u32,
    pub reserved: [u32; 8],
}

#[repr(u32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BoDomain { Sysmem = 1, Vram = 2 }

#[repr(C)] #[derive(Clone, Copy, Debug, Default)]
pub struct BoCreateIn { pub size: u64, pub domain: u32, pub flags: u32 }

#[repr(C)] #[derive(Clone, Copy, Debug, Default)]
pub struct BoCreateOut { pub handle: u32, pub reserved: u32, pub size: u64, pub dma_addr: u64 }

pub const VM_BIND_MAX_OPS: usize = 16;
pub const VM_MAP: u32 = 1;
pub const VM_UNMAP: u32 = 2;

#[repr(C)] #[derive(Clone, Copy, Debug, Default)]
pub struct VmBindOp { pub op: u32, pub handle: u32, pub bo_offset: u64, pub va: u64, pub range: u64 }

#[repr(C)] #[derive(Clone, Copy, Debug, Default)]
pub struct VmBindIn { pub count: u32, pub reserved: u32, pub ops: [VmBindOp; VM_BIND_MAX_OPS] }

#[repr(u32)]
#[derive(Clone, Copy, Debug)]
pub enum Engine { Graphics = 1, Compute = 2, Copy = 3 }

#[repr(C)] #[derive(Clone, Copy, Debug, Default)]
pub struct ChannelCreateIn { pub engine: u32, pub reserved: u32 }
#[repr(C)] #[derive(Clone, Copy, Debug, Default)]
pub struct ChannelCreateOut { pub channel: u32, pub hw_class: u32 }

pub const EXEC_MAX_PUSH: usize = 32;
#[repr(C)] #[derive(Clone, Copy, Debug, Default)]
pub struct Push { pub va: u64, pub length: u32, pub flags: u32 }

#[repr(C)] #[derive(Clone, Copy, Debug, Default)]
pub struct ExecIn {
    pub channel: u32,
    pub push_count: u32,
    pub wait_channel: u32,
    pub reserved: u32,
    pub wait_seqno: u64,
    pub push: [Push; EXEC_MAX_PUSH],
}

// ---------------------------------------------------------------------------
// Erreurs
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, PartialEq, Eq)]
pub struct Error(pub kern_return_t);

impl Error {
    pub fn name(self) -> &'static str {
        // Valeurs IOReturn publiques (IOKit/IOReturn.h) : iokit_common_err(x) = 0xE0000000 | x
        match self.0 as u32 {
            0xE00002BC => "kIOReturnError",
            0xE00002BD => "kIOReturnNoMemory",
            0xE00002BE => "kIOReturnNoResources",
            0xE00002C2 => "kIOReturnBadArgument",
            0xE00002C7 => "kIOReturnUnsupported",
            0xE00002CA => "kIOReturnIOError",
            0xE00002D5 => "kIOReturnBusy",
            0xE00002D6 => "kIOReturnTimeout",
            0xE00002D8 => "kIOReturnNotReady",
            0xE00002D9 => "kIOReturnNotAttached",
            0xE00002DB => "kIOReturnNoSpace",
            0xE00002E2 => "kIOReturnNotPermitted",
            0xE00002F0 => "kIOReturnNotFound",
            _ => "?",
        }
    }
}

impl fmt::Debug for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "0x{:08x} ({})", self.0 as u32, self.name())
    }
}
impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result { fmt::Debug::fmt(self, f) }
}
impl std::error::Error for Error {}

pub type Result<T> = std::result::Result<T, Error>;

fn check(kr: kern_return_t) -> Result<()> {
    if kr == KERN_SUCCESS { Ok(()) } else { Err(Error(kr)) }
}

// ---------------------------------------------------------------------------
// Connexion
// ---------------------------------------------------------------------------

pub struct Device {
    conn: io_connect_t,
}

/// Mapping CPU d'un BO, démappé au Drop.
pub struct Mapping<'a> {
    dev: &'a Device,
    handle: u32,
    addr: mach_vm_address_t,
    size: mach_vm_size_t,
}

impl Mapping<'_> {
    pub fn as_ptr(&self) -> *mut u8 { self.addr as *mut u8 }
    pub fn len(&self) -> usize { self.size as usize }
    pub fn is_empty(&self) -> bool { self.size == 0 }
    pub fn as_mut_slice(&mut self) -> &mut [u8] {
        unsafe { std::slice::from_raw_parts_mut(self.as_ptr(), self.len()) }
    }
}

impl Drop for Mapping<'_> {
    fn drop(&mut self) {
        unsafe { IOConnectUnmapMemory64(self.dev.conn, self.handle, mach_task_self_, self.addr) };
    }
}

impl Device {
    /// Ouvre le premier service SimpleNvGpu (root requis par le kext).
    pub fn open() -> Result<Device> {
        let name = CString::new(SERVICE_CLASS).unwrap();
        unsafe {
            let matching = IOServiceMatching(name.as_ptr() as *const c_char);
            if matching.is_null() { return Err(Error(KERN_FAILURE)); }
            // IOServiceGetMatchingService consomme la référence `matching`.
            let svc = IOServiceGetMatchingService(kIOMainPortDefault, matching);
            if svc == 0 { return Err(Error(KERN_FAILURE)); }
            let mut conn: io_connect_t = 0;
            let kr = IOServiceOpen(svc, mach_task_self_, 0, &mut conn);
            IOObjectRelease(svc);
            check(kr)?;
            Ok(Device { conn })
        }
    }

    pub fn raw_connection(&self) -> io_connect_t { self.conn }

    fn call(&self, m: Method, scalars_in: &[u64], struct_in: Option<(*const c_void, usize)>,
            scalars_out: &mut [u64], struct_out: Option<(*mut c_void, usize)>) -> Result<()> {
        let (si, sic) = struct_in.unwrap_or((std::ptr::null(), 0));
        let (so, mut soc) = struct_out.unwrap_or((std::ptr::null_mut(), 0));
        let mut out_cnt = scalars_out.len() as u32;
        let kr = unsafe {
            IOConnectCallMethod(
                self.conn, m as u32,
                if scalars_in.is_empty() { std::ptr::null() } else { scalars_in.as_ptr() },
                scalars_in.len() as u32,
                si, sic,
                if scalars_out.is_empty() { std::ptr::null_mut() } else { scalars_out.as_mut_ptr() },
                if scalars_out.is_empty() { std::ptr::null_mut() } else { &mut out_cnt },
                so,
                if so.is_null() { std::ptr::null_mut() } else { &mut soc },
            )
        };
        check(kr)
    }

    fn call_struct<I, O>(&self, m: Method, input: &I, output: &mut O) -> Result<()> {
        self.call(m, &[], Some((input as *const I as *const c_void, std::mem::size_of::<I>())),
                  &mut [], Some((output as *mut O as *mut c_void, std::mem::size_of::<O>())))
    }

    pub fn info(&self) -> Result<Info> {
        let mut info = Info::default();
        self.call(Method::GetInfo, &[], None, &mut [],
                  Some((&mut info as *mut Info as *mut c_void, std::mem::size_of::<Info>())))?;
        Ok(info)
    }

    pub fn upload_firmware(&self, kind: FwKind, data: &[u8]) -> Result<()> {
        self.call(Method::UploadFirmware, &[kind as u64],
                  Some((data.as_ptr() as *const c_void, data.len())), &mut [], None)
    }

    pub fn gsp_prepare(&self) -> Result<()> { self.call(Method::GspPrepare, &[], None, &mut [], None) }
    pub fn gsp_boot(&self) -> Result<()> { self.call(Method::GspBoot, &[], None, &mut [], None) }

    pub fn read_reg(&self, offset: u32) -> Result<u32> {
        let mut out = [0u64; 1];
        self.call(Method::ReadReg, &[offset as u64], None, &mut out, None)?;
        Ok(out[0] as u32)
    }

    pub fn bo_create(&self, size: u64, domain: BoDomain) -> Result<BoCreateOut> {
        let input = BoCreateIn { size, domain: domain as u32, flags: 0 };
        let mut out = BoCreateOut::default();
        self.call_struct(Method::BoCreate, &input, &mut out)?;
        Ok(out)
    }

    pub fn bo_destroy(&self, handle: u32) -> Result<()> {
        self.call(Method::BoDestroy, &[handle as u64], None, &mut [], None)
    }

    pub fn bo_map(&self, handle: u32) -> Result<Mapping<'_>> {
        let mut addr: mach_vm_address_t = 0;
        let mut size: mach_vm_size_t = 0;
        check(unsafe {
            IOConnectMapMemory64(self.conn, handle, mach_task_self_, &mut addr, &mut size, kIOMapAnywhere)
        })?;
        Ok(Mapping { dev: self, handle, addr, size })
    }

    pub fn vm_bind(&self, ops: &[VmBindOp]) -> Result<()> {
        if ops.is_empty() || ops.len() > VM_BIND_MAX_OPS { return Err(Error(KERN_INVALID_ARGUMENT)); }
        let mut input = VmBindIn { count: ops.len() as u32, ..Default::default() };
        input.ops[..ops.len()].copy_from_slice(ops);
        self.call(Method::VmBind, &[], Some((&input as *const _ as *const c_void, std::mem::size_of::<VmBindIn>())),
                  &mut [], None)
    }

    pub fn channel_create(&self, engine: Engine) -> Result<ChannelCreateOut> {
        let input = ChannelCreateIn { engine: engine as u32, reserved: 0 };
        let mut out = ChannelCreateOut::default();
        self.call_struct(Method::ChannelCreate, &input, &mut out)?;
        Ok(out)
    }

    pub fn channel_destroy(&self, channel: u32) -> Result<()> {
        self.call(Method::ChannelDestroy, &[channel as u64], None, &mut [], None)
    }

    /// Soumet des pushbuffers ; renvoie le seqno qui sera signalé à la fin.
    pub fn exec(&self, channel: u32, push: &[Push], wait: Option<(u32, u64)>) -> Result<u64> {
        if push.is_empty() || push.len() > EXEC_MAX_PUSH { return Err(Error(KERN_INVALID_ARGUMENT)); }
        let mut input = ExecIn { channel, push_count: push.len() as u32, ..Default::default() };
        if let Some((ch, seq)) = wait { input.wait_channel = ch; input.wait_seqno = seq; }
        input.push[..push.len()].copy_from_slice(push);
        let mut out = [0u64; 1];
        self.call(Method::Exec, &[], Some((&input as *const _ as *const c_void, std::mem::size_of::<ExecIn>())),
                  &mut out, None)?;
        Ok(out[0])
    }

    pub fn sync_wait(&self, channel: u32, seqno: u64, timeout_ns: u64) -> Result<()> {
        self.call(Method::SyncWait, &[channel as u64, seqno, timeout_ns], None, &mut [], None)
    }
}

impl Drop for Device {
    fn drop(&mut self) {
        unsafe { IOServiceClose(self.conn) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::mem::size_of;

    // Tailles attendues, calculées à la main depuis SimpleNvShared.h.
    #[test]
    fn abi_sizes() {
        assert_eq!(size_of::<Info>(), 104);
        assert_eq!(size_of::<BoCreateIn>(), 16);
        assert_eq!(size_of::<BoCreateOut>(), 24);
        assert_eq!(size_of::<VmBindOp>(), 32);
        assert_eq!(size_of::<VmBindIn>(), 8 + 32 * VM_BIND_MAX_OPS);
        assert_eq!(size_of::<Push>(), 16);
        assert_eq!(size_of::<ExecIn>(), 24 + 16 * EXEC_MAX_PUSH);
    }
}
