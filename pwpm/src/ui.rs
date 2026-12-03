//! Terminal output in the pwpm style.
//!
//! Three progress styles, from the design:
//!   map      (default) a grid of squares, each one a slice of the package's bytes
//!   bars     one ━━━━╸━━━━ bar per step
//!   classic  one [####----] bar per step
//!
//! Rules:
//! - Animation never adds time. It only draws real progress, at most every
//!   80 ms, and a step that finishes early jumps straight to ✓.
//! - Lines never wrap: they're cut to the terminal width. Too narrow for the
//!   map (under 44 columns)? Bars instead.
//! - Truecolor when the terminal says it supports it, 256 colours otherwise.
//! - Not a terminal (piped, CI log)? No animation and no colour: just ✓ lines.

use std::io::{self, IsTerminal, Write};
use std::time::{Duration, Instant};

const SPIN: [char; 10] = ['⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏'];
const FRAME: Duration = Duration::from_millis(80);
const BAR: usize = 24;
const MAP_W: usize = 40; // squares per row
const MAP_MAX: u64 = 160; // at most this many squares (4 rows = 2 terminal lines)
/// Square sizes to pick from, in MiB: the smallest that keeps the map under MAP_MAX.
const UNITS: [f64; 14] = [0.05, 0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0];

/// The palette from the pwpm mockup: (truecolor RGB, nearest 256-colour index).
#[derive(Clone, Copy, PartialEq)]
pub enum Color {
    Accent,  // amber        #FFAD00  spinner, bars, packed squares
    Ok,      // green        #92CF9C  ✓
    Err,     // red          #FDA1A0  ✗
    Dim,     // grey         #ABA6B3  details
    Track,   // violet       #3A3348  empty part of a bar
    Free,    // violet-black #221B2E  square not reached yet
    Reading, // white        #E7E7E7  square being hashed
    Hashed,  // blue         #7C93C9  square hashed
    Writing, // light amber  #FFD27A  square being packed
}

impl Color {
    fn rgb(self) -> (u8, u8, u8, u8) {
        match self {
            Color::Accent => (0xFF, 0xAD, 0x00, 214),
            Color::Ok => (0x92, 0xCF, 0x9C, 114),
            Color::Err => (0xFD, 0xA1, 0xA0, 217),
            Color::Dim => (0xAB, 0xA6, 0xB3, 248),
            Color::Track => (0x3A, 0x33, 0x48, 237),
            Color::Free => (0x22, 0x1B, 0x2E, 235),
            Color::Reading => (0xE7, 0xE7, 0xE7, 254),
            Color::Hashed => (0x7C, 0x93, 0xC9, 110),
            Color::Writing => (0xFF, 0xD2, 0x7A, 222),
        }
    }
}

#[derive(Clone, Copy, PartialEq)]
pub enum Style {
    Map,
    Bars,
    Classic,
}

impl Style {
    pub fn parse(s: &str) -> Option<Style> {
        match s {
            "map" => Some(Style::Map),
            "bars" => Some(Style::Bars),
            "classic" => Some(Style::Classic),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, PartialEq)]
pub enum Phase {
    Hashing,
    Packing,
}

/// How far the work has got, per entry, in bytes. The map is drawn from this.
/// Entries sit one after another in files.tsv order: entry i covers bytes
/// starts[i] .. starts[i] + sizes[i] of the map.
pub struct Work {
    pub total: u64,
    starts: Vec<u64>,
    sizes: Vec<u64>,
    pub hashed: Vec<u64>, // bytes hashed so far, per entry
    pub packed: u64,      // bytes packed so far, all entries together
    pub jobs: usize,      // how many hashing threads are running
}

impl Work {
    pub fn new(sizes: Vec<u64>) -> Work {
        let mut starts = Vec::with_capacity(sizes.len());
        let mut total = 0;
        for s in &sizes {
            starts.push(total);
            total += s;
        }
        let hashed = vec![0; sizes.len()];
        Work { total, starts, sizes, hashed, packed: 0, jobs: 1 }
    }

    pub fn hashed_total(&self) -> u64 {
        self.hashed.iter().sum()
    }

