#!/usr/bin/env python3
"""blfs2recipe: draft Idua recipes from the BLFS book's own source.

    tools/blfs2recipe.py --blfs ~/blfs --out recipes  wanted.txt
    tools/blfs2recipe.py --blfs ~/blfs --list xorg     (search page ids)

The BLFS book is DocBook XML (git: github.com/lfs-book/blfs, tag r13.1).
For each wanted page id, and every Required or Recommended dependency it
leads to (recursively), this writes recipes/<name>/recipe.toml and build.sh:
  - version, download URLs and MD5 sums, patches and extra downloads
  - [depends] runtime: the page's Required and Recommended packages that
    aren't in the LFS base (base-devel)
  - build(): the page's commands run as the normal user (tests left out)
  - package(): its commands run as root, rewritten to install into $pkgdir:
    DESTDIR for make, ninja, meson and cmake, --root for pip, $pkgdir before
    absolute paths for install, cp, mv, ln, mkdir, rm, chmod, chown, sed -i
  - post_install(): cache updates (icons, schemas, MIME, desktop files,
    fonts) and the users and groups the page creates
  - [options] heavy = true when the book's build time, scaled to GitHub's 4
    cores, is too long for one GitHub run
Pages it can't convert cleanly get a "# TODO:" line where a person has to
look. A recipe that already exists is left alone (it may have been edited),
unless --force.

A draft is a draft: ppr-build.sh builds it in a clean system, and catches a
missing dependency (the build fails) and an install that ignored DESTDIR.
"""
import argparse
import os
import re
import shlex
import sys
import xml.etree.ElementTree as ET

# name|SPDX expression, one per line (tools/licenses.txt)
LICENSES = {}
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "licenses.txt")) as _f:
    for _l in _f:
        if _l.strip() and not _l.startswith("#"):
            _n, _, _e = _l.rstrip("\n").partition("|")
            LICENSES[_n] = _e

BLFS_VERSION = "13.1"
BOOK_URL = "https://www.linuxfromscratch.org/blfs/view/{v}-systemd/"

# In the LFS base (base-devel): never a dependency, never generated.
# BLFS page id -> our package name, for the ones named differently.
BASE = set("""
acl attr autoconf automake bash bc binutils bison bzip2 coreutils dbus dejagnu diffutils
e2fsprogs expat expect file findutils flex flit-core gawk gcc gdbm gettext glibc gmp gperf grep
groff gzip iana-etc inetutils iproute2 jinja2 kbd kmod less libcap libelf libffi libpipeline
libtool libxcrypt lz4 m4 make man-db man-pages markupsafe meson mpc mpdecimal mpfr ncurses ninja
openssl packaging patch pcre2 perl pkgconf procps-ng psmisc python readline sed setuptools
shadow sqlite systemd tar tcl texinfo tzdata util-linux vim wheel xz zlib zstd
make-ca curl nghttp2 libpsl libtasn1 p11-kit idua-base pwpm
""".split())
RENAME = {"python3": "python", "python311": None, "Python": "python", "systemd-units": None,
          "x7driver": None, "xorg7": None, "sqlite": "sqlite", "libxml2": "libxml2",
          "linux-pam": "linux-pam", "pkgconf": "pkgconf", "elfutils": "libelf",
          "gcc": "gcc", "shadow": "shadow", "dbus": "dbus", "sudo": "sudo", "openssh": "openssh",
          "iwd": "iwd", "git": "git", "cmake": "cmake", "nasm": "nasm", "efibootmgr": "efibootmgr",
          "efivar": "efivar", "popt": "popt", "libtasn1": "libtasn1", "p11-kit": "p11-kit"}
# Pages that are only book structure, or need a person (xorg's lists, Java)
SKIP = {"x7driver", "xorg7", "systemd-units", "python311", "java", "openjdk", "ojdk-conf",
        "apache-ant", "dummy-java", "gitserver", "svnserver", "perl-alternatives", "xorg-env",
        "postlfs-config-profile", "tex-path", "kf6-intro", "kf6-frameworks", "plasma-build",
        "x-window-system", "xorg7-legacy"}
# Pages that are lists of packages built in one loop (Xorg's libraries...):
# each package in the list becomes a recipe of its own
LIST_PAGES = {"xorg7-lib", "xcb-utilities", "xorg7-app", "xorg7-font"}
# The paragraph before an optional command
OPTIONAL_RE = re.compile(r"\b(if you (have|want|wish|need|would|installed|built|plan|prefer|are)|if desired|"
                         r"optional(ly)?|to (test|check|run the test)|test the results|check the results|"
                         r"test suite|api documentation|build the documentation|if (doxygen|sphinx|gtk-doc|texlive))\b",
                         re.I)
