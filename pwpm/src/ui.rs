//! Terminal output in the pwpm style.
//!
//! Three progress styles, from the design:
//!   map      (default) a grid of squares, each one a slice of the package's bytes
//!   bars     one ━━━━╸━━━━ bar per step
//!   classic  one [####----] bar per step
//!
//! Rules:
//! - Animation never adds time. Like apt, it draws a frame only when something
//!   visible changed, at most every 250 ms (every second while packing, see
//!   PACK_FRAME), and a step that finishes early jumps straight to ✓.
//! - Lines never wrap: they're cut to the terminal width. Too narrow for the
//!   map (under 44 columns)? Bars instead.
//! - Truecolor when the terminal says it supports it, 256 colours otherwise.
//! - Not a terminal (piped, CI log)? No animation and no colour: just ✓ lines.

use crate::map::{self, Cell, Layout, MAP_W};
use std::io::{self, IsTerminal, Write};
use std::time::{Duration, Instant};

const SPIN: [char; 10] = ['⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏'];
/// Time between frames. Every frame wakes the terminal and the desktop, which
/// briefly take a core from the work. Measured with bench.sh (500 MB, 15
/// threads): a frame every 250 ms while packing cost 2.8%, one a second cost
/// 0.0%. So packing, the long step, draws once a second; the short steps
/// (scanning, hashing) can afford 4 a second.
const FRAME: Duration = Duration::from_millis(250);
const PACK_FRAME: Duration = Duration::from_millis(1000);
/// With nothing changing, still one frame a second, so the spinner moves.
const HEARTBEAT: Duration = Duration::from_secs(1);
/// Stands in for the spinner while a frame is built (a character no text has).
const SPIN_MARK: &str = "\u{1}";
const BAR: usize = 24;