    /// How many bytes between a and b are hashed. A file is hashed from its
    /// start, so file i's hashed bytes are starts[i] .. starts[i] + hashed[i].
    fn hashed_in(&self, a: u64, b: u64) -> u64 {
        // partition_point: binary search for the first entry that ends after a
        let first = self.starts.partition_point(|&s| s < a).saturating_sub(1);
        let mut sum = 0;
        for i in first..self.starts.len() {
            let start = self.starts[i];
            if start >= b {
                break;
            }
            let done_end = start + self.hashed[i].min(self.sizes[i]);
            let (lo, hi) = (start.max(a), done_end.min(b));
            if hi > lo {
                sum += hi - lo;
            }
        }
        sum
    }
}

pub struct Ui {
    live: bool,      // a real terminal: animate and colour
    truecolor: bool, // 24-bit colour, or fall back to 256
    width: usize,    // terminal columns
    style: Style,
    started: Instant,
    last_draw: Option<Instant>,
    drawn: usize, // how many lines the live block takes right now
}

impl Ui {
    pub fn new(style: Style) -> Ui {
        let live = io::stdout().is_terminal() && std::env::var_os("NO_COLOR").is_none();
        let truecolor = matches!(std::env::var("COLORTERM").as_deref(), Ok("truecolor") | Ok("24bit"));
        let width = terminal_size::terminal_size().map(|(w, _)| w.0 as usize).unwrap_or(80);
        // The map needs about 44 columns; narrower terminals get bars.
        let style = if style == Style::Map && width < MAP_W + 4 { Style::Bars } else { style };
        Ui { live, truecolor, width, style, started: Instant::now(), last_draw: None, drawn: 0 }
    }

    // ---------- colour ----------

    /// Wrap text in a colour, or leave it plain when we're not on a terminal.
    pub fn paint(&self, color: Color, text: &str) -> String {
        if !self.live {
            return text.to_string();
        }
        format!("{}{text}\x1b[0m", self.fg(color))
    }

    fn fg(&self, c: Color) -> String {
        let (r, g, b, i) = c.rgb();
        if self.truecolor { format!("\x1b[38;2;{r};{g};{b}m") } else { format!("\x1b[38;5;{i}m") }
    }

    fn bg(&self, c: Color) -> String {
        let (r, g, b, i) = c.rgb();
        if self.truecolor { format!("\x1b[48;2;{r};{g};{b}m") } else { format!("\x1b[48;5;{i}m") }
    }

    // ---------- steps ----------

    /// Start timing a new step.
    pub fn begin(&mut self) {
        self.started = Instant::now();
        self.last_draw = None;
    }

    /// A step with no known total: "⠹ label · detail".
    pub fn spin(&mut self, label: &str, detail: &str) {
        if !self.due() {
            return;
        }
        let text = format!("{label} · {detail}");
        let line = format!("{} {}", self.spinner(), self.paint(Color::Dim, &fit(&text, self.width.saturating_sub(3))));
        self.frame(&[line]);
    }

    /// A step with a known total, drawn in the chosen style.
    pub fn work(&mut self, phase: Phase, item: &str, w: &Work) {
        if !self.due() {
            return;
        }
        let verb = match phase {
            Phase::Hashing => "hashing",
            Phase::Packing => "packing",
        };
        let done = match phase {
            Phase::Hashing => w.hashed_total(),
            Phase::Packing => w.packed,
        };
        let lines = match self.style {
            Style::Map => self.map_block(verb, item, done, w),
            _ => vec![self.bar_line(verb, item, done, w.total)],
        };
        self.frame(&lines);
    }

    /// Finish a step: replace the live block with "✓ text · extra".
    pub fn done(&mut self, text: &str, extra: &str) {
        self.clear();
        let extra = if extra.is_empty() { String::new() } else { self.paint(Color::Dim, &format!(" · {extra}")) };
        println!("{} {text}{extra}", self.paint(Color::Ok, "✓"));
    }

    /// Finish the last step and leave the full map on screen, like the mockup.
    pub fn done_with_map(&mut self, text: &str, extra: &str, w: &Work) {
        self.done(text, extra);
        if self.live && self.style == Style::Map && w.total > 0 {
            for line in self.grid(w) {
                println!("{line}");
            }
        }
    }