# A build longer than this, in BLFS's SBU scaled to 4 cores (GitHub's
# runners), goes to your PC: about 1.5 hours there
HEAVY_SBU = 40

CACHE_CMDS = {
    "gtk-update-icon-cache": "gtk-update-icon-cache -qtf /usr/share/icons/hicolor || true",
    "glib-compile-schemas": "glib-compile-schemas /usr/share/glib-2.0/schemas || true",
    "update-desktop-database": "update-desktop-database -q || true",
    "update-mime-database": "update-mime-database /usr/share/mime || true",
    "fc-cache": "fc-cache -s || true",
    "gdk-pixbuf-query-loaders": "gdk-pixbuf-query-loaders --update-cache || true",
    "gio-querymodules": "gio-querymodules /usr/lib/gio/modules || true",
    "gtk-query-immodules-3.0": "gtk-query-immodules-3.0 --update-cache || true",
}
DROP_CMDS = {"ldconfig", "systemctl", "udevadm", "rc-update"}
PATH_CMDS = {"install", "cp", "mv", "ln", "mkdir", "rm", "rmdir", "chmod", "chown", "chgrp",
             "touch", "sed", "tar", "cat", "tee", "find", "unzip", "gzip", "bunzip2", "rsync"}
ROOTS = ("/usr", "/etc", "/var", "/opt", "/lib", "/bin", "/sbin", "/srv")
# Folders that are always folders: "install x /usr/bin" means into it
KNOWN_DIRS = {"/usr/bin", "/usr/sbin", "/usr/lib", "/usr/libexec", "/usr/include", "/usr/share",
              "/usr/share/applications", "/usr/share/pixmaps", "/usr/share/man", "/etc",
              "/usr/share/licenses", "/usr/lib/pkgconfig", "/usr/share/pkgconfig"} | \
             {f"/usr/share/man/man{n}" for n in range(1, 9)}
# Builds that download their own dependencies (locked: Cargo.lock, go.sum)
NETWORK_RE = re.compile(r"\bcargo (build|install|fetch|vendor)|\./x\.py|\bx\.py |\bnpm (ci|install)|"
                        r"\bgo (build|mod)|meson subprojects download|\bgit clone|\bcurl |\bwget ")


# ---------- download places ----------
PATCHES_SVN = "https://www.linuxfromscratch.org/patches/blfs/svn/"
CONGLOMERATION = "https://ftp2.osuosl.org/pub/blfs/conglomeration/"


def source_lines(url, md5, name):
    """[[source]] lines: the book's development (svn) patch folder becomes the
    release's, and every download gets mirrors (svn for a patch, the BLFS
    source mirror for the rest): a site can be down or block build servers."""
    mirrors = []
    if url.startswith(PATCHES_SVN):
        mirrors = [url]
        url = url.replace("/blfs/svn/", f"/blfs/{BLFS_VERSION}/", 1)
    elif "linuxfromscratch.org/patches" not in url:
        fname = url.rsplit("/", 1)[1]
        m = re.match(r"^(.+?)[-_]?v?\d", fname)
        for c in ([m.group(1)] if m else []) + [name]:
            u = CONGLOMERATION + c + "/" + fname
            if u not in mirrors:
                mirrors.append(u)
    out = ["[[source]]", f'url = "{url}"']
    if mirrors:
        out.append("mirrors = [" + ", ".join(f'"{u}"' for u in mirrors) + "]")
    if md5:
        out.append(f'md5 = "{md5}"')
    return out + [""]


# ---------- entities ----------

ENTITY_RE = re.compile(r'<!ENTITY\s+(?!%)(\S+)\s+"([^"]*)"\s*>', re.S)


def read_entities(text, into):
    # a page keeps old URLs commented out above the current ones: not those
    text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
    for name, value in ENTITY_RE.findall(text):
        into.setdefault(name, value)


def expand(text, ents, depth=0):
    if depth > 20:
        return text

    def sub(m):
        name = m.group(1)
        if name in ("amp", "lt", "gt", "quot", "apos") or name.startswith("#"):
            return m.group(0)
        return expand(ents.get(name, ""), ents, depth + 1)
    return re.sub(r"&([A-Za-z0-9#_.-]+);", sub, text)


