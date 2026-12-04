// FileShare core: iroh se send/receive, Flutter ke liye simple C interface.
use std::{
    ffi::{CStr, CString},
    os::raw::c_char,
    path::PathBuf,
    sync::OnceLock,
};

use anyhow::Result;
use iroh::{endpoint::presets, protocol::Router, Endpoint};
use iroh_blobs::{store::fs::FsStore, ticket::BlobTicket, BlobsProtocol};

static RT: OnceLock<tokio::runtime::Runtime> = OnceLock::new();

fn rt() -> &'static tokio::runtime::Runtime {
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .build()
            .expect("tokio runtime")
    })
}

async fn send_inner(data_dir: &str, file: &str) -> Result<String> {
    let endpoint = Endpoint::bind(presets::N0).await?;
    let store = FsStore::load(PathBuf::from(data_dir).join("send")).await?;
    let blobs = BlobsProtocol::new(&store, None);

    let path = std::path::absolute(PathBuf::from(file))?;
    let tag = store.blobs().add_path(path).await?;
    let ticket = BlobTicket::new(endpoint.addr(), tag.hash, tag.format);

    let router = Router::builder(endpoint)
        .accept(iroh_blobs::ALPN, blobs)
        .spawn();

    // Sender ko background mein zinda rakho taaki receiver download kar sake.
    tokio::spawn(async move {
        let _keep = (router, store);
        std::future::pending::<()>().await;
    });

    Ok(ticket.to_string())
}

async fn receive_inner(data_dir: &str, ticket: &str, out: &str) -> Result<String> {
    let endpoint = Endpoint::bind(presets::N0).await?;
    let store = FsStore::load(PathBuf::from(data_dir).join("recv")).await?;
    let ticket: BlobTicket = ticket.trim().parse()?;

    let downloader = store.downloader(&endpoint);
    downloader
        .download(ticket.hash(), Some(ticket.addr().id))
        .await?;

    let out = std::path::absolute(PathBuf::from(out))?;
    store.blobs().export(ticket.hash(), out.clone()).await?;
    Ok(out.display().to_string())
}

fn to_c(s: String) -> *mut c_char {
    CString::new(s.replace('\0', "")).unwrap().into_raw()
}

unsafe fn from_c(p: *const c_char) -> String {
    CStr::from_ptr(p).to_string_lossy().into_owned()
}

fn wrap(r: Result<String>) -> *mut c_char {
    match r {
        Ok(v) => to_c(format!("OK:{v}")),
        Err(e) => to_c(format!("ERR:{e:#}")),
    }
}

/// Returns "OK:<ticket>" ya "ERR:<message>"
#[no_mangle]
pub unsafe extern "C" fn fs_send(data_dir: *const c_char, file: *const c_char) -> *mut c_char {
    let (d, f) = (from_c(data_dir), from_c(file));
    wrap(rt().block_on(send_inner(&d, &f)))
}

/// Returns "OK:<saved path>" ya "ERR:<message>"
#[no_mangle]
pub unsafe extern "C" fn fs_receive(
    data_dir: *const c_char,
    ticket: *const c_char,
    out: *const c_char,
) -> *mut c_char {
    let (d, t, o) = (from_c(data_dir), from_c(ticket), from_c(out));
    wrap(rt().block_on(receive_inner(&d, &t, &o)))
}

#[no_mangle]
pub unsafe extern "C" fn fs_free(p: *mut c_char) {
    if !p.is_null() {
        drop(CString::from_raw(p));
    }
}
