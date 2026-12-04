use std::ffi::{CStr, CString};
use std::fs::{self, File};
use std::io::{BufReader, Read, Write};
use std::os::raw::c_char;
use std::path::Path;

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("").unwrap())
        .into_raw()
}

#[no_mangle]
pub extern "C" fn jack_transfer_version() -> *mut c_char {
    to_c_string("Jack Transfer Core v0.2.0 (Rust FFI)".to_string())
}

#[no_mangle]
pub extern "C" fn jack_transfer_free_string(ptr: *mut c_char) {
    if ptr.is_null() {
        return;
    }
    unsafe {
        let _ = CString::from_raw(ptr);
    }
}

#[no_mangle]
pub extern "C" fn jack_transfer_format_size(bytes: u64) -> *mut c_char {
    let formatted = if bytes >= 1_073_741_824 {
        format!("{:.2} GB", bytes as f64 / 1_073_741_824.0)
    } else if bytes >= 1_048_576 {
        format!("{:.2} MB", bytes as f64 / 1_048_576.0)
    } else if bytes >= 1024 {
        format!("{:.2} KB", bytes as f64 / 1024.0)
    } else {
        format!("{} B", bytes)
    };
    to_c_string(formatted)
}

#[no_mangle]
pub extern "C" fn jack_transfer_fnv1a_file(file_path_ptr: *const c_char) -> *mut c_char {
    if file_path_ptr.is_null() {
        return to_c_string("ERR:null_path".to_string());
    }
    let path_str = unsafe { CStr::from_ptr(file_path_ptr).to_string_lossy().into_owned() };
    let file = match File::open(&path_str) {
        Ok(f) => f,
        Err(e) => return to_c_string(format!("ERR:open:{}", e)),
    };

    let mut reader = BufReader::with_capacity(65536, file);
    let mut buf = [0u8; 65536];
    let mut hash: u64 = 0xcbf29ce484222325;
    const PRIME: u64 = 0x100000001b3;

    loop {
        match reader.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                for &b in &buf[..n] {
                    hash ^= b as u64;
                    hash = hash.wrapping_mul(PRIME);
                }
            }
            Err(e) => return to_c_string(format!("ERR:read:{}", e)),
        }
    }

    to_c_string(format!("{:016x}", hash))
}

#[no_mangle]
pub extern "C" fn jack_transfer_copy_file(
    src_ptr: *const c_char,
    dst_ptr: *const c_char,
) -> *mut c_char {
    if src_ptr.is_null() || dst_ptr.is_null() {
        return to_c_string("ERR:null_arg".to_string());
    }
    let src_str = unsafe { CStr::from_ptr(src_ptr).to_string_lossy().into_owned() };
    let dst_str = unsafe { CStr::from_ptr(dst_ptr).to_string_lossy().into_owned() };

    let src_path = Path::new(&src_str);
    let dst_path = Path::new(&dst_str);

    if let Some(parent) = dst_path.parent() {
        if !parent.as_os_str().is_empty() {
            if let Err(e) = fs::create_dir_all(parent) {
                return to_c_string(format!("ERR:mkdir:{}", e));
            }
        }
    }

    let mut reader = match File::open(src_path) {
        Ok(f) => BufReader::with_capacity(131072, f),
        Err(e) => return to_c_string(format!("ERR:open_src:{}", e)),
    };

    let mut writer = match File::create(dst_path) {
        Ok(f) => f,
        Err(e) => return to_c_string(format!("ERR:open_dst:{}", e)),
    };

    let mut buf = [0u8; 131072];
    let mut total: u64 = 0;
    loop {
        match reader.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                if let Err(e) = writer.write_all(&buf[..n]) {
                    return to_c_string(format!("ERR:write:{}", e));
                }
                total += n as u64;
            }
            Err(e) => return to_c_string(format!("ERR:read:{}", e)),
        }
    }

    if let Err(e) = writer.flush() {
        return to_c_string(format!("ERR:flush:{}", e));
    }

    to_c_string(format!("OK:{}", total))
}