class Book:
    def __init__(self, root):
        self.root = root
        self.ents = {}
        for f in ("general.ent", "packages.ent", "gnome.ent", "kde.ent", "lxqt.ent"):
            p = os.path.join(root, f)
            if os.path.exists(p):
                read_entities(open(p, encoding="utf-8").read(), self.ents)
        # page id -> file (sect1 pages, and sect2 pages such as python modules)
        self.files = {}
        for dp, dirs, fs in os.walk(root):
            # archive/: pages the book dropped (old versions, dead links)
            dirs[:] = [d for d in dirs if not (dp == root and d == "archive")]
            for f in fs:
                if f.endswith(".xml"):
                    p = os.path.join(dp, f)
                    for i in re.findall(r'<sect[12]\s+id="([^"]+)"', open(p, encoding="utf-8", errors="replace").read()):
                        self.files.setdefault(i, p)

    def page(self, pid):
        path = self.files.get(pid)
        if not path:
            return None
        raw = open(path, encoding="utf-8").read()
        ents = dict(self.ents)
        m = re.search(r"<!DOCTYPE[^\[]*\[(.*?)\]>", raw, re.S)
        if m:
            local = {}
            read_entities(m.group(1), local)
            ents.update(local)
            raw = raw[:m.start()] + raw[m.end():]
        raw = re.sub(r"<\?xml[^>]*\?>", "", raw)
        raw = re.sub(r"<!--.*?-->", "", raw, flags=re.S)
        text = expand(raw, ents)
        text = re.sub(r"&(?!(amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)", "&amp;", text)
        try:
            tree = ET.fromstring("<root>" + text + "</root>")
        except ET.ParseError as e:
            sys.exit(f"{pid}: can't parse {path}: {e}")
        for el in tree.iter():
            if el.get("id") == pid:
                return Page(pid, el, ents, path)
        return None


def drop_profiled(el):
    """Remove sysv-only parts (and other arches)."""
    for parent in list(el.iter()):
        for child in list(parent):
            rev = child.get("revision")
            arch = child.get("arch")
            if rev == "sysv" or (arch and "x86_64" not in arch):
                parent.remove(child)


def text_of(el):
    return "".join(el.itertext())


class Page:
    def __init__(self, pid, el, ents, path):
        drop_profiled(el)
        self.id, self.el, self.ents, self.path = pid, el, ents, path

    def role(self, r):
        return [e for e in self.el.iter() if e.get("role") == r and e.tag in ("sect2", "sect3")]

    def version(self):
        for k in (f"{self.id}-version",):
            if k in self.ents:
                return expand(self.ents[k], self.ents)
        title = self.el.find("title")
        t = text_of(title) if title is not None else ""
        m = re.search(r"-([0-9][^ ]*)$", t.strip())
        return m.group(1) if m else None

    def sources(self):
        """[(url, md5 or None)] main download first, then additional ones"""
        out = []
        for sect in self.role("package"):
            items = [text_of(li) for li in sect.iter("listitem")]
            urls = []
            for li in sect.iter("listitem"):
                t = text_of(li)
                for u in li.iter("ulink"):
                    url = u.get("url", "").strip()
                    if not url or not re.match(r"^(https?|ftp)://", url):
                        continue
                    if "Download (FTP)" in t and urls:
                        continue
                    if re.search(r"\.(tar\.(gz|xz|bz2|zst|lz)|tgz|zip|patch|tar)$", url):
                        urls.append(url)
            md5s = [re.search(r"MD5 sum:\s*([0-9a-f]{32})", t) for t in items]
            md5s = [m.group(1) for m in md5s if m]
            seen = set()
            for i, u in enumerate(urls):
                if u in seen or u.startswith("ftp://"):
                    continue
                seen.add(u)
                out.append((u, md5s[i] if i < len(md5s) and not u.endswith(".patch") else None))
        return out

    def deps(self, recommended=True):
        out = []
        roles = ("required", "recommended") if recommended else ("required",)
        for p in self.el.iter("para"):
            if p.get("role") in roles:
                for x in p.iter("xref"):
                    # "<xref/> (runtime)": needed only to run it, and often
                    # a circle (a portal and its backends): not a build need
                    tail = (x.tail or "").lstrip()
                    if x.get("role") in ("runtime", "nodep") or tail.startswith("(runtime") \
                            or re.match(r"\((required |needed )?(for|to run) (the )?tests?", tail):
                        continue
                    out.append(x.get("linkend"))
        return [d for d in dict.fromkeys(out) if d]

    def sbu(self):
        t = self.ents.get(f"{self.id}-time", "")
        t = expand(t, self.ents)
        m = re.search(r"([0-9.]+)\s*SBU", t)
        if not m:
            return 0.0
        s = float(m.group(1))
        p = re.search(r"parallelism\s*=\s*(\d+)|-j\s*(\d+)|(\d+)-core", t)
        cores = int(next(g for g in p.groups() if g)) if p else 1
        return s * cores / 4 if p else s

    def screens(self):
        """[(root?, text)] of the installation sections, in order. Left out:
        tests, and the optional parts (the paragraph before them says "If you
        have Doxygen...", "To test the results...")"""
        out = []
        for sect in self.role("installation"):
            last_para = ""
            scrs = []
            for el in sect.iter():
                if el.tag == "para":
                    last_para = " ".join(text_of(el).split())
                elif el.tag == "screen":
                    scrs.append((el, last_para))
            for scr, before in scrs:
                if scr.get("role") == "nodump" or OPTIONAL_RE.search(before):
                    continue
                for ui in scr.iter("userinput"):
                    if ui.get("remap") == "test":
                        continue
                    t = text_of(ui).replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">")
                    out.append((scr.get("role") == "root", t.strip()))
        return out