/// The palette from the pwpm mockup: (truecolor RGB, nearest 256-colour index).
#[derive(Clone, Copy, PartialEq)]
pub enum Color {
    Accent,  // amber        #FFAD00  spinner, bars, packed squares
    Ok,      // green        #92CF9C  ✓
    Err,     // red          #FDA1A0  ✗
    Dim,     // grey         #ABA6B3  details
    Track,   // violet       #3A3348  empty part of a bar
    Free,    // violet-black #221B2E  free square
    System,  // grey-violet  #3E3650  square in use by something else
    Reading, // white        #E7E7E7  slice being hashed
    Hashed,  // blue         #7C93C9  slice hashed
    Moving,  // yellow       #F7E062  slice leaving its spot
    Writing, // light amber  #FFD27A  slice landing in the run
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
            Color::System => (0x3E, 0x36, 0x50, 238),
            Color::Reading => (0xE7, 0xE7, 0xE7, 254),
            Color::Hashed => (0x7C, 0x93, 0xC9, 110),
            Color::Moving => (0xF7, 0xE0, 0x62, 221),
            Color::Writing => (0xFF, 0xD2, 0x7A, 222),
        }
    }

    /// The nearest of the Linux console's 16 colours (an SGR foreground code)
    fn basic(self) -> u8 {
        match self {
            Color::Accent | Color::Moving | Color::Writing => 33, // yellow
            Color::Ok => 32,                                     // green
            Color::Err => 31,                                    // red
            Color::Dim | Color::Reading | Color::Track => 37,    // light grey
            Color::Hashed => 34,                                 // blue
            Color::Free | Color::System => 30,                   // black
        }
    }

    fn of(cell: Cell) -> Color {
        match cell {
            Cell::Free => Color::Free,
            Cell::System => Color::System,
            Cell::Reading => Color::Reading,
            Cell::Hashed => Color::Hashed,
            Cell::Moving => Color::Moving,
            Cell::Writing => Color::Writing,
            Cell::New => Color::Accent,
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
    Hashing, // reading every file's sha256 ("verifying" when installing)
    Packing, // writing the archive ("installing": moving files into place)
}

/// What the work is: packing a package (-b) or installing one (-i). The map
/// looks the same; only the words change.
#[derive(Clone, Copy, PartialEq)]
pub enum Mode {
    Build,
    Install,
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
    pub layout: Layout,   // the map's picture, fixed for this package
    pub mode: Mode,
}

impl Work {
    /// `name` picks the map's picture, so each package always looks the same.
    pub fn new(sizes: Vec<u64>, name: &str, mode: Mode) -> Work {
        let mut starts = Vec::with_capacity(sizes.len());
        let mut total = 0;
        for s in &sizes {
            starts.push(total);
            total += s;
        }
        let hashed = vec![0; sizes.len()];
        let layout = Layout::new(total, map::seed(name));
        Work { total, starts, sizes, hashed, packed: 0, jobs: 1, layout, mode }
    }

    pub fn hashed_total(&self) -> u64 {
        self.hashed.iter().sum()
    }

    /// How many bytes between a and b are hashed. A file is hashed from its
    /// start, so file i's hashed bytes are starts[i] .. starts[i] + hashed[i].
    pub fn hashed_in(&self, a: u64, b: u64) -> u64 {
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
    console: bool,   // the Linux console (TERM=linux): 16 colours, a small font
    width: usize,    // terminal columns
    style: Style,
    halves: bool, // two squares per text cell with ▀, as in the mockup
    tick: usize,         // frames drawn so far, to step the spinner
    frame_gap: Option<Duration>, // PWPM_FRAME_MS, for testing: overrides both
    gap: Duration,               // time between frames for the current step
    last_draw: Option<Instant>,
    drawn: usize,       // how many lines the live block takes right now
    shown: Vec<String>, // what those lines say, to redraw only what changed
    last_content: Vec<String>, // the last frame before the spinner went in
}

impl Ui {
    pub fn new(style: Style) -> Ui {
        let live = io::stdout().is_terminal() && std::env::var_os("NO_COLOR").is_none();
        let truecolor = matches!(std::env::var("COLORTERM").as_deref(), Ok("truecolor") | Ok("24bit"));
        let width = terminal_size::terminal_size().map(|(w, _)| w.0 as usize).unwrap_or(80);
        // The Linux console has 16 colours and a font without most block and
        // line characters: plain colours, and the classic [####----] bar.
        let console = std::env::var("TERM").is_ok_and(|t| t == "linux");
        let style = if console && style == Style::Map { Style::Classic } else { style };
        // The map needs about 44 columns; narrower terminals get bars.
        let style = if style == Style::Map && width < MAP_W + 4 { Style::Bars } else { style };
        // JetBrains' terminal draws ▀ from the font, with gaps around it.
        // There, each square gets a whole cell instead.
        // PWPM_FRAME_MS=N sets the time between frames, for measuring what drawing costs.
        let frame_gap = std::env::var("PWPM_FRAME_MS")
            .ok()
            .and_then(|v| v.parse().ok())
            .map(Duration::from_millis);
        let halves = !std::env::var("TERMINAL_EMULATOR").is_ok_and(|t| t.contains("JetBrains"));
        Ui { live, truecolor, console, width, style, halves, tick: 0, frame_gap, gap: FRAME, last_draw: None, drawn: 0, shown: Vec::new(), last_content: Vec::new() }
    }

    // ---------- colour ----------

    /// Wrap text in a colour, or leave it plain when we're not on a terminal.
    pub fn paint(&self, color: Color, text: &str) -> String {
        if !self.live {
            return text.to_string();
        }
        format!("{}{text}\x1b[0m", self.fg(color))
    }

    /// Like paint, but bold.
    fn bold(&self, color: Color, text: &str) -> String {
        if !self.live {
            return text.to_string();
        }
        format!("\x1b[1m{}{text}\x1b[0m", self.fg(color))
    }

    fn fg(&self, c: Color) -> String {
        if self.console {
            return format!("\x1b[{}m", c.basic());
        }
        let (r, g, b, i) = c.rgb();
        if self.truecolor { format!("\x1b[38;2;{r};{g};{b}m") } else { format!("\x1b[38;5;{i}m") }
    }

    fn bg(&self, c: Color) -> String {
        if self.console {
            return format!("\x1b[{}m", c.basic() + 10);
        }
        let (r, g, b, i) = c.rgb();
        if self.truecolor { format!("\x1b[48;2;{r};{g};{b}m") } else { format!("\x1b[48;5;{i}m") }
    }

    // ---------- steps ----------

    /// Start timing a new step.
    pub fn begin(&mut self) {
        self.tick = 0;
        self.last_draw = None;
    }

    /// A step with no known total: "⠹ label · detail".
    pub fn spin(&mut self, label: &str, detail: &str) {
        self.gap = self.frame_gap.unwrap_or(FRAME);
        if !self.may_draw() {
            return;
        }
        let text = format!("{label} · {detail}");
        let line = format!("{} {}", self.spinner(), self.paint(Color::Dim, &fit(&text, self.width.saturating_sub(3))));
        self.show(vec![line]);
    }

    /// A step with a known total, drawn in the chosen style.
    pub fn work(&mut self, phase: Phase, item: &str, w: &Work) {
        let gap = if phase == Phase::Packing { PACK_FRAME } else { FRAME };
        self.gap = self.frame_gap.unwrap_or(gap);
        if !self.may_draw() {
            return;
        }
        let verb = match (w.mode, phase) {
            (Mode::Build, Phase::Hashing) => "hashing",
            (Mode::Build, Phase::Packing) => "packing",
            (Mode::Install, Phase::Hashing) => "verifying",
            (Mode::Install, Phase::Packing) => "installing",
        };
        let done = match phase {
            Phase::Hashing => w.hashed_total(),
            Phase::Packing => w.packed,
        };
        let lines = match self.style {
            Style::Map => self.map_block(verb, item, done, w),
            _ => vec![self.bar_line(verb, item, done, w.total)],
        };
        self.show(lines);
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

    /// Header, grid, legend and scale, laid out as in the mockup:
    ///   ⠹ hashing · usr/lib/libfoo.so  8 jobs   47%
    ///   (the grid)
    ///   █ system  █ hashed  █ packed  █ free
    ///   1 square = 5 MiB · 38 squares
    fn map_block(&self, verb: &str, item: &str, done: u64, w: &Work) -> Vec<String> {
        // Header: the item is cut so "verb · item" fits in 33 columns, then
        // padded to 34, then the percentage in 4: 40 wide, like the grid.
        let jobs = if (verb == "hashing" || verb == "verifying") && w.jobs > 1 { format!("  {} jobs", w.jobs) } else { String::new() };
        let item = fit(&format!("{item}{jobs}"), 33 - verb.chars().count() - 3);
        let left = verb.chars().count() + 3 + item.chars().count();
        let mut lines = vec![format!(
            "{} {}{}{}{}",
            self.spinner(),
            self.bold(Color::Accent, verb),
            format_args!(" · {item}"),
            " ".repeat(34usize.saturating_sub(left).max(1)),
            self.paint(Color::Dim, &format!("{:>4}", pct(done, w.total)))
        )];
        lines.extend(self.grid(w));
        let key = |c: Color, t: &str| format!("{} {t}  ", self.paint(c, "█"));
        lines.push(format!(
            "{}{}{}{}",
            key(Color::System, "system"),
            key(Color::Hashed, if w.mode == Mode::Build { "hashed" } else { "verified" }),
            key(Color::Accent, if w.mode == Mode::Build { "packed" } else { "installed" }),
            key(Color::Free, "free")
        ));
        let l = &w.layout;
        lines.push(self.paint(
            Color::Dim,
            &format!("1 square = {} MiB · {} squares", unit_str(l.unit), l.squares),
        ));
        lines
    }

    /// The grid. Normally two rows of squares share one line of text: '▀' with
    /// the top square as its colour and the bottom one as the background, as
    /// in the mockup. In JetBrains' terminal each square is a whole cell.
    /// Colour codes are only sent when a colour changes, to keep frames small.
    fn grid(&self, w: &Work) -> Vec<String> {
        let cells = w.layout.cells(w);
        let rows: Vec<&[Cell]> = cells.chunks(MAP_W).collect();
        let mut out = Vec::new();
        if self.halves {
            for pair in rows.chunks(2) {
                let mut line = String::new();
                let mut last = None;
                // zip walks the top row and the bottom row side by side
                for (&t, &b) in pair[0].iter().zip(pair[1]) {
                    let (top, bottom) = (Color::of(t), Color::of(b));
                    if last != Some((top, bottom)) {
                        line.push_str(&self.fg(top));
                        line.push_str(&self.bg(bottom));
                        last = Some((top, bottom));
                    }
                    line.push('▀');
                }
                line.push_str("\x1b[0m");
                out.push(line);
            }
        } else {
            for row in rows {
                let mut line = String::new();
                let mut last = None;
                for &cell in row {
                    let c = Color::of(cell);
                    if last != Some(c) {
                        line.push_str(&self.bg(c));
                        last = Some(c);
                    }
                    line.push(' ');
                }
                line.push_str("\x1b[0m");
                out.push(line);
            }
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

    /// Too soon after the last frame? Then don't even build the next one.
    fn may_draw(&self) -> bool {
        self.live && self.last_draw.is_none_or(|t| t.elapsed() >= self.gap)
    }

    /// Draw `lines` (built with SPIN_MARK where the spinner goes), but only if
    /// something visible changed: the percentage, a square, a file name. Like
    /// apt, nothing changed means no frame at all, except once a second, so
    /// the spinner shows pwpm is still alive.
    fn show(&mut self, mut lines: Vec<String>) {
        let unchanged = lines == self.last_content;
        let alive = self.last_draw.is_none_or(|t| t.elapsed() >= HEARTBEAT);
        if unchanged && !alive {
            return;
        }
        self.last_content = lines.clone();
        self.last_draw = Some(Instant::now());
        self.tick += 1;
        // The console's font has no braille: a plain | / - \\ there
        let glyph = if self.console {
            ['|', '/', '-', '\\'][self.tick % 4].to_string()
        } else {
            SPIN[self.tick % SPIN.len()].to_string()
        };
        if let Some(first) = lines.first_mut() {
            *first = first.replacen(SPIN_MARK, &glyph, 1);
        }
        self.frame(&lines);
    }

    /// A placeholder where the spinner goes; show() puts the real one in.
    fn spinner(&self) -> String {
        self.paint(Color::Accent, SPIN_MARK)
    }

    /// Draw the live block over the previous one. If it has the same number
    /// of lines, only the lines that changed are rewritten: usually just the
    /// spinner and a row or two of squares, so a frame stays small.
    fn frame(&mut self, lines: &[String]) {
        let mut s = String::new();
        if self.drawn > 1 {
            s.push_str(&format!("\x1b[{}A", self.drawn - 1)); // up to the block's first line
        }
        if lines.len() == self.shown.len() {
            for (i, line) in lines.iter().enumerate() {
                if i > 0 {
                    s.push('\n');
                }
                if *line != self.shown[i] {
                    s.push_str("\r\x1b[2K"); // clear this line, then draw it
                    s.push_str(line);
                }
            }
            // The cursor has to end at the end of the last line, as after a full draw.
            s.push_str(&format!("\r\x1b[{}C", visible_len(&lines[lines.len() - 1]).max(1)));
        } else {
            s.push_str("\r\x1b[J"); // clear everything below, then draw it all
            s.push_str(&lines.join("\n"));
        }
        // Synchronized output: the terminal shows the frame only once it's all
        // there, so the cursor never flashes at the top of the map mid-redraw.
        // Terminals that don't know these codes ignore them.
        let s = format!("\x1b[?2026h{s}\x1b[?2026l");
        let mut out = io::stdout();
        let _ = out.write_all(s.as_bytes());
        let _ = out.flush();
        self.drawn = lines.len();
        self.shown = lines.to_vec();
    }

    fn clear(&mut self) {
        if self.live && self.drawn > 0 {
            self.shown.clear(); // force a full redraw: clears the whole block
            self.frame(&[String::new()]);
            let _ = io::stdout().write_all(b"\r");
            self.drawn = 0;
            self.shown.clear();
            self.last_content.clear();
        }
    }
}

fn unit_str(u: f64) -> String {
    if u < 1.0 { format!("{u}") } else { format!("{u:.0}") }
}

fn pct(done: u64, total: u64) -> String {
    // checked_div gives None when total is 0 (nothing to do counts as 100%)
    let p = (done * 100).checked_div(total).unwrap_or(100).min(100);
    format!("{p}%")
}

/// How many columns a line takes on screen: its characters minus colour codes.
fn visible_len(line: &str) -> usize {
    let mut n = 0;
    let mut in_code = false;
    for c in line.chars() {
        match (in_code, c) {
            (false, '\x1b') => in_code = true,
            (true, 'm') => in_code = false,
            (false, _) => n += 1,
            _ => {}
        }
    }
    n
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
