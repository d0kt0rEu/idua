mod payload;
mod archive;

use serde::Deserialize;
use std::{env, fs, path::Path, process};
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct PkgDef {
    format: u32,
    package: Package,
    #[serde(default)]
    depends: Depends,
    meta: Meta,
    #[serde(default)]
    install: Install,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Package {
    name: String,
    version: String,
    release: u32,
    arch: String,
    system: bool,
    license: String,
}

#[derive(Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
struct Depends {
    #[serde(default)]
    runtime: Vec<String>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Meta {
    files: String,
    triggers: Option<String>,
}

#[derive(Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
struct Install {
    #[serde(default)]
    config: Vec<String>,
}

/// Package names: lowercase a-z or 0-9 first, then also + . _ -
fn valid_pkg_name(name: &str) -> bool {
    let mut chars = name.chars();
    match chars.next() {
        Some(c) if c.is_ascii_lowercase() || c.is_ascii_digit() => {}
        _ => return false,
    }
    chars.all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || "+._-".contains(c))
}

/// Metadata file names: only A-Z a-z 0-9 . _ + -, and never "." or ".."
/// No '/' is allowed, so a name can't point outside .pwpm/
fn valid_meta_name(name: &str) -> bool {
    !name.is_empty()
        && name != "."
        && name != ".."
        && name.chars().all(|c| c.is_ascii_alphanumeric() || "._+-".contains(c))
}

/// .pwpm/ must hold pkg.def plus exactly the files pkg.def declares.
/// While packing (-b), the file list may be missing: -b generates it.
fn check_meta_dir(meta_dir: &Path, def: &PkgDef) -> Result<(), String> {
    // 1. Collect the names pkg.def declares, checking each one.
    let mut declared = vec![def.meta.files.as_str()];
    if let Some(t) = &def.meta.triggers {
        declared.push(t.as_str());
    }
    for name in &declared {
        if !valid_meta_name(name) {
            return Err(format!("[meta] name {name:?} has characters that aren't allowed"));
        }
        if *name == "pkg.def" {
            return Err("[meta] can't declare pkg.def itself".to_string());
        }
    }

    // 2. Everything in .pwpm/ must be pkg.def or declared, and a plain file.
    let entries = fs::read_dir(meta_dir).map_err(|e| format!("can't read {}: {e}", meta_dir.display()))?;
    for entry in entries {
        let entry = entry.map_err(|e| e.to_string())?;
        let name = entry.file_name().to_string_lossy().into_owned();
        // symlink_metadata looks at the entry itself, not where a symlink points
        let kind = entry.path().symlink_metadata().map_err(|e| e.to_string())?.file_type();
        if !kind.is_file() {
            return Err(format!(".pwpm/{name} is not a plain file"));
        }
        if name != "pkg.def" && !declared.contains(&name.as_str()) {
            return Err(format!(".pwpm/{name} is not declared in pkg.def [meta]"));
        }
    }

    // 3. Every declared file must exist (except the file list, which -b writes).
    for name in &declared {
        if *name == def.meta.files {
            continue;
        }
        if !meta_dir.join(name).is_file() {
            return Err(format!("pkg.def declares {name} but .pwpm/{name} is missing"));
        }
    }
    Ok(())
}

/// Write the file list, or, if it's already there, check it still matches.
fn write_or_verify(list_path: &Path, tsv: &str) -> Result<String, String> {
    if !list_path.exists() {
        fs::write(list_path, tsv).map_err(|e| format!("can't write {}: {e}", list_path.display()))?;
        return Ok(format!("wrote {}", list_path.display()));
    }
    let old = fs::read_to_string(list_path).map_err(|e| e.to_string())?;
    if old == tsv {
        return Ok(format!("{} matches the payload", list_path.display()));
    }
    // Show the first line that differs, so it's clear what changed.
    let mut old_lines = old.lines();
    let mut new_lines = tsv.lines();
    loop {
        match (old_lines.next(), new_lines.next()) {
            (Some(a), Some(b)) if a == b => continue,
            (a, b) => {
                return Err(format!(
                    "{} doesn't match the payload\n  list says: {}\n  folder has: {}\n(delete it to regenerate)",
                    list_path.display(),
                    a.unwrap_or("(nothing)"),
                    b.unwrap_or("(nothing)")
                ))
            }
        }
    }
}

fn main() {
    // pwpm -b <dir>/.pwpm/pkg.def
    let args: Vec<String> = env::args().collect();
    if args.len() != 3 || args[1] != "-b" {
        eprintln!("usage: pwpm -b <dir>/.pwpm/pkg.def");
        process::exit(2);
    }
    let path = Path::new(&args[2]);

    // pkg.def must sit in a folder called .pwpm
    let meta_dir = match path.parent() {
        Some(d) if d.file_name().is_some_and(|n| n == ".pwpm") => d,
        _ => {
            eprintln!("error: pkg.def must be inside a .pwpm/ folder");
            process::exit(1);
        }
    };

    let text = match fs::read_to_string(path) {
        Ok(t) => t,
        Err(e) => {
            eprintln!("error: can't read {}: {e}", path.display());
            process::exit(1);
        }
    };

    let def: PkgDef = match toml::from_str(&text) {
        Ok(d) => d,
        Err(e) => {
            eprintln!("error: {} is not a valid pkg.def:\n{e}", path.display());
            process::exit(1);
        }
    };

    if def.format != 1 {
        eprintln!("error: pkg.def format {} is not one this pwpm knows (1)", def.format);
        process::exit(1);
    }

    if !valid_pkg_name(&def.package.name) {
        eprintln!("error: package name {:?} must be lowercase a-z 0-9, then + . _ -", def.package.name);
        process::exit(1);
    }

    if let Err(e) = check_meta_dir(meta_dir, &def) {
        eprintln!("error: {e}");
        process::exit(1);
    }

    // The package root is the folder that holds .pwpm/
    let root = match meta_dir.parent() {
        Some(p) if !p.as_os_str().is_empty() => p,
        _ => Path::new("."),
    };
    let entries = match payload::scan(root) {
        Ok(e) => e,
        Err(e) => {
            eprintln!("error: {e}");
            process::exit(1);
        }
    };
    let tsv: String = entries.iter().map(|e| e.to_tsv() + "\n").collect();

    match write_or_verify(&meta_dir.join(&def.meta.files), &tsv) {
        Ok(msg) => println!("{msg}"),
        Err(e) => {
            eprintln!("error: {e}");
            process::exit(1);
        }
    }

    // .pwpm/ files in a fixed order: pkg.def, then the declared ones sorted
    let mut meta = vec![def.meta.files.as_str()];
    if let Some(t) = &def.meta.triggers {
        meta.push(t.as_str());
    }
    meta.sort();
    meta.insert(0, "pkg.def");

    let p = &def.package;
    let out = format!("{}-{}-{}-{}.pkg.tar.zst", p.name, p.version, p.release, p.arch);
    if let Err(e) = archive::write(root, &meta, &entries, Path::new(&out)) {
        eprintln!("error: {e}");
        process::exit(1);
    }
    let size = fs::metadata(&out).map(|m| m.len()).unwrap_or(0);
    println!("packed {out} ({} entries, {size} bytes)", entries.len());
}