# ---------- turning root commands into package() ----------

def split_logical(script):
    """Commands, one per logical line: continuations joined, && chains split."""
    lines, cur = [], ""
    heredoc = None
    for line in script.split("\n"):
        if heredoc:
            cur += "\n" + line
            if line.strip() == heredoc:
                lines.append(cur)
                cur, heredoc = "", None
            continue
        if line.rstrip().endswith("\\"):
            cur += line.rstrip()[:-1] + " "
            continue
        cur += line
        m = re.search(r"<<\s*['\"]?(\w+)['\"]?", cur)
        if m:
            heredoc = m.group(1)
            continue
        lines.append(cur)
        cur = ""
    if cur:
        lines.append(cur)
    out = []
    for l in lines:
        if "<<" in l:
            out.append(l.strip())
            continue
        for part in re.split(r"\s*&&\s*$|\s+&&\s+", l):
            part = part.strip().rstrip("&").strip()
            if part:
                out.append(part)
    return out


def prefix(tok):
    return '"$pkgdir"' + tok if tok.startswith(ROOTS) and not tok.startswith("/usr/bin/env") else tok


def convert_root(cmd, todo):
    """One root command -> (package lines, post_install lines)"""
    # Xorg pages write paths as $XORG_PREFIX/...: /usr here, so it gets $pkgdir
    cmd = re.sub(r'\$\{?XORG_PREFIX\}?(?=/)', "/usr", cmd)
    lines, post = _convert_root(cmd, todo)
    return [prefix_redirects(l) if "<<" not in l else l for l in lines], post


