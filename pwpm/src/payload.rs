//! The payload: everything under usr/ in the package folder.
//! Walks it, checks every entry, and builds the file list (files.tsv).

use sha2::{Digest, Sha256};
use std::fs;
use std::io::{self, Read};
use std::os::unix::fs::PermissionsExt;
use std::path::{Component, Path, PathBuf};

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
pub fn scan(root: &Path) -> Result<Vec<Entry>, String> {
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
    walk(root, &usr, &mut entries)?;
    entries.sort_by(|a, b| a.path.cmp(&b.path));
    Ok(entries)
}

/// Visit `dir` and everything below it. Calls itself for each subfolder.
fn walk(root: &Path, dir: &Path, out: &mut Vec<Entry>) -> Result<(), String> {
    out.push(entry_for(root, dir)?);
    for item in fs::read_dir(dir).map_err(|e| e.to_string())? {
        let path = item.map_err(|e| e.to_string())?.path();
        let meta = path.symlink_metadata().map_err(|e| e.to_string())?;
        if meta.is_dir() {
            walk(root, &path, out)?;
        } else {
            out.push(entry_for(root, &path)?);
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

    if mode & 0o6000 != 0 {
        // setuid/setgid: pkg.def has no way to declare these yet, so always refuse
        return Err(format!("{rel_str} is setuid/setgid, which pkg.def doesn't declare"));
    }

    if kind.is_dir() {
        Ok(Entry { path: rel_str.to_string(), kind: 'd', mode, size: 0, sum: String::new() })
    } else if kind.is_file() {
        let sum = sha256_file(path).map_err(|e| format!("can't read {rel_str}: {e}"))?;
        Ok(Entry { path: rel_str.to_string(), kind: 'f', mode, size: meta.len(), sum })
    } else if kind.is_symlink() {
        let target = fs::read_link(path).map_err(|e| e.to_string())?;
        check_link(rel, &target)?;
        let target = target.to_str().ok_or(format!("{rel_str}: link target is not UTF-8"))?;
        if target.chars().any(|c| c.is_control()) {
            return Err(format!("{rel_str}: link target has a control character"));
        }
        Ok(Entry { path: rel_str.to_string(), kind: 'l', mode: 0o777, size: 0, sum: target.to_string() })
    } else {
        Err(format!("{rel_str} is a device file, pipe or socket, which packages may not contain"))
    }
}

/// A symlink must land inside /usr once installed.
/// Absolute targets must start with /usr/. Relative ones are followed from the
/// link's folder, step by step, and may never climb out of the package root.
fn check_link(link: &Path, target: &Path) -> Result<(), String> {
    if target.is_absolute() {
        if target.starts_with("/usr") {
            return Ok(());
        }
        return Err(format!("{} points outside /usr: {}", link.display(), target.display()));
    }
    let mut at: PathBuf = link.parent().unwrap_or(Path::new("")).to_path_buf();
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
    if at.starts_with("usr") {
        Ok(())
    } else {
        Err(format!("{} points outside /usr: {}", link.display(), target.display()))
    }
}

/// sha256 of a file, as 64 hex characters. Reads it in chunks, so big files are fine.
fn sha256_file(path: &Path) -> io::Result<String> {
    let mut file = fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buf)?; // how many bytes we got; 0 = end of file
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    let digest = hasher.finalize();
    Ok(digest.iter().map(|b| format!("{b:02x}")).collect())
}