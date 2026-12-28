//! Starts a program with fewer rights than the person has, and opens single folders to it.
//! Only in a build with the feature `fence`.

use crate::{check, sid, user_and_logon, wide, GAME_SID};
use std::ffi::c_void;
use std::io::{Error, Result};
use std::mem::{size_of, zeroed};
use std::ptr::{null, null_mut};
use windows_sys::Win32::Foundation::{CloseHandle, HANDLE};
use windows_sys::Win32::Security::Authorization::{
    ConvertStringSecurityDescriptorToSecurityDescriptorW, GetNamedSecurityInfoW, GetSecurityInfo, SetEntriesInAclW,
    SetNamedSecurityInfoW, SetSecurityInfo, DENY_ACCESS, EXPLICIT_ACCESS_W, GRANT_ACCESS, SE_FILE_OBJECT,
    SE_WINDOW_OBJECT, TRUSTEE_IS_SID,
};
use windows_sys::Win32::Security::Isolation::{
    CreateAppContainerProfile, DeriveAppContainerSidFromAppContainerName,
};
use windows_sys::Win32::Security::*;
use windows_sys::Win32::System::StationsAndDesktops::{GetProcessWindowStation, GetThreadDesktop};
use windows_sys::Win32::System::Threading::*;

const APP_CONTAINER: &str = "DefiladeFenceTest";

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Mode {
    /// An ordinary program of a person who isn't an administrator.
    Medium,
    /// Can read what the person can, but change almost nothing.
    Low,
    /// Can only touch what is open to every user, or to `GAME_SID`.
    Fenced,
    /// The same, without what is only open to signed-in people, such as changing other drives.
    Tight,
    /// The same, without the id of this sign-in, which can read the memory of other programs.
    /// Steam doesn't answer without it.
    Tighter,
    AppContainer,
}

impl Mode {
    pub fn parse(s: &str) -> Option<Self> {
        Some(match s {
            "medium" => Self::Medium,
            "low" => Self::Low,
            "fenced" => Self::Fenced,
            "tight" => Self::Tight,
            "tighter" => Self::Tighter,
            "appcontainer" => Self::AppContainer,
            _ => return None,
        })
    }
}


fn set_integrity(token: HANDLE, level: &str) -> Result<()> {
    let label = TOKEN_MANDATORY_LABEL {
        Label: SID_AND_ATTRIBUTES { Sid: sid(level)?, Attributes: 0x20 },
    };
    check(unsafe {
        SetTokenInformation(
            token,
            TokenIntegrityLevel,
            (&raw const label).cast(),
            (size_of::<TOKEN_MANDATORY_LABEL>() + 16) as u32,
        )
    })
}

fn token(mode: Mode) -> Result<HANDLE> {
    unsafe {
        let mut own = null_mut();
        check(OpenProcessToken(GetCurrentProcess(), TOKEN_ALL_ACCESS, &mut own))?;
        let (user, logon) = user_and_logon(own)?;
        let mut new = null_mut();
        let fenced = matches!(mode, Mode::Fenced | Mode::Tight | Mode::Tighter);
        if fenced {
            // Every access is checked twice: as the person, and as only these. The person's
            // own id is missing, so what only they may open stays closed.
            // Everyone, Users, and Restricted, which may read most of the person's registry.
            let mut names = vec![GAME_SID, "S-1-1-0", "S-1-5-32-545", "S-1-5-12"];
            if mode == Mode::Fenced {
                // Authenticated Users and Interactive.
                names.extend(["S-1-5-11", "S-1-5-4"]);
            }
            if mode == Mode::Tighter {
                open_screen()?;
            } else {
                names.extend(logon.as_deref());
            }
            let sids = names
                .iter()
                .map(|s| Ok(SID_AND_ATTRIBUTES { Sid: sid(s)?, Attributes: 0 }))
                .collect::<Result<Vec<_>>>()?;
            check(CreateRestrictedToken(
                own, DISABLE_MAX_PRIVILEGE, 0, null(), 0, null(),
                sids.len() as u32, sids.as_ptr(), &mut new,
            ))?;
        } else {
            check(CreateRestrictedToken(
                own, LUA_TOKEN, 0, null(), 0, null(), 0, null(), &mut new,
            ))?;
        }
        // New objects have to be open to the program that makes them.
        let mut sddl = format!("D:(A;;GA;;;SY)(A;;GA;;;{user})");
        if fenced {
            sddl += &format!("(A;;GA;;;{GAME_SID})");
        }
        if let Some(l) = &logon {
            sddl += &format!("(A;;GXGR;;;{l})");
        }
        let mut sd = null_mut();
        check(ConvertStringSecurityDescriptorToSecurityDescriptorW(
            wide(&sddl).as_ptr(), 1, &mut sd, null_mut(),
        ))?;
        let (mut present, mut defaulted, mut acl) = (0, 0, null_mut());
        check(GetSecurityDescriptorDacl(sd, &mut present, &mut acl, &mut defaulted))?;
        let dacl = TOKEN_DEFAULT_DACL { DefaultDacl: acl };
        check(SetTokenInformation(
            new, TokenDefaultDacl, (&raw const dacl).cast(),
            size_of::<TOKEN_DEFAULT_DACL>() as u32 + (*acl).AclSize as u32,
        ))?;
        let owner = TOKEN_OWNER { Owner: sid(&user)? };
        check(SetTokenInformation(
            new, TokenOwner, (&raw const owner).cast(), size_of::<TOKEN_OWNER>() as u32,
        ))?;
        let level = if mode == Mode::Low {
            "S-1-16-4096"
        } else {
            "S-1-16-8192"
        };
        set_integrity(new, level)?;
        CloseHandle(own);
        Ok(new)
    }
}