def _convert_root(cmd, todo):
    if "<<" in cmd:
        m = re.match(r"cat\s*>+\s*(\S+)", cmd)
        if m and m.group(1).startswith(ROOTS):
            target = m.group(1)
            body = cmd.replace(target, '"$pkgdir"' + target, 1)
            return [f'mkdir -p "$pkgdir{os.path.dirname(target)}"', body], []
        todo.append(f"a heredoc to look at: {cmd.splitlines()[0]}")
        return ["# TODO: " + l for l in cmd.splitlines()], []
    try:
        toks = shlex.split(cmd, posix=False)
    except ValueError:
        todo.append(f"can't split: {cmd}")
        return ["# TODO: " + cmd], []
    if not toks:
        return [], []
    # leading VAR=value assignments
    i = 0
    while i < len(toks) and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", toks[i]):
        i += 1
    if i == len(toks):
        return [cmd], []
    c = toks[i]
    base = os.path.basename(c)
    if base in CACHE_CMDS:
        return [], [CACHE_CMDS[base]]
    if base in DROP_CMDS:
        return [], []
    if base in ("groupadd", "useradd"):
        guard = "getent group" if base == "groupadd" else "getent passwd"
        name = toks[-1]
        line = f"{guard} {name} >/dev/null || {cmd}"
        return [line], [line]
    if base in ("make", "gmake"):
        toks.insert(i + 1, 'DESTDIR="$pkgdir"')
        return [" ".join(toks)], []
    if base in ("ninja", "meson", "samu") or (base == "cmake" and "--install" in toks):
        return ['DESTDIR="$pkgdir" ' + cmd], []
    if base in ("pip3", "pip"):
        if "install" in toks:
            k = toks.index("install")
            # --ignore-installed: the build system may have an older copy,
            # and the package must contain the module all the same
            toks.insert(k + 1, '--root="$pkgdir" --ignore-installed --no-deps')
            return [" ".join(toks)], []
    if base.startswith("python") and "setup.py" in toks and "install" in toks:
        return [cmd + ' --root="$pkgdir"'], []
    if base in PATH_CMDS:
        rest = toks[i + 1:]
        if base == "ln":
            # ln -s TARGET LINK: only the link lives in the package
            args = [t for t in rest if not t.startswith("-")]
            if len(args) >= 2:
                last = args[-1]
                idx = len(rest) - 1 - rest[::-1].index(last)
                rest[idx] = prefix(last)
                if not last.startswith(ROOTS):
                    todo.append(f"ln into a relative place: {cmd}")
            return [" ".join(toks[:i + 1] + rest)], []
        if base == "sed":
            # the files come after the expression: prefix only those
            out, expr_done = [], False
            for t in rest:
                if not expr_done and not t.startswith("-"):
                    out.append(t)
                    expr_done = True
                elif t.startswith("-e") or t == "-i" or t.startswith("-"):
                    out.append(t)
                    if t.startswith("-e"):
                        expr_done = True
                else:
                    out.append(prefix(t))
            return [" ".join(toks[:i + 1] + out)], []
        if base == "chown":
            return [" ".join(toks[:i + 1] + [prefix(t) if t.startswith(ROOTS) else t for t in rest])], []
        conv = [prefix(t) for t in rest]
        lines = [" ".join(toks[:i + 1] + conv)]
        # cp/mv/install/ln into a folder that doesn't exist in $pkgdir yet (on
        # a live system, /usr/bin is always there; "install x /usr/bin" into a
        # missing folder would make a FILE called bin, "ln -s x /usr/sbin" a
        # link called sbin)
        if base in ("cp", "mv", "install", "ln"):
            opts = [t for t in rest if t.startswith("-")]
            pos = [t for t in conv if not t.startswith("-")]
            if any(o == "-t" or (o.startswith("-") and not o.startswith("--") and o.count("t") and base != "install") for o in opts):
                pass
            if base == "install" and any(("d" in o and not o.startswith("--")) or ("D" in o and not o.startswith("--")) for o in opts):
                return lines, []
            if "-t" in rest:
                k = rest.index("-t")
                if k + 1 < len(conv) and conv[k + 1].startswith('"$pkgdir"'):
                    lines.insert(0, f"mkdir -p {conv[k + 1]}")
                return lines, []
            dest = pos[-1] if pos else ""
            if dest.startswith('"$pkgdir"'):
                plain = dest.replace('"$pkgdir"', "")
                if dest.endswith("/") or len(pos) > 2 or plain.rstrip("/") in KNOWN_DIRS:
                    lines.insert(0, f"mkdir -p {dest}")
                else:
                    lines.insert(0, f'mkdir -p "$pkgdir{os.path.dirname(plain) or "/"}"')
        return lines, []
    if base in ("cd", "export", "unset", "pushd", "popd", "for", "do", "done", "if", "then", "fi",
                "else", "case", "esac", "[", "test", "true", "echo", "printf"):
        return [prefix_paths_loosely(cmd)], []
    if base == "xmlcatalog":
        target = toks[-1]
        if target.startswith("/etc/xml/"):
            # the shared catalog: each system's own, filled in on install
            return [], [cmd]
        return [" ".join(toks[:-1] + [prefix(target)])], []
    # Absolute paths other than a redirect's target ("> /usr/...", handled after)
    plain = re.sub(r'>>?\s*\S+', "", " ".join(toks[i + 1:])).split()
    if any(t.startswith(ROOTS) for t in plain):
        todo.append(f"writes to the system? {cmd}")
        return ["# TODO (writes to the system?): " + cmd], []
    return [cmd], []


def prefix_paths_loosely(cmd):
    return prefix_redirects(cmd)


def prefix_redirects(cmd):
    """echo ... > /etc/x: the file goes into the package"""
    return re.sub(r'(>>?\s*)(/(?:usr|etc|var|opt)\S*)', r'\1"$pkgdir"\2', cmd)


def indent(text, by="    "):
    """Indent shell lines, but not the body of a heredoc (its terminator
    has to stay at the start of its line)."""
    out, term = [], None
    for line in text.split("\n"):
        if term:
            out.append(line)
            if line.strip() == term:
                term = None
            continue
        out.append(by + line if line.strip() else "")
        m = re.search(r"<<-?\s*['\"]?(\w+)['\"]?", line)
        if m:
            term = m.group(1)
    return out


# ---------- pages that list many packages (Xorg) ----------

