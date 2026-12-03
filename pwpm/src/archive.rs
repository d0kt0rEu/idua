//! Writing the .pkg.tar.zst archive.
//! Same input always gives byte-identical output: fixed order, every file
//! owned by root, every timestamp the same. No fakeroot needed.

use crate::payload::Entry;
use crate::ui::{Phase, Ui, Work};
use std::sync::atomic::{AtomicU64, Ordering};
use std::thread;
use std::time::Duration;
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

/// zstd compresses in jobs of this size, one job per thread. A fixed size keeps
/// the output identical on every machine, and small jobs keep the map moving:
/// with big ones zstd swallows tens of MB, then goes quiet for seconds.
const JOB_SIZE: u32 = 4 << 20; // 4 MiB

/// Pack .pwpm/ (pkg.def first, then the declared files) and the payload into
/// `out`. Writes to `out.part` first and renames at the end, so a crash never
/// leaves a half-written package with the real name.
///
/// The packing runs on a second thread; this one redraws the map every 40 ms,
/// so the spinner keeps going even while zstd is busy.
pub fn write(
    root: &Path,
    meta: &[&str],
    entries: &[Entry],
    out: &Path,
    level: i32,
    ui: &mut Ui,
    work: &mut Work,
) -> Result<(), String> {
    let part = out.with_extension("zst.part");
    let packed = AtomicU64::new(0);
    let current = std::sync::Mutex::new(String::new());

    let result = thread::scope(|s| {
        let packer = s.spawn(|| write_inner(root, meta, entries, &part, &packed, &current, level));
        while !packer.is_finished() {
            work.packed = packed.load(Ordering::Relaxed);
            let item = current.lock().unwrap().clone();
            ui.work(Phase::Packing, &item, work);
            thread::sleep(Duration::from_millis(40));
        }
        packer.join().unwrap_or_else(|_| Err("the packing thread crashed".to_string()))
    });
    work.packed = work.total;

    if let Err(e) = result {
        let _ = fs::remove_file(&part); // clean up; ignore if it's not there
        return Err(e);
    }
    fs::rename(&part, out).map_err(|e| format!("can't rename to {}: {e}", out.display()))
}

/// A reader that counts the bytes passing through it. tar reads each file
/// through one of these; the drawing thread reads the count.
struct Counting<'a, R> {
    inner: R,
    packed: &'a AtomicU64,
}

impl<R: Read> Read for Counting<'_, R> {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let n = self.inner.read(buf)?;
        self.packed.fetch_add(n as u64, Ordering::Relaxed);
        Ok(n)
    }
}

fn write_inner(
    root: &Path,
    meta: &[&str],
    entries: &[Entry],
    part: &Path,
    packed: &AtomicU64,
    current: &std::sync::Mutex<String>,
    level: i32,
) -> Result<(), String> {
    let file = fs::File::create(part).map_err(|e| format!("can't create {}: {e}", part.display()))?;
    // The level comes from main: fast for local packages, 19 for the repo.
    // Unpacking is fast either way.
    let mut zst = zstd::Encoder::new(file, level).map_err(|e| e.to_string())?;
    // Compress on several cores. zstd's multithreaded output doesn't depend on
    // how many threads there are, so packages stay byte-identical across machines.
    let threads = crate::workers() as u32;
    zst.multithread(threads).map_err(|e| e.to_string())?;
    zst.set_parameter(zstd::stream::raw::CParameter::JobSize(JOB_SIZE)).map_err(|e| e.to_string())?;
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

    // 2. The payload, in files.tsv order. `work.packed` counts file bytes.
    for e in entries {
        match e.kind {
            'd' => {
                let mut h = header(EntryType::Directory, e.mode, 0);
                tar.append_data(&mut h, format!("{}/", e.path), io::empty()).map_err(err)?;
            }
            'f' => {
                let f = fs::File::open(root.join(&e.path)).map_err(err)?;
                let mut h = header(EntryType::Regular, e.mode, e.size);
                *current.lock().unwrap() = e.path.clone();
                // take(): never read more than the size we wrote in the header
                let reader = Counting { inner: f.take(e.size), packed };
                tar.append_data(&mut h, &e.path, reader).map_err(err)?;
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
