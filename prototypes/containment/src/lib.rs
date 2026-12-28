//! Ways of starting a Windows program with fewer rights than the person who starts it.
//! None of them needs administrator rights.
#![cfg(windows)]

pub mod ask;
#[cfg(feature = "fence")]
pub mod certificates;
#[cfg(feature = "fence")]
pub mod crash;
#[cfg(feature = "crash-hunt")]
pub mod debugger;
pub mod outside;
#[cfg(feature = "fence")]
pub mod overlay;
#[cfg(feature = "fence")]
mod rights;
#[cfg(feature = "fence")]
pub mod sound;
#[cfg(feature = "fence")]
pub mod watch;

#[cfg(feature = "fence")]
pub use rights::*;
use std::ffi::c_void;
use std::io::{Error, Result};
use std::ptr::null_mut;
use windows_sys::Win32::Foundation::{CloseHandle, LocalFree, BOOL, HANDLE};
#[cfg(feature = "fence")]
use windows_sys::Win32::Security::Authorization::ConvertStringSidToSidW;
use windows_sys::Win32::Security::Authorization::ConvertSidToStringSidW;
use windows_sys::Win32::Security::*;
#[cfg(feature = "fence")]
use windows_sys::Win32::System::Environment::GetCommandLineW;
use windows_sys::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryExW};
use windows_sys::Win32::System::Threading::*;

/// Stands for "the modded game" in file permissions. Folders the game may use are opened to it.
pub const GAME_SID: &str = "S-1-9-5246700-1";

pub fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain([0]).collect()
}

fn check(ok: BOOL) -> Result<()> {
    if ok == 0 {
        Err(Error::last_os_error())
    } else {
        Ok(())
    }
}

#[cfg(feature = "fence")]
fn sid(text: &str) -> Result<PSID> {
    let mut sid = null_mut();
    check(unsafe { ConvertStringSidToSidW(wide(text).as_ptr(), &mut sid) })?;
    Ok(sid)
}

fn sid_text(sid: PSID) -> Result<String> {
    unsafe {
        let mut p = null_mut();
        check(ConvertSidToStringSidW(sid, &mut p))?;
        let len = (0..).take_while(|&i| *p.add(i) != 0).count();
        let text = String::from_utf16_lossy(std::slice::from_raw_parts(p, len));
        LocalFree(p.cast());
        Ok(text)
    }
}

/// The buffer is of u64 so that the structures in it are aligned.
fn token_info(token: HANDLE, class: TOKEN_INFORMATION_CLASS) -> Result<Vec<u64>> {
    unsafe {
        let mut len = 0;
        GetTokenInformation(token, class, null_mut(), 0, &mut len);
        let mut buf = vec![0u64; (len as usize).div_ceil(8)];
        check(GetTokenInformation(token, class, buf.as_mut_ptr().cast(), len, &mut len))?;
        Ok(buf)
    }
}

fn user_and_logon(token: HANDLE) -> Result<(String, Option<String>)> {
    unsafe {
        let user = token_info(token, TokenUser)?;
        let user = sid_text((*user.as_ptr().cast::<TOKEN_USER>()).User.Sid)?;
        let groups = token_info(token, TokenGroups)?;
        let groups = &*groups.as_ptr().cast::<TOKEN_GROUPS>();
        let list = std::slice::from_raw_parts(groups.Groups.as_ptr(), groups.GroupCount as usize);
        let logon = list
            .iter()
            .filter_map(|g| sid_text(g.Sid).ok())
            .find(|s| s.starts_with("S-1-5-5-"));
        Ok((user, logon))
    }
}

fn own_user() -> Result<String> {
    unsafe {
        let mut own = null_mut();
        check(OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut own))?;
        let user = user_and_logon(own)?.0;
        CloseHandle(own);
        Ok(user)
    }
}