def list_page_items(page):
    """[(file, md5, url, build lines, install line)] for a page like Xorg Libraries"""
    screens = [t for _, t in page.screens()] + [text_of(u) for u in page.el.iter("userinput")]
    allt = "\n".join(screens)
    base = None
    m = re.search(r"-B\s+(\S+)", allt)
    if m:
        base = m.group(1).rstrip("/")
    lst = re.search(r"cat\s*>\s*\S+\.md5\s*<<\s*\"?EOF\"?\n(.*?)\nEOF", allt, re.S)
    if not lst or not base:
        return []
    cases = re.findall(r"^\s*([^\n()]+?)\s*\)\s*\n(.*?)^\s*;;", allt, re.S | re.M)
    items = []
    for line in lst.group(1).split("\n"):
        f = line.split()
        if len(f) != 2 or line.lstrip().startswith("#"):
            continue
        md5, file = f
        pdir = re.sub(r"\.tar\.\w+$", "", file)
        body = None
        for pat, blk in cases:
            import fnmatch
            if any(fnmatch.fnmatch(pdir, p.strip()) for p in pat.split("|")):
                body = blk
                break
        if body is None:
            body = "./configure $XORG_CONFIG $docdir"
        lines = [l.strip() for l in body.split("\n") if l.strip() and not re.match(r"do_\w+\(\)", l.strip())]
        meson = any("meson setup" in l for l in lines)
        build = [l for l in lines if not l.startswith("#")]
        build.append("ninja -C build" if meson else "make")
        install = 'DESTDIR="$pkgdir" ninja -C build install' if meson else 'make DESTDIR="$pkgdir" install'
        items.append((file, md5, f"{base}/{file}", build, install, pdir))
    return items


FONT_INDEX = r"""    # fonts.dir and fonts.scale index a whole folder that several font
    # packages share (Type1): made on the system instead, by post_install
    find "$pkgdir"/usr/share/fonts \( -name fonts.dir -o -name fonts.scale \) -delete
}

post_install() {
    local d
    for d in /usr/share/fonts/X11/*/; do
        [ "$d" = /usr/share/fonts/X11/encodings/ ] && continue
        mkfontscale "$d" && mkfontdir "$d"
    done
}
"""


def write_list_page(page, outdir, force, page_deps):
    out = []
    prev = None
    for file, md5, url, build, install, pdir in list_page_items(page):
        name, _, ver = pdir.rpartition("-")
        name = name.lower()
        d = os.path.join(outdir, name)
        # Libraries build on the ones before them in the book's list; the
        # applications and fonts don't need each other (a chain would make
        # them build one at a time), only fonts need font-util and mkfontscale
        if page.id == "xorg7-app":
            deps = list(page_deps)
        elif page.id == "xorg7-font":
            deps = ["mkfontscale"] + (["font-util"] if name != "font-util" else [])
        else:
            deps = list(page_deps) + ([prev] if prev else [])
        prev = name
        if os.path.exists(os.path.join(d, "recipe.toml")) and not force:
            out.append((name, "kept (exists)"))
            continue
        os.makedirs(d, exist_ok=True)
        lines = [f"# {name}: from BLFS {BLFS_VERSION} ({page.id}: one of a list of packages built in turn) by tools/blfs2recipe.py.",
                 ("# Each depends on the one before it in the book's list, which is the order they build in."
                  if page.id not in ("xorg7-app", "xorg7-font") else
                  "# Built independently of the others in the book's list."), "",
                 "[package]", f'name    = "{name}"', f'version = "{ver}"', "release = 1", "system  = false",
                 f'license = "{LICENSES.get(name, "MIT")}"', ""]
        if deps:
            lines += ["[depends]", "runtime = [" + ", ".join(f'"{x}"' for x in deps) + "]", ""]
        lines += source_lines(url, md5, name)
        open(os.path.join(d, "recipe.toml"), "w").write("\n".join(lines))
        b = [f"# {name} {ver}, as in BLFS ({page.id})", "# shellcheck shell=bash disable=SC2154,SC2164", "",
             'XORG_PREFIX=/usr', 'XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"', "",
             "build() {", f'    tar -xf "$SOURCES/{file}"', f"    cd {pdir}",
             f'    docdir="--docdir=$XORG_PREFIX/share/doc/{pdir}"']
        b += ["    " + l for l in build] + ["}", "", "package() {", f"    cd {pdir}", f"    {install}"]
        if page.id == "xorg7-font" and name not in ("font-util", "encodings", "font-alias"):
            b += FONT_INDEX.rstrip("\n").split("\n")
        else:
            b += ["}"]
        open(os.path.join(d, "build.sh"), "w").write("\n".join(b) + "\n")
        out.append((name, "written"))
    return out


# ---------- recipe ----------

def pkg_name(pid):
    if pid in RENAME:
        return RENAME[pid]
    return pid.lower()


def tarball(url):
    return url.rsplit("/", 1)[-1]