fn app_container_sid() -> Result<PSID> {
    unsafe {
        let name = wide(APP_CONTAINER);
        let mut sid = null_mut();
        CreateAppContainerProfile(
            name.as_ptr(), name.as_ptr(), name.as_ptr(), null(), 0, &mut sid,
        );
        if sid.is_null() {
            let hr = DeriveAppContainerSidFromAppContainerName(name.as_ptr(), &mut sid);
            if hr < 0 {
                return Err(Error::from_raw_os_error(hr));
            }
        }
        Ok(sid)
    }
}

/// Starts a program. The caller owns the returned process handle.
pub fn launch(mode: Mode, command: &str, folder: Option<&str>) -> Result<(HANDLE, u32)> {
    launch_with(mode, command, folder, false)
}

/// `same_output`: what it prints goes where this program's own output goes.
pub fn launch_with(mode: Mode, command: &str, folder: Option<&str>, same_output: bool) -> Result<(HANDLE, u32)> {
    unsafe {
        let mut command = wide(command);
        let folder = folder.map(wide);
        let folder = folder.as_ref().map_or(null(), |f| f.as_ptr());
        let mut pi: PROCESS_INFORMATION = zeroed();
        let mut si: STARTUPINFOEXW = zeroed();
        if mode == Mode::AppContainer {
            si.StartupInfo.cb = size_of::<STARTUPINFOEXW>() as u32;
            // Internet, being reachable from it, and the home network.
            let mut caps = ["S-1-15-3-1", "S-1-15-3-2", "S-1-15-3-3"]
                .iter()
                .map(|s| Ok(SID_AND_ATTRIBUTES { Sid: sid(s)?, Attributes: 4 }))
                .collect::<Result<Vec<_>>>()?;
            let sc = SECURITY_CAPABILITIES {
                AppContainerSid: app_container_sid()?,
                Capabilities: caps.as_mut_ptr(),
                CapabilityCount: caps.len() as u32,
                Reserved: 0,
            };
            let mut size = 0;
            InitializeProcThreadAttributeList(null_mut(), 1, 0, &mut size);
            let mut list = vec![0u64; size.div_ceil(8)];
            si.lpAttributeList = list.as_mut_ptr().cast::<c_void>();
            check(InitializeProcThreadAttributeList(si.lpAttributeList, 1, 0, &mut size))?;
            check(UpdateProcThreadAttribute(
                si.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES as usize,
                (&raw const sc).cast(), size_of::<SECURITY_CAPABILITIES>(), null_mut(), null(),
            ))?;
            check(CreateProcessW(
                null(), command.as_mut_ptr(), null(), null(), 0, EXTENDED_STARTUPINFO_PRESENT,
                null(), folder, &si.StartupInfo, &mut pi,
            ))?;
        } else {
            si.StartupInfo.cb = size_of::<STARTUPINFOW>() as u32;
            if same_output {
                use windows_sys::Win32::Foundation::{SetHandleInformation, HANDLE_FLAG_INHERIT};
                use windows_sys::Win32::System::Console::*;
                let [i, o, e] = [STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE].map(|h| GetStdHandle(h));
                for h in [i, o, e] {
                    SetHandleInformation(h, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT);
                }
                si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
                (si.StartupInfo.hStdInput, si.StartupInfo.hStdOutput, si.StartupInfo.hStdError) = (i, o, e);
            }
            let token = token(mode)?;
            check(CreateProcessAsUserW(
                token, null(), command.as_mut_ptr(), null(), null(), same_output as i32, 0,
                null(), folder, &si.StartupInfo, &mut pi,
            ))?;
            CloseHandle(token);
        }
        CloseHandle(pi.hThread);
        Ok((pi.hProcess, pi.dwProcessId))
    }
}