    /// Print an error: "✗ text" in red, on stderr.
    pub fn fail(&mut self, text: &str) {
        self.clear();
        eprintln!("{} {}", self.paint(Color::Err, "✗"), self.paint(Color::Err, text));
    }

    // ---------- the map ----------

    /// Header, grid, legend and scale, as in the mockup:
    ///   ⠹ hashing · usr/lib/libfoo.so        47%
    ///   ▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀
    ///   █ hashing  █ hashed  █ waiting
    ///   1 square = 5 MiB · 38 squares
    fn map_block(&self, verb: &str, item: &str, done: u64, w: &Work) -> Vec<String> {
        let pct = pct(done, w.total);
        let left = fit(&format!("{verb} · {item}"), MAP_W - 7);
        let pad = " ".repeat(MAP_W - 6 - left.chars().count());
        let (verb_part, item_part) = left.split_at(left.find(" · ").unwrap_or(left.len()));
        let mut lines = vec![format!(
            "{} {}{item_part}{pad}{}",
            self.spinner(),
            self.paint(Color::Accent, verb_part),
            self.paint(Color::Dim, &format!("{pct:>4}"))
        )];
        lines.extend(self.grid(w));
        // The legend lists only the colours this step can show, like the mockup.
        let key = |c: Color, t: &str| format!("{} {t}  ", self.paint(c, "█"));
        lines.push(if verb == "hashing" {
            format!("{}{}{}", key(Color::Reading, "hashing"), key(Color::Hashed, "hashed"), key(Color::Free, "waiting"))
        } else {
            format!("{}{}{}", key(Color::Hashed, "hashed"), key(Color::Writing, "packing"), key(Color::Accent, "packed"))
        });
        let (unit, n) = map_scale(w.total);
        let jobs = if w.jobs > 1 && verb == "hashing" { format!(" · {} jobs", w.jobs) } else { String::new() };
        lines.push(self.paint(Color::Dim, &format!("1 square = {} MiB · {n} squares{jobs}", unit_str(unit))));
        lines
    }

    /// The squares. Each terminal cell holds two squares, one above the other:
    /// '▀' painted with the top square as text colour and the bottom one as background.
    fn grid(&self, w: &Work) -> Vec<String> {
        let (unit, n) = map_scale(w.total);
        let unit_bytes = (unit * 1024.0 * 1024.0) as u64;
        let states: Vec<Color> = (0..n).map(|i| square(i * unit_bytes, (i + 1) * unit_bytes, w)).collect();
        let cols = (n as usize).min(MAP_W);
        let rows: Vec<&[Color]> = states.chunks(cols).collect();
        let mut out = Vec::new();
        for pair in rows.chunks(2) {
            let mut line = String::new();
            for c in 0..cols {
                let top = pair[0].get(c);
                let bottom = pair.get(1).and_then(|r| r.get(c));
                match (top, bottom) {
                    (Some(t), Some(b)) => line.push_str(&format!("{}{}▀", self.fg(*t), self.bg(*b))),
                    (Some(t), None) => line.push_str(&format!("\x1b[0m{}▀", self.fg(*t))),
                    _ => line.push(' '),
                }
            }
            line.push_str("\x1b[0m");
            out.push(line);
        }
        out
    }

    // ---------- bars ----------

    /// "⠹ packing · usr/bin/hello       ━━━━━━━━━╸━━━━━━━━━━━━━━  42%"
    fn bar_line(&self, verb: &str, item: &str, done: u64, total: u64) -> String {
        let pct = format!("{:>4}", pct(done, total));
        let bar_w = if self.style == Style::Classic { BAR + 2 } else { BAR };
        let room = self.width.saturating_sub(2 + 1 + bar_w + 1 + pct.len() + 1);
        let label = fit(&format!("{verb} · {item}"), room);
        let pad = " ".repeat(room.saturating_sub(label.chars().count()));
        let frac = if total == 0 { 1.0 } else { (done as f64 / total as f64).min(1.0) };
        let full = (frac * BAR as f64) as usize;
        let bar = if self.style == Style::Classic {
            format!(
                "[{}{}]",
                self.paint(Color::Accent, &"#".repeat(full)),
                self.paint(Color::Track, &"-".repeat(BAR - full))
            )
        } else {
            let head = if full < BAR && frac > 0.0 { "╸" } else { "" };
            let rest = BAR - full - head.chars().count();
            format!(
                "{}{}",
                self.paint(Color::Accent, &format!("{}{head}", "━".repeat(full))),
                self.paint(Color::Track, &"━".repeat(rest))
            )
        };
        format!("{} {label}{pad} {bar} {}", self.spinner(), self.paint(Color::Dim, &pct))
    }