def write_recipe(page, outdir, force, deps_names):
    name = pkg_name(page.id)
    d = os.path.join(outdir, name)
    if os.path.exists(os.path.join(d, "recipe.toml")) and not force:
        return name, "kept (exists)"
    srcs = page.sources()
    if not srcs:
        return name, "skipped: no download on the page"
    ver = page.version() or "0"
    todo = []
    build, package, post = [], [], []
    xorg = "$XORG_" in "".join(t for _, t in page.screens())
    for is_root, text in page.screens():
        if not is_root:
            build.append(text)
        else:
            for cmd in split_logical(text):
                p, q = convert_root(cmd, todo)
                package += p
                post += q
    heavy = page.sbu() > HEAVY_SBU
    network = any(NETWORK_RE.search(t) for _, t in page.screens())
    os.makedirs(d, exist_ok=True)
    url = BOOK_URL.format(v=BLFS_VERSION)
    rel = os.path.relpath(page.path, page.path.split("/blfs/")[0] + "/blfs") if "/blfs/" in page.path else page.path
    lines = [f"# {name}: drafted from BLFS {BLFS_VERSION} ({url}, page {page.id}) by tools/blfs2recipe.py.",
             "# Not reviewed yet: check build.sh (its TODO lines) before relying on it.", "",
             "[package]", f'name    = "{name}"', f'version = "{ver}"', "release = 1", "system  = false",
             f'license = "{LICENSES.get(name, "TODO")}"', ""]
    if deps_names:
        lines += ["[depends]", "runtime = [" + ", ".join(f'"{x}"' for x in deps_names) + "]", ""]
    if heavy or network:
        lines += ["[options]"]
        if heavy:
            lines += [f"heavy = true     # BLFS: about {page.sbu():.0f} SBU on 4 cores"]
        if network:
            lines += ["network = true   # its build downloads its own (locked) dependencies"]
        lines += [""]
    for u, md5 in srcs:
        lines += source_lines(u, md5, name)
    open(os.path.join(d, "recipe.toml"), "w").write("\n".join(lines))

    main = tarball(srcs[0][0])
    extras = [tarball(u) for u, _ in srcs[1:]]   # patches, doc tarballs: ../name in the book
    b = [f"# {name} {ver}, as in BLFS (page {page.id})", "# shellcheck shell=bash disable=SC2154,SC2164", ""]
    if xorg:
        b += ['XORG_PREFIX=/usr', 'XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"', ""]
    b += ["_top=$PWD   # the work folder: install-recipe.sh starts each step there", "",
          "build() {", f'    tar -xf "$SOURCES/{main}"',
          '    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"']
    for text in build:
        t = text.replace("../" + "PATCHES", "")
        for pt in extras:
            t = re.sub(r"(?:\.\./)+" + re.escape(pt), f'"$SOURCES/{pt}"', t)
        b += indent(t)
    b += ['    pwd > "$_top/.cwd"', "}", "", "package() {", '    cd "$(cat "$_top/.cwd")"']
    ptext = "\n".join(package)
    for pt in extras:
        ptext = re.sub(r"(?:\.\./)+" + re.escape(pt), f'"$SOURCES/{pt}"', ptext)
    b += indent(ptext)
    b += ["}"]
    if post:
        b += ["", "post_install() {"] + ["    " + l for l in dict.fromkeys(post)] + ["}"]
    if todo:
        b += [""] + [f"# TODO: {t}" for t in todo]
    open(os.path.join(d, "build.sh"), "w").write("\n".join(b) + "\n")
    flags = []
    if heavy:
        flags.append("heavy")
    if todo:
        flags.append(f"{len(todo)} TODO")
    return name, "written" + (f" ({', '.join(flags)})" if flags else "")


def recipe_deps(d):
    t = os.path.join(d, "recipe.toml")
    if not os.path.exists(t):
        return []
    m = re.search(r"^runtime\s*=\s*\[(.*?)\]", open(t).read(), re.M)
    return re.findall(r'"([^"]+)"', m.group(1)) if m else []


