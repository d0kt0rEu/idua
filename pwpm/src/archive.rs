//! Writing the .pkg.tar.zst archive.
//! Same input always gives byte-identical output: fixed order, every file
//! owned by root, every timestamp the same. No fakeroot needed.

use crate::payload::Entry;
use std::fs;
use std::io::{self, Read, Write};
use std::path::Path;
use tar::{EntryType, Header};

/// Every entry gets this timestamp (1 Jan 1970), so builds are reproducible.
const MTIME: u64 = 0;

/// A tar header that says: owned by root, fixed time, this mode and size.
fn header(kind: EntryType, mode: u32, size: u64) -> Header {
    let mut h = Header::new_gnu();
    h.set_entry_type(kind);
    h.set_mode(mode);
    h.set_size(size);
    h.set_uid(0);
    h.set_gid(0);
    h.set_mtime(MTIME);
    // set_username/set_groupname only fail on names over 32 bytes
    h.set_username("root").unwrap();
    h.set_groupname("root").unwrap();
    h
}

/// Pack .pwpm/ (pkg.def first, then the declared files) and the payload into
/// `out`. Writes to `out.part` first and renames at the end, so a crash never
/// leaves a half-written package with the real name.
pub fn write(root: &Path, meta: &[&str], entries: &[Entry], out: &Path) -> Result<(), String> {
    let part = out.with_extension("zst.part");
    let result = write_inner(root, meta, entries, &part);
    if let Err(e) = result {
        let _ = fs::remove_file(&part); // clean up; ignore if it's not there
        return Err(e);
    }
    fs::rename(&part, out).map_err(|e| format!("can't rename to {}: {e}", out.display()))
}

fn write_inner(root: &Path, meta: &[&str], entries: &[Entry], part: &Path) -> Result<(), String> {
    let file = fs::File::create(part).map_err(|e| format!("can't create {}: {e}", part.display()))?;
    // zstd level 19: slow to pack, small to download, still fast to unpack
    let zst = zstd::Encoder::new(file, 19).map_err(|e| e.to_string())?;
    let mut tar = tar::Builder::new(zst);
    let err = |e: io::Error| e.to_string();

    // 1. .pwpm/ and its files, pkg.def first
    let mut h = header(EntryType::Directory, 0o755, 0);
    tar.append_data(&mut h, ".pwpm/", io::empty()).map_err(err)?;
    for name in meta {
        let data = fs::read(root.join(".pwpm").join(name)).map_err(err)?;
        let mut h = header(EntryType::Regular, 0o644, data.len() as u64);
        tar.append_data(&mut h, format!(".pwpm/{name}"), &data[..]).map_err(err)?;
    }

    // 2. The payload, in files.tsv order
    for e in entries {
        match e.kind {
            'd' => {
                let mut h = header(EntryType::Directory, e.mode, 0);
                tar.append_data(&mut h, format!("{}/", e.path), io::empty()).map_err(err)?;
            }
            'f' => {
                let f = fs::File::open(root.join(&e.path)).map_err(err)?;
                let mut h = header(EntryType::Regular, e.mode, e.size);
                // take(): never read more than the size we wrote in the header
                tar.append_data(&mut h, &e.path, f.take(e.size)).map_err(err)?;
            }
            'l' => {
                let mut h = header(EntryType::Symlink, 0o777, 0);
                tar.append_link(&mut h, &e.path, &e.sum).map_err(err)?;
            }
            other => return Err(format!("unknown entry kind {other}")),
        }
    }

    // into_inner finishes the tar, finish() finishes zstd, flush writes it all out
    let zst = tar.into_inner().map_err(err)?;
    let mut file = zst.finish().map_err(err)?;
    file.flush().map_err(err)?;
    Ok(())
}