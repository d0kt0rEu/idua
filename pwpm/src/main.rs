use serde::Deserialize;
use std::{env, fs, process};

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

fn main(){
    let args: Vec<String> = env::args().collect();
    if args.len() != 3 || args[1] != "-b"{
        eprintln!("usage: pwpm -b <dir>/pkg.def");
        process::exit(2);
    }

    let path = &args[2];

    let text = match fs::read_to_string(path) {
        Ok(t) => t,
        Err(e) => {
            eprintln!("error, can't read {path}: {e}");
            process::exit(1);
        }
    };

    let def: PkgDef = match toml::from_str(&text) {
        Ok(d) => d,
        Err(e) => {
            eprintln!("error: {path} is not a valid pkg.def:\n{e}");
            process::exit(1);
        },
    };

    if def.format != 1 {
        eprintln!("error: pkg.def format {} is not one this pwpm knows (1)", def.format);
        process::exit(1);
    }

    println!("{def:#?}");
}