def set_runtime(path, deps):
    t = open(path).read()
    line = "runtime = [" + ", ".join(f'"{x}"' for x in deps) + "]"
    if re.search(r"^runtime\s*=", t, re.M):
        t = re.sub(r"^runtime\s*=.*$", line, t, count=1, flags=re.M)
    elif deps:
        t = t.replace("\n[[source]]", f"\n[depends]\n{line}\n\n[[source]]", 1)
    open(path, "w").write(t)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--blfs", required=True)
    ap.add_argument("--out", default="recipes")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--no-deps", action="store_true", help="only the pages named, not what they need")
    ap.add_argument("--recommended", choices=("top", "all"), default="top",
                    help="follow Recommended dependencies of the listed pages only (top), or everywhere (all)")
    ap.add_argument("--list", metavar="TEXT", help="page ids containing TEXT")
    ap.add_argument("--fix-deps", action="store_true",
                    help="only rewrite [depends] runtime of the drafted recipes (build.sh untouched)")
    ap.add_argument("wanted", nargs="?", help="a file of page ids, one per line (# comments)")
    a = ap.parse_args()
    book = Book(a.blfs)
    if a.list:
        for i in sorted(k for k in book.files if a.list in k):
            print(i, os.path.relpath(book.files[i], a.blfs))
        return
    if not a.wanted:
        ap.error("a wanted list, or --list")
    want = [l.split("#")[0].strip() for l in open(a.wanted)]
    want = [w for w in want if w]
    existing = set(os.listdir(a.out)) if os.path.isdir(a.out) else set()
    done, order, missing = set(), [], []

    def visit(pid, chain, top):
        name = pkg_name(pid)
        if pid in done or pid in SKIP or name is None or name in BASE:
            return
        done.add(pid)
        page = book.page(pid)
        if page is None:
            missing.append(f"{pid} (needed by {chain})")
            return
        if not a.no_deps:
            # Required, all the way down; Recommended only for what the list
            # names (else the book's recommendations pull in half of it)
            for dep in page.deps(recommended=top or a.recommended == "all"):
                visit(dep, pid, False)
        order.append(page)

    for w in want:
        visit(w, "the list", True)
    names_of = {}
    for page in order:
        if page.id in LIST_PAGES:
            items = list_page_items(page)
            names_of[page.id] = [re.sub(r"-[^-]*$", "", it[5]).lower() for it in items]

    def names(dep):
        if dep in LIST_PAGES and dep in names_of:
            return names_of[dep]
        n = pkg_name(dep)
        if n and n not in BASE and dep not in SKIP and (dep in done or n in existing):
            return [n]
        return []

    # Each page's dependencies, Required ones marked: the book's
    # Recommended ones can go in circles (glib2 recommends shared-mime-info,
    # which requires glib2), and a build order can't
    graph = {}
    for page in order:
        req = [n for d in page.deps(recommended=False) for n in names(d)]
        alld = [n for d in page.deps(recommended=page.id in want or a.recommended == "all") for n in names(d)]
        graph[pkg_name(page.id)] = [(n, n in req) for n in dict.fromkeys(alld)]
    for n in list(existing):
        graph.setdefault(n, [(d, True) for d in recipe_deps(os.path.join(a.out, n))])

    def reaches(src, dst):
        seen, stack = set(), [src]
        while stack:
            x = stack.pop()
            if x == dst:
                return True
            if x in seen:
                continue
            seen.add(x)
            stack += [d for d, _ in graph.get(x, [])]
        return False
    # Required edges first; then the Recommended ones, lowest-level target
    # first (a library before an application), each only if it doesn't close
    # a circle: so qt6 keeps mesa, and mesa drops gtk3
    full = graph
    graph = {u: [(v, r) for v, r in e if r] for u, e in full.items()}
    level = {}

    def lvl(n, seen=()):
        if n in level:
            return level[n]
        if n in seen:
            return 0
        level[n] = 1 + max([lvl(v, seen + (n,)) for v, _ in graph.get(n, [])] or [0])
        return level[n]
    rec_edges = [(u, v) for u, e in full.items() for v, r in e if not r]
    rec_edges.sort(key=lambda e: (lvl(e[1]), e[0], e[1]))
    for u, v in rec_edges:
        if reaches(v, u):
            print(f"{'':28} {u}: dropped its recommended {v} ({v} needs {u})")
            continue
        graph[u].append((v, False))
    # keep the book's order of each page's dependencies
    for u in graph:
        keep = {v for v, _ in graph[u]}
        graph[u] = [(v, r) for v, r in full[u] if v in keep]
    deps_of = {u: [v for v, _ in e] for u, e in graph.items()}

    if a.fix_deps:
        for u, deps in deps_of.items():
            t = os.path.join(a.out, u, "recipe.toml")
            if os.path.exists(t) and "drafted from BLFS" in open(t).read().split("\n")[0] + open(t).read()[:400]:
                set_runtime(t, deps)
        print("dependencies rewritten in the drafted recipes")
        return

    for page in order:
        deps = deps_of.get(pkg_name(page.id), [])
        if page.id in LIST_PAGES:
            for name, what in write_list_page(page, a.out, a.force, deps):
                print(f"{name:28} {what}")
            continue
        name, what = write_recipe(page, a.out, a.force, deps)
        print(f"{name:28} {what}")
    for m in missing:
        print(f"{'?':28} no BLFS page: {m}")
    print(f"\n{len(order)} pages; in build order above")


if __name__ == "__main__":
    main()
