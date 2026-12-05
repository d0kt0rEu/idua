//! The payload: everything under usr/ in the package folder.
//! Walks it, checks every entry, and builds the file list (files.tsv).

use crate::ui::{self, Phase, Ui, Work};
use sha2::{Digest, Sha256};
use std::fs;
use std::io::{self, Read};
use std::os::unix::fs::PermissionsExt;
use std::path::{Component, Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::Mutex;
use std::thread;
use std::time::Duration;

/// One line of files.tsv.
pub struct Entry {
    pub path: String, // relative to the package root, e.g. "usr/bin/hello"
    pub kind: char,   // 'f' file, 'd' directory, 'l' symlink
    pub mode: u32,    // permission bits, e.g. 0o755
    pub size: u64,    // bytes, files only
    pub sum: String,  // sha256 for files, link target for symlinks
}

impl Entry {
    /// path, type, mode, size, sha256-or-target, separated by tabs.
    /// Tabs and newlines are banned in paths, so this can't be ambiguous.
    pub fn to_tsv(&self) -> String {
        let size = if self.kind == 'f' { self.size.to_string() } else { "-".to_string() };
        let sum = if self.kind == 'd' { "-" } else { &self.sum };
        format!("{}\t{}\t{:04o}\t{}\t{}", self.path, self.kind, self.mode, size, sum)
    }
}

/// Walk root/usr and return every entry, sorted by path.
pub fn scan(root: &Path, ui: &mut Ui) -> Result<Vec<Entry>, String> {
    // Only .pwpm/ and usr/ may sit at the top of a package.
    for item in fs::read_dir(root).map_err(|e| e.to_string())? {
        let name = item.map_err(|e| e.to_string())?.file_name();
        if name != ".pwpm" && name != "usr" {
            return Err(format!("{} is not allowed at the top of a package (only .pwpm/ and usr/)",
                name.to_string_lossy()));
        }
    }
    let usr = root.join("usr");
    if !usr.symlink_metadata().map(|m| m.is_dir()).unwrap_or(false) {
        return Err("the package has no usr/ folder".to_string());
    }

    let mut entries = Vec::new();
    let mut bytes = 0;
    walk(root, &usr, &mut entries, &mut bytes, ui)?;
    entries.sort_by(|a, b| a.path.cmp(&b.path));
    Ok(entries)
}

/// Visit `dir` and everything below it. Calls itself for each subfolder.
/// `bytes` keeps a running total of file sizes, for the progress line.
/// This only looks at metadata, so it's quick even for big packages.
fn walk(root: &Path, dir: &Path, out: &mut Vec<Entry>, bytes: &mut u64, ui: &mut Ui) -> Result<(), String> {
    out.push(entry_for(root, dir)?);
    for item in fs::read_dir(dir).map_err(|e| e.to_string())? {
        let path = item.map_err(|e| e.to_string())?.path();
        let meta = path.symlink_metadata().map_err(|e| e.to_string())?;
        if meta.is_dir() {
            walk(root, &path, out, bytes, ui)?;
        } else {
            let entry = entry_for(root, &path)?;
            *bytes += entry.size;
            out.push(entry);
            ui.spin("scanning payload", &format!("{} entries · {}", out.len(), ui::size(*bytes)));
        }
    }
    Ok(())
}

/// Check one path and turn it into an Entry.
fn entry_for(root: &Path, path: &Path) -> Result<Entry, String> {
    let rel = path.strip_prefix(root).map_err(|e| e.to_string())?;
    let rel_str = rel
        .to_str()
        .ok_or_else(|| format!("{} is not valid UTF-8", rel.display()))?;
    if rel_str.chars().any(|c| c.is_control()) {
        // is_control covers tabs, newlines and other invisible characters
        return Err(format!("{rel_str:?} has a tab, newline or control character"));
    }

    let meta = path.symlink_metadata().map_err(|e| e.to_string())?;
    let mode = meta.permissions().mode() & 0o7777;
    let kind = meta.file_type();

    // setuid/setgid are allowed only where pkg.def declares them: check_setuid().

    if kind.is_dir() {
        Ok(Entry { path: rel_str.to_string(), kind: 'd', mode, size: 0, sum: String::new() })
    } else if kind.is_file() {
        // The sha256 is filled in later by hash_all, so the map knows the total first.
        Ok(Entry { path: rel_str.to_string(), kind: 'f', mode, size: meta.len(), sum: String::new() })
    } else if kind.is_symlink() {
        let target = fs::read_link(path).map_err(|e| e.to_string())?;
        check_link(rel, &target)?;
        let target = target.to_str().ok_or(format!("{rel_str}: link target is not UTF-8"))?;
        if target.chars().any(|c| c.is_control()) {
            return Err(format!("{rel_str}: link target has a control character"));
        }
        Ok(Entry { path: rel_str.to_string(), kind: 'l', mode: 0o777, size: 0, sum: normal_link(target) })
    } else {
        Err(format!("{rel_str} is a device file, pipe or socket, which packages may not contain"))
    }
}

/// Where a symlink may point once installed: /usr, or the places the system
/// keeps its config and state (systemd links /usr/lib/environment.d/ to
/// /etc/environment, and masks units with /dev/null). Never /home, /tmp, /mnt...
/// The target gives no way to write there: pwpm never follows links.
const LINK_ROOTS: [&str; 5] = ["usr", "etc", "var", "run", "dev"];

/// Targets are resolved step by step: relative ones from the link's folder,
/// absolute ones from /. Climbing above / is refused either way.
fn check_link(link: &Path, target: &Path) -> Result<(), String> {
    let mut at = if target.is_absolute() {
        PathBuf::new()
    } else {
        link.parent().unwrap_or(Path::new("")).to_path_buf()
    };
    for part in target.components() {
        match part {
            Component::ParentDir => {
                if !at.pop() {
                    return Err(format!("{} climbs out of the system: {}", link.display(), target.display()));
                }
            }
            Component::Normal(p) => at.push(p),
            _ => {}
        }
    }
    match at.components().next() {
        Some(Component::Normal(top)) if LINK_ROOTS.iter().any(|r| top == *r) => Ok(()),
        _ => Err(format!(
            "{} points outside /usr, /etc, /var, /run and /dev: {}",
            link.display(),
            target.display()
        )),
    }
}

/// setuid/setgid programs run with their owner's rights (root), so a package
/// may only have them where pkg.def says so: [install] setuid = ["usr/bin/su"].
/// Only plain files can be listed, and every listed path must be in the package.
pub fn check_setuid(entries: &[Entry], declared: &[String]) -> Result<(), String> {
    for e in entries {
        if e.mode & 0o6000 != 0 && !(e.kind == 'f' && declared.contains(&e.path)) {
            return Err(format!("{} is setuid/setgid, but pkg.def [install] setuid doesn't list it", e.path));
        }
    }
    for d in declared {
        if !entries.iter().any(|e| e.kind == 'f' && &e.path == d) {
            return Err(format!("[install] setuid lists {d}, which isn't a file in the package"));
        }
    }
    Ok(())
}

/// Fill in the sha256 of every file, several files at once (see `workers`). The threads only count bytes; this thread draws the map from
/// those counts every 40 ms until every file is done.
pub fn hash_all(root: &Path, entries: &mut [Entry], ui: &mut Ui, work: &mut Work) -> Result<(), String> {
    // Which entries need hashing (files only), in files.tsv order.
    let jobs: Vec<usize> = (0..entries.len()).filter(|&i| entries[i].kind == 'f').collect();
    let threads = crate::workers().min(jobs.len().max(1));
    work.jobs = threads;

    // Shared between threads. Atomics can be updated from many threads at
    // once without a lock; the Mutexes hold the results and the error.
    let next = AtomicUsize::new(0); // the next job to hand out
    let finished = AtomicUsize::new(0);
    let progress: Vec<AtomicU64> = entries.iter().map(|_| AtomicU64::new(0)).collect();
    let sums: Mutex<Vec<(usize, String)>> = Mutex::new(Vec::new());
    let failed: Mutex<Option<String>> = Mutex::new(None);
    let latest: Mutex<String> = Mutex::new(String::new()); // newest file started, for the header
    let stop = AtomicBool::new(false);
    let entries_ro: &[Entry] = entries;

    thread::scope(|s| {
        for _ in 0..threads {
            s.spawn(|| loop {
                let k = next.fetch_add(1, Ordering::Relaxed);
                if k >= jobs.len() || stop.load(Ordering::Relaxed) {
                    break;
                }
                let e = &entries_ro[jobs[k]];
                *latest.lock().unwrap() = e.path.clone();
                let mut read = 0;
                let result = sha256_file(&root.join(&e.path), |n| {
                    read += n;
                    progress[jobs[k]].store(read, Ordering::Relaxed);
                });
                match result {
                    Ok(_) if read != e.size => {
                        *failed.lock().unwrap() = Some(format!("{} changed size while pwpm was reading it", e.path));
                        stop.store(true, Ordering::Relaxed);
                    }
                    Ok(sum) => sums.lock().unwrap().push((jobs[k], sum)),
                    Err(err) => {
                        *failed.lock().unwrap() = Some(format!("can't read {}: {err}", e.path));
                        stop.store(true, Ordering::Relaxed);
                    }
                }
                finished.fetch_add(1, Ordering::Relaxed);
            });
        }

        // This thread: draw while the others work.
        while finished.load(Ordering::Relaxed) < jobs.len() && !stop.load(Ordering::Relaxed) {
            for (i, p) in progress.iter().enumerate() {
                work.hashed[i] = p.load(Ordering::Relaxed);
            }
            let item = latest.lock().unwrap().clone();
            ui.work(Phase::Hashing, &item, work);
            thread::sleep(Duration::from_millis(40));
        }
    });

    if let Some(err) = failed.into_inner().unwrap() {
        return Err(err);
    }
    for (i, sum) in sums.into_inner().unwrap() {
        entries[i].sum = sum;
        work.hashed[i] = entries[i].size;
    }
    Ok(())
}

/// sha256 of a file, as 64 hex characters. Reads it in chunks, so big files are
/// fine, and calls `progress` with the size of each chunk.
pub fn sha256_file(path: &Path, mut progress: impl FnMut(u64)) -> io::Result<String> {
    let mut file = fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buf)?; // how many bytes we got; 0 = end of file
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        progress(n as u64);
    }
    let digest = hasher.finalize();
    Ok(digest.iter().map(|b| format!("{b:02x}")).collect())
}