    // ---------- drawing ----------

    fn due(&mut self) -> bool {
        if !self.live {
            return false;
        }
        let now = Instant::now();
        match self.last_draw {
            Some(t) if now - t < FRAME => false,
            _ => {
                self.last_draw = Some(now);
                true
            }
        }
    }

    fn spinner(&self) -> String {
        let frame = (self.started.elapsed().as_millis() / 80) as usize % SPIN.len();
        self.paint(Color::Accent, &SPIN[frame].to_string())
    }

    /// Draw the live block over the previous one: go up to its first line,
    /// clear to the end of the screen, print the new lines.
    fn frame(&mut self, lines: &[String]) {
        let mut out = io::stdout();
        let mut s = String::new();
        if self.drawn > 1 {
            s.push_str(&format!("\x1b[{}A", self.drawn - 1));
        }
        s.push_str("\r\x1b[J");
        s.push_str(&lines.join("\n"));
        let _ = out.write_all(s.as_bytes());
        let _ = out.flush();
        self.drawn = lines.len();
    }

    fn clear(&mut self) {
        if self.live && self.drawn > 0 {
            self.frame(&[String::new()]);
            let _ = io::stdout().write_all(b"\r");
            self.drawn = 0;
        }
    }
}

/// What colour a square is, from the bytes it covers (start..end).
fn square(start: u64, end: u64, w: &Work) -> Color {
    let end = end.min(w.total);
    if end <= w.packed {
        Color::Accent // fully packed
    } else if start < w.packed || (w.packed > 0 && start == w.packed) {
        Color::Writing // the packer is inside this square
    } else {
        let h = w.hashed_in(start, end);
        if h >= end - start {
            Color::Hashed
        } else if h > 0 {
            Color::Reading // a hashing thread is inside this square
        } else {
            Color::Free
        }
    }
}

/// The smallest square size that keeps the map at or under MAP_MAX squares.
fn map_scale(total: u64) -> (f64, u64) {
    let mib = total as f64 / (1024.0 * 1024.0);
    for unit in UNITS {
        let n = (mib / unit).ceil().max(1.0) as u64;
        if n <= MAP_MAX {
            return (unit, n);
        }
    }
    let unit = UNITS[UNITS.len() - 1];
    (unit, (mib / unit).ceil() as u64)
}

fn unit_str(u: f64) -> String {
    if u < 1.0 { format!("{u}") } else { format!("{u:.0}") }
}

fn pct(done: u64, total: u64) -> String {
    // checked_div gives None when total is 0 (nothing to do counts as 100%)
    let p = (done * 100).checked_div(total).unwrap_or(100).min(100);
    format!("{p}%")
}

/// Cut text to `n` characters, ending in … if it was longer.
fn fit(text: &str, n: usize) -> String {
    if text.chars().count() <= n {
        return text.to_string();
    }
    if n == 0 {
        return String::new();
    }
    let mut s: String = text.chars().take(n - 1).collect();
    s.push('…');
    s
}

/// 1536 → "1.5 KiB", 52_000_000 → "49.6 MiB"
pub fn size(bytes: u64) -> String {
    const UNITS: [&str; 4] = ["B", "KiB", "MiB", "GiB"];
    let mut v = bytes as f64;
    let mut u = 0;
    while v >= 1024.0 && u < UNITS.len() - 1 {
        v /= 1024.0;
        u += 1;
    }
    if u == 0 { format!("{bytes} B") } else { format!("{v:.1} {}", UNITS[u]) }
}