/// Whether the running Steam answers this program. Takes the path of steamclient64.dll.
pub fn ask_steam(client: &str) -> Result<()> {
    unsafe {
        // 8: look for what it needs beside it.
        let lib = LoadLibraryExW(wide(client).as_ptr(), null_mut(), 8);
        if lib.is_null() {
            return Err(Error::last_os_error());
        }
        let connect = GetProcAddress(lib, c"Steam_CreateSteamPipe".as_ptr().cast())
            .ok_or_else(|| Error::other("no such function"))?;
        let connect: unsafe extern "C" fn() -> i32 = std::mem::transmute(connect);
        if connect() == 0 {
            return Err(Error::other("no answer"));
        }
        Ok(())
    }
}

/// Programs started by an administrator can't talk to a Steam that wasn't.
pub fn is_administrator() -> bool {
    unsafe {
        let mut own = null_mut();
        check(OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut own))
            .and_then(|()| token_info(own, TokenElevation))
            .is_ok_and(|t| t[0] as u32 != 0)
    }
}

/// Where a program or library keeps the address of a Windows function it uses.
unsafe fn import(module: *mut c_void, wanted: &str) -> Option<*mut *mut c_void> {
    let base = module.cast::<u8>();
    let number = |at: usize| base.add(at).cast::<u32>().read_unaligned() as usize;
    let header = number(0x3C);
    // The second entry of the 64-bit header's list of tables.
    let mut dll = number(header + 24 + 112 + 8);
    while number(dll + 12) != 0 {
        let (names, slots) = (number(dll), number(dll + 16));
        let names = if names == 0 { slots } else { names };
        for i in 0.. {
            let name = base.add(names + i * 8).cast::<u64>().read_unaligned();
            if name == 0 {
                break;
            }
            // The top bit means it has a number instead of a name.
            if name >> 63 == 0 {
                let text = std::ffi::CStr::from_ptr(base.add(name as usize + 2).cast());
                if text.to_bytes() == wanted.as_bytes() {
                    return Some(base.add(slots + i * 8).cast());
                }
            }
        }
        dll += 20;
    }
    None
}

#[repr(C)]
pub struct GdInit {
    minimum_level: i32,
    userdata: *mut c_void,
    initialize: extern "C" fn(*mut c_void, i32),
    deinitialize: extern "C" fn(*mut c_void, i32),
}

extern "C" fn nothing(_: *mut c_void, _: i32) {}

/// What the game calls first in the library that the loader replaces. The game Steam started
/// gets no further than this: it starts itself again inside the fence and waits.
///
/// # Safety
/// Only for Godot to call.
#[no_mangle]
pub unsafe extern "C" fn sentry_gdextension_init(
    get_proc_address: *mut c_void,
    library: *mut c_void,
    init: *mut GdInit,
) -> u8 {
    #[cfg(feature = "fence")]
    if std::env::var_os("DMM_FENCED").is_none() && std::env::var_os("DMM_TRIAL").is_none() {
        std::env::set_var("DMM_FENCED", "1");
        let line = GetCommandLineW();
        let len = (0..).take_while(|&i| *line.add(i) != 0).count();
        let line = String::from_utf16_lossy(std::slice::from_raw_parts(line, len));
        let mode = std::env::var("DMM_MODE").ok().and_then(|m| Mode::parse(&m));
        // Never carry on without the fence.
        let code = match launch(mode.unwrap_or(Mode::Tight), &line, None) {
            Ok((process, _)) => wait(process, INFINITE).unwrap_or(1),
            Err(e) => {
                eprintln!("fence failed: {e}");
                99
            }
        };
        std::process::exit(code as i32);
    }
    if cfg!(not(feature = "fence")) || std::env::var_os("DMM_TRIAL").is_some() {
        return trial_init(get_proc_address, library, init);
    }
    (*init).minimum_level = 0;
    (*init).userdata = null_mut();
    (*init).initialize = nothing;
    (*init).deinitialize = nothing;
    1
}

/// The time as Steam's own logs give it (UTC).
pub(crate) fn clock() -> String {
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH);
    let s = now.unwrap_or_default().as_secs();
    format!("{:02}:{:02}:{:02}", s / 3600 % 24, s / 60 % 60, s % 60)
}