#[cfg(test)]
mod link_tests {
    use super::check_link;
    use std::path::Path;
    fn ok(l: &str, t: &str) -> bool { check_link(Path::new(l), Path::new(t)).is_ok() }
    #[test]
    fn links() {
        assert!(ok("usr/lib/environment.d/99-environment.conf", "../../../etc/environment"));
        assert!(ok("usr/lib/systemd/system/x.service", "/dev/null"));
        assert!(ok("usr/bin/sh", "bash"));
        assert!(ok("usr/lib/libz.so", "/usr/lib/libz.so.1"));
        assert!(!ok("usr/bin/x", "/home/me/x"));
        assert!(!ok("usr/bin/x", "/usr/../home/x"));
        assert!(!ok("usr/bin/x", "../../../../etc/passwd"));
        assert!(!ok("usr/bin/x", "../../tmp/x"));
        assert!(!ok("usr/bin/x", "/"));
    }
}

/// A link target as the archive stores it: tar keeps a target as its path
/// components, so "../doc//x" comes back as "../doc/x" and "a/./b" as "a/b".
/// Recording that form makes the list match what an install unpacks (lynx's
/// docs have such links).
fn normal_link(target: &str) -> String {
    let mut out = String::new();
    for c in Path::new(target).components() {
        match c {
            Component::RootDir => out.push('/'),
            other => {
                if !out.is_empty() && !out.ends_with('/') {
                    out.push('/');
                }
                out.push_str(&other.as_os_str().to_string_lossy());
            }
        }
    }
    out
}

#[cfg(test)]
mod normal_link_tests {
    use super::normal_link;
    #[test]
    fn normal_links() {
        assert_eq!(normal_link("../lynx_doc//COPYHEADER"), "../lynx_doc/COPYHEADER");
        assert_eq!(normal_link("a/./b"), "a/b");
        assert_eq!(normal_link("/usr/lib/x"), "/usr/lib/x");
        assert_eq!(normal_link("./x"), "./x");
        assert_eq!(normal_link("libfoo.so.1"), "libfoo.so.1");
    }
}