/// Lets the fenced game show windows. Lasts until the person signs out.
fn open_screen() -> Result<()> {
    unsafe {
        let ok = |e: u32| if e == 0 { Ok(()) } else { Err(Error::from_raw_os_error(e as i32)) };
        for (handle, rights) in [
            (GetProcessWindowStation(), 0x2037F),
            (GetThreadDesktop(GetCurrentThreadId()), 0x201FF),
        ] {
            let (mut old, mut sd, mut new) = (null_mut(), null_mut(), null_mut());
            ok(GetSecurityInfo(
                handle, SE_WINDOW_OBJECT, DACL_SECURITY_INFORMATION,
                null_mut(), null_mut(), &mut old, null_mut(), &mut sd,
            ))?;
            let mut entry: EXPLICIT_ACCESS_W = zeroed();
            entry.grfAccessPermissions = rights;
            entry.grfAccessMode = GRANT_ACCESS;
            entry.Trustee.TrusteeForm = TRUSTEE_IS_SID;
            entry.Trustee.ptstrName = sid(GAME_SID)?.cast();
            ok(SetEntriesInAclW(1, &entry, old, &mut new))?;
            ok(SetSecurityInfo(
                handle, SE_WINDOW_OBJECT, DACL_SECURITY_INFORMATION,
                null_mut(), null_mut(), new, null(),
            ))?;
        }
        Ok(())
    }
}

#[derive(Clone, Copy, PartialEq)]
pub enum Access {
    Read,
    Change,
    /// For folders every user may change, such as Steam's own.
    NoChange,
}

/// Sets what the fenced game may do with a folder and everything in it. Needs no
/// administrator rights where the person has full control.
pub fn grant(folder: &str, access: Access) -> Result<()> {
    grant_to(folder, access, sid(GAME_SID)?)
}

/// The same for the app sandbox. Leaves a profile for it on the computer.
pub fn grant_app_container(folder: &str, access: Access) -> Result<()> {
    grant_to(folder, access, app_container_sid()?)
}

fn grant_to(folder: &str, access: Access, who: PSID) -> Result<()> {
    let ok = |e: u32| if e == 0 { Ok(()) } else { Err(Error::from_raw_os_error(e as i32)) };
    unsafe {
        let (path, mut old, mut sd) = (wide(folder), null_mut(), null_mut());
        ok(GetNamedSecurityInfoW(
            path.as_ptr(), SE_FILE_OBJECT, DACL_SECURITY_INFORMATION,
            null_mut(), null_mut(), &mut old, null_mut(), &mut sd,
        ))?;
        let mut entry: EXPLICIT_ACCESS_W = zeroed();
        (entry.grfAccessMode, entry.grfAccessPermissions) = match access {
            Access::Read => (GRANT_ACCESS, 0x1200A9),
            Access::Change => (GRANT_ACCESS, 0x1301BF),
            // Write, append, attributes, delete, permissions and owner.
            Access::NoChange => (DENY_ACCESS, 0xD0156),
        };
        entry.grfInheritance = SUB_CONTAINERS_AND_OBJECTS_INHERIT;
        entry.Trustee.TrusteeForm = TRUSTEE_IS_SID;
        entry.Trustee.ptstrName = who.cast();
        let mut new = null_mut();
        ok(SetEntriesInAclW(1, &entry, old, &mut new))?;
        ok(SetNamedSecurityInfoW(
            path.as_ptr().cast_mut(), SE_FILE_OBJECT, DACL_SECURITY_INFORMATION,
            null_mut(), null_mut(), new, null(),
        ))
    }
}

/// The exit code, or `None` if it was still running after `ms`.
pub fn wait(process: HANDLE, ms: u32) -> Option<u32> {
    unsafe {
        let mut code = 0;
        let done = WaitForSingleObject(process, ms) == 0;
        GetExitCodeProcess(process, &mut code);
        done.then_some(code)
    }
}