/// Keeps this library loaded until the game has ended. The game unloads it while closing, and
/// the sound thread and the calls that lead here would then run into nothing.
unsafe fn stay() -> bool {
    use windows_sys::Win32::System::LibraryLoader::GetModuleHandleExW;
    let mut own = null_mut();
    // 5: for good, and the library this address is in.
    GetModuleHandleExW(5, (stay as *const ()).cast(), &mut own) != 0
}

#[cfg(feature = "crash-hunt")]
/// Damages the memory on purpose after a while, to test whether that leaves a crash report.
fn damage_memory() {
    use windows_sys::Win32::System::Memory::{GetProcessHeap, HeapAlloc, HeapFree};
    std::thread::spawn(|| unsafe {
        std::thread::sleep(std::time::Duration::from_secs(8));
        let heap = GetProcessHeap();
        let p = HeapAlloc(heap, 0, 100_000);
        HeapFree(heap, 0, p);
        HeapFree(heap, 0, p);
    });
}

type EntryPoint = unsafe extern "C" fn(*mut c_void, *mut c_void, *mut GdInit) -> u8;

/// In the trial: loads the Steam overlay and the script guard if asked to, then hands over to
/// DefiladeSE, which hands over to the game's own library.
unsafe fn trial_init(get: *mut c_void, library: *mut c_void, init: *mut GdInit) -> u8 {
    let log = |text: String| {
        use std::io::Write;
        let Some(path) = std::env::var_os("DMM_TRIAL_LOG") else { return };
        if let Ok(mut f) = std::fs::OpenOptions::new().append(true).create(true).open(path) {
            let _ = writeln!(f, "{} [{}] {text}", clock(), std::process::id());
        }
    };
    let load = |path: &str| {
        // 8: look for what it needs beside it.
        let lib = LoadLibraryExW(wide(path).as_ptr(), null_mut(), 8);
        let result = if lib.is_null() { Error::last_os_error().to_string() } else { "ok".into() };
        log(format!("load {path}: {result}"));
        lib
    };
    let entry = |lib: *mut c_void, name: &std::ffi::CStr| {
        (!lib.is_null())
            .then(|| GetProcAddress(lib, name.as_ptr().cast()))
            .flatten()
            .map(|f| std::mem::transmute::<_, EntryPoint>(f))
    };
    if std::env::var_os("DMM_TRIAL_NO_STAY").is_none() {
        log(format!("stay loaded: {}", stay()));
    }
    if let Ok(path) = std::env::var("DMM_TRIAL_OVERLAY") {
        let _overlay = load(&path);
        #[cfg(feature = "fence")]
        if !_overlay.is_null() {
            log(format!("watching {} overlay calls", watch::spy(_overlay)));
            log(format!("change who may use Steam's shared part: {}", watch::try_to_keep_access()));
        }
    }
    if let Ok(path) = std::env::var("DMM_TRIAL_GUARD") {
        match entry(load(&path), c"guard_init") {
            Some(f) => log(format!("guard said {}", f(get, library, init))),
            None => log("no guard".into()),
        }
    }
    if std::env::var_os("DMM_ASK").is_some() {
        log(format!("mods folder button: {:?}", ask::install()));
        let sentry = std::env::current_exe().unwrap_or_default().with_file_name("libsentry_orig.dll");
        let _sentry = load(&sentry.to_string_lossy());
        #[cfg(feature = "fence")]
        if !_sentry.is_null() && std::env::var_os("DMM_TRIAL_FIX").is_some() {
            log(format!("crash reporting: {:?}", crash::install(_sentry)));
            log(format!("web certificates: {:?}", certificates::install()));
            log(format!("sound device changes: {:?}", sound::install()));
        }
    }
    let loader = std::env::var("DMM_TRIAL_LOADER").unwrap_or_default();
    let Some(f) = entry(load(&loader), c"sentry_gdextension_init") else {
        log("DefiladeSE didn't load, so the game was closed".into());
        std::process::exit(96);
    };
    let said = f(get, library, init);
    log(format!("DefiladeSE said {said}"));
    #[cfg(feature = "crash-hunt")]
    if std::env::var_os("DMM_TRIAL_BREAK").is_some() {
        damage_memory();
    }
    said
}
