//! C bridge between Ash and the Numbat calculator.
//!
//! One `AshCalc` owns one Numbat context. It is not thread-safe: Swift uses it
//! from the main thread only. Currency rates are baked into the context when it
//! is created, so refreshing rates means creating a new context and freeing the
//! old one. Numbat's own rate fetching is compiled out; Ash downloads the ECB
//! feed itself and passes the XML in.

use std::collections::HashSet;
use std::ffi::{CStr, CString, c_char};
use std::panic::{AssertUnwindSafe, catch_unwind};

use numbat::markup::plain_text_format;
use numbat::module_importer::{BuiltinModuleImporter, ModuleImporter};
use numbat::pretty_print::FormatOptions;
use numbat::resolver::CodeSource;
use numbat::value::Value;
use numbat::{Context, InterpreterResult};

pub struct AshCalc {
    /// Never evaluated against directly: Numbat keeps the source of every
    /// input it sees, so each evaluation runs on a copy and memory stays flat
    /// however many keystrokes Ash handles.
    base: Context,
    format: FormatOptions,
    /// Every function the prelude defines except `BOUNDED` ones.
    refused_functions: HashSet<String>,
}

/// Creates a calculator. `rates_xml` is the ECB `eurofxref-daily.xml` body, or
/// null when no rates are available yet (currencies then stay undefined).
/// Returns null only if Numbat's prelude fails to load.
///
/// # Safety
/// `rates_xml` must be null or a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ash_calc_new(rates_xml: *const c_char) -> *mut AshCalc {
    let rates = unsafe { opt_str(rates_xml) };
    catch_unwind(|| new_calc(rates))
        .ok()
        .flatten()
        .map_or(std::ptr::null_mut(), |c| Box::into_raw(Box::new(c)))
}

/// Evaluates one expression. Returns the formatted result, or null when the
/// input is not a calculation Ash should show (errors, definitions, a bare
/// number). Free the result with `ash_string_free`.
///
/// # Safety
/// `calc` must come from `ash_calc_new`; `input` must be a valid C string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ash_calc_eval(calc: *mut AshCalc, input: *const c_char) -> *mut c_char {
    let (Some(calc), Some(input)) = (unsafe { calc.as_mut() }, unsafe { opt_str(input) }) else {
        return std::ptr::null_mut();
    };
    catch_unwind(AssertUnwindSafe(|| calc.eval(input)))
        .ok()
        .flatten()
        .and_then(|s| CString::new(s).ok())
        .map_or(std::ptr::null_mut(), CString::into_raw)
}

/// # Safety
/// `calc` must be null or come from `ash_calc_new`, and not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ash_calc_free(calc: *mut AshCalc) {
    if !calc.is_null() {
        drop(unsafe { Box::from_raw(calc) });
    }
}

/// # Safety
/// `s` must be null or a string returned by `ash_calc_eval`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ash_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(unsafe { CString::from_raw(s) });
    }
}

unsafe fn opt_str<'a>(p: *const c_char) -> Option<&'a str> {
    if p.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(p) }.to_str().ok()
}

fn new_calc(rates_xml: Option<&str>) -> Option<AshCalc> {
    let mut ctx = Context::new(BuiltinModuleImporter::default());
    let _ = ctx.interpret("use prelude", CodeSource::Internal).ok()?;
    if let Some(module) = rates_xml.and_then(currency_module) {
        // A bad feed must not take the rest of the calculator down with it.
        let _ = ctx.interpret(&module, CodeSource::Internal);
    }
    // Full double precision: the shown result is rounded afterwards, by
    // round_money and tidy_number, from the true digits.
    let format = FormatOptions {
        digit_separator: ",".into(),
        digit_grouping_threshold: 5,
        significant_digits: 15,
        ..FormatOptions::default()
    };
    let refused_functions = ctx.function_names().map(|f| f.to_string()).filter(|f| !BOUNDED.contains(&f.as_str())).collect();
    Some(AshCalc { base: ctx, format, refused_functions })
}

/// Numbat's own `units::currencies` module, with each `exchange_rate("XYZ")`
/// call replaced by the rate from the feed, plus currencies pegged to the US
/// dollar that the ECB does not publish. Rates are constants in the resulting
/// context, which is why a refresh builds a new context.
fn currency_module(xml: &str) -> Option<String> {
    let rates = numbat_exchange_rates::parse_exchange_rates(xml)?;
    let path = numbat::resolver::ModulePath(vec!["units".into(), "currencies".into()]);
    let (mut src, _) = BuiltinModuleImporter::default().import(&path)?;
    for (code, rate) in &rates {
        src = src.replace(&format!("exchange_rate(\"{code}\")"), &format!("{rate:?}"));
    }
    if rates.contains_key("USD") {
        for (name, code, per_dollar) in PEGGED {
            let lower = code.to_lowercase();
            src.push_str(&format!(
                "\n@name(\"{name}\")\n@aliases({code}: short, {lower})\nunit {lower}_currency: Money = dollar / {per_dollar}\n"
            ));
        }
    }
    Some(src)
}

/// Official fixed pegs: units of the currency per US dollar.
const PEGGED: &[(&str, &str, f64)] = &[
    ("UAE dirham", "AED", 3.6725),
    ("Saudi riyal", "SAR", 3.75),
    ("Qatari riyal", "QAR", 3.64),
    ("Bahraini dinar", "BHD", 0.376),
    ("Omani rial", "OMR", 0.3845),
    ("Jordanian dinar", "JOD", 0.709),
];

/// Display symbols Numbat prints for money, and how many decimals to show.
fn currency_decimals(unit: &str) -> Option<usize> {
    const ZERO: &[&str] = &["¥", "JPY", "₩", "KRW", "Rp", "IDR", "ISK", "HUF", "Ft"];
    const TWO: &[&str] = &[
        "€", "$", "£", "CNY", "AUD", "CAD", "CHF", "BGN", "CZK", "PLN", "RON", "TRY", "BRL",
        "HKD", "INR", "MYR", "NZD", "PHP", "SGD", "THB", "DKK", "SEK", "NOK", "ILS", "ZAR",
        "AED", "SAR", "QAR", "JOD",
    ];
    const THREE: &[&str] = &["BHD", "OMR"];
    if ZERO.contains(&unit) {
        Some(0)
    } else if TWO.contains(&unit) {
        Some(2)
    } else if THREE.contains(&unit) {
        Some(3)
    } else {
        None
    }
}

/// Words Ash will not evaluate: definitions, whose state is thrown away anyway.
const REFUSED: &[&str] = &["let", "fn", "unit", "dimension", "use", "struct"];

/// The only functions Ash evaluates. Evaluation runs on the main thread and
/// Numbat has no time limit, so everything else is refused: some prelude
/// functions recurse until their input settles, and NaN never does
/// (`gcd(1, ln(-1))` spins forever), others build lists (`range(1, 1e9)`).
/// These are all a fixed amount of arithmetic.
const BOUNDED: &[&str] = &[
    "abs", "sqrt", "cbrt", "sqr", "exp", "ln", "log", "log10", "log2", "sin", "cos", "tan", "asin", "acos",
    "atan", "atan2", "sinh", "cosh", "tanh", "asinh", "acosh", "atanh", "round", "floor", "ceil", "trunc",
    "fract", "mod", "gamma", "factorial", "hypot2", "hypot3",
];

impl AshCalc {
    fn eval(&self, raw: &str) -> Option<String> {
        let raw = raw.trim();
        if raw.len() > 256 {
            return None;
        }
        let typed = arithmetic(raw)?;
        if !worth_evaluating(&typed) {
            return None;
        }
        let (input, suffix) = normalize(&typed);
        if self.calls_refused_function(&input) {
            return None;
        }
        let mut ctx = self.base.clone();
        let (statements, result) = ctx.interpret(&input, CodeSource::Text).ok()?;
        let [statement] = statements.as_slice() else {
            return None;
        };
        // Numbers and measurements only: no dates, strings, lists or functions.
        let InterpreterResult::Value(Value::Quantity(quantity)) = &result else {
            return None;
        };
        let markup = result.to_markup(Some(statement), ctx.dimension_registry(), false, false, &self.format);
        let mut out = plain_text_format(&markup, false).trim().to_string();
        if out.is_empty() || out.contains("NaN") || out.contains("inf") {
            return None;
        }
        // Money rounds to cents. Measurements round to six significant digits
        // (72 °F = 22.2222 °C) and plain numbers to ten (1/3 = 0.3333333333),
        // but never drop a digit before the decimal point.
        if let Some(money) = round_money(&out) {
            out = money;
        } else {
            let measured = !quantity.unit().is_scalar() || suffix.is_some();
            out = tidy_number(&out, if measured { 6 } else { 10 }, suffix.is_some());
        }
        if let Some(suffix) = suffix {
            out.push_str(suffix);
        }
        // "42" → "42" tells the user nothing.
        (out != typed && out.replace(',', "") != typed.replace(',', "")).then_some(out)
    }
}

impl AshCalc {
    /// Names starting with `_` are the prelude's private helpers, which
    /// `function_names` leaves out; some of them loop too (`_poisson(-1, 1)`).
    fn calls_refused_function(&self, input: &str) -> bool {
        input
            .split(|c: char| !(c.is_alphanumeric() || c == '_'))
            .any(|w| w.starts_with('_') || self.refused_functions.contains(w))
    }
}

fn worth_evaluating(input: &str) -> bool {
    if input.is_empty() || input.len() > 256 || !input.chars().any(|c| c.is_ascii_digit()) {
        return false;
    }
    // Strings never give a number, and a format width ("{(1):>999999999}")
    // pads to gigabytes.
    if input.contains(['@', '"']) || (input.contains('=') && !input.contains("==")) || looks_like_date(input) {
        return false;
    }
    let words: Vec<&str> = input.split(|c: char| !(c.is_alphanumeric() || c == '_')).collect();
    if words.iter().any(|word| REFUSED.contains(word)) {
        return false;
    }
    // Something has to happen: "3d" or "5 km" alone would only be restated.
    input.contains(|c: char| "+-*/^×÷%!(".contains(c)) || words.iter().any(|w| ["to", "in", "of", "x"].contains(w))
}

/// Rewrites the ways people type plain arithmetic into what Numbat reads:
/// "8x9", "8·9", "8−9", "8*9=", "2(3+4)", "1 000 * 3", "10 % 3". Returns None
/// when the input could only give a wrong answer.
fn arithmetic(raw: &str) -> Option<String> {
    let mut s: String = raw
        .chars()
        .map(|c| match c {
            '·' | '⋅' | '∗' | '＊' => '*',
            '−' => '-',
            c => c,
        })
        .collect();
    // "8*9=", the = from a pocket calculator. "2+2=4" and "==" are not that.
    if let Some(body) = s.strip_suffix('=')
        && !body.ends_with('=')
    {
        s = body.trim_end().to_string();
    }
    let s = join_spaced_thousands(&s)?;
    modulo(&implicit_multiplication(&times_x(&s)))
}

/// "1 000 000" → "1000000". Numbat reads a number, a space and a number as
/// a product ("1 000" is 1 × 000 = 0), so anything else of that shape is
/// refused rather than shown as a confident wrong answer.
fn join_spaced_thousands(s: &str) -> Option<String> {
    let c: Vec<char> = s.chars().collect();
    let run_end = |mut e: usize| {
        while e < c.len() && c[e].is_ascii_digit() {
            e += 1;
        }
        e
    };
    let mut out = String::with_capacity(s.len());
    let mut i = 0;
    while i < c.len() {
        if !c[i].is_ascii_digit() {
            out.push(c[i]);
            i += 1;
            continue;
        }
        let first_end = run_end(i);
        let mut end = first_end;
        let mut groups: Vec<(usize, usize)> = vec![];
        loop {
            let mut next = end;
            while next < c.len() && c[next].is_whitespace() {
                next += 1;
            }
            if next == end || next >= c.len() || !c[next].is_ascii_digit() {
                break;
            }
            let group_end = run_end(next);
            let after_word_or_decimal = i > 0 && (c[i - 1] == '.' || c[i - 1].is_alphabetic() || c[i - 1] == '_');
            if next - end != 1 || group_end - next != 3 || first_end - i > 3 || after_word_or_decimal {
                return None;
            }
            groups.push((next, group_end));
            end = group_end;
        }
        out.extend(&c[i..first_end]);
        for (start, stop) in groups {
            out.extend(&c[start..stop]);
        }
        i = end;
    }
    Some(out)
}

/// Where the number token ending at `last` starts, and whether it is really
/// the tail of a name such as `log10` rather than a number.
fn number_start(b: &[char], last: usize) -> (usize, bool) {
    let mut start = last;
    while start > 0 && (b[start - 1].is_ascii_alphanumeric() || b[start - 1] == '_' || b[start - 1] == '.') {
        start -= 1;
    }
    (start, b[start].is_alphabetic() || b[start] == '_')
}

/// "8x9", "8 X 9", "1920x1080" → multiplication, between numbers only.
/// "0x10" stays hexadecimal.
fn times_x(s: &str) -> String {
    let b: Vec<char> = s.chars().collect();
    let mut out = String::with_capacity(s.len());
    for (i, &c) in b.iter().enumerate() {
        let is_times = (c == 'x' || c == 'X') && {
            let before = b[..i].iter().rposition(|c| !c.is_whitespace());
            let after = b[i + 1..].iter().position(|c| !c.is_whitespace()).map(|p| p + i + 1);
            match (before, after) {
                (Some(p), Some(n)) if b[p].is_ascii_digit() && (b[n].is_ascii_digit() || b[n] == '.') => {
                    let (start, is_name) = number_start(&b, p);
                    let hex = p + 1 == i && start == p && b[p] == '0';
                    !is_name && !hex
                }
                _ => false,
            }
        };
        out.push(if is_times { '*' } else { c });
    }
    out
}

/// "2(3+4)" and "(8)(9)": Numbat would try to call the number.
/// "sqrt(16)" and "log10(100)" are calls and stay as they are.
fn implicit_multiplication(s: &str) -> String {
    let b: Vec<char> = s.chars().collect();
    let mut out = String::with_capacity(s.len() + 2);
    for (i, &c) in b.iter().enumerate() {
        if c == '(' && i > 0 && (b[i - 1] == ')' || (b[i - 1].is_ascii_digit() && !number_start(&b, i - 1).1)) {
            out.push('*');
        }
        out.push(c);
    }
    out
}

/// "10 % 3" → mod(10, 3): between two numbers, % is the remainder, as Google
/// reads it. "20% of 50", "200 + 15%" and "15% * 200" stay percentages.
/// `mod(…)` binds tighter than `%` would, so the rewrite happens only where
/// nothing around it binds tighter than + and -; anything else, such as
/// `3*10%4` or `2^10 % 3`, gets no answer rather than a wrong one.
fn modulo(s: &str) -> Option<String> {
    let mut b: Vec<char> = s.chars().collect();
    let mut from = 0;
    while let Some(at) = b[from..].iter().position(|&c| c == '%').map(|p| p + from) {
        from = at + 1;
        let is_num = |c: char| c.is_ascii_digit() || c == '.';
        let Some(left_end) = b[..at].iter().rposition(|c| !c.is_whitespace()) else { continue };
        let Some(right_start) = b[at + 1..].iter().position(|c| !c.is_whitespace()).map(|p| p + at + 1) else { continue };
        // "10. % 3" and "10 % .3" are numbers too, not percentages.
        if !is_num(b[left_end]) || !is_num(b[right_start]) {
            continue; // a percentage
        }
        let mut left_start = left_end;
        while left_start > 0 && is_num(b[left_start - 1]) {
            left_start -= 1;
        }
        let mut right_end = right_start;
        while right_end < b.len() && is_num(b[right_end]) {
            right_end += 1;
        }
        let before = b[..left_start].iter().rposition(|c| !c.is_whitespace());
        let after = b[right_end..].iter().position(|c| !c.is_whitespace()).map(|p| p + right_end);
        let before_ok = match before {
            None => true,
            Some(i) if b[i] == '(' => true,
            // A plus or minus that adds or subtracts, not a sign on the left number.
            Some(i) if b[i] == '+' || b[i] == '-' => b[..i].iter().rev().find(|c| !c.is_whitespace()).is_some_and(|c| c.is_alphanumeric() || *c == ')'),
            Some(_) => false,
        };
        let after_ok = after.is_none_or(|i| matches!(b[i], ')' | '+' | '-'));
        if !before_ok || !after_ok {
            return None;
        }
        let left: String = b[left_start..=left_end].iter().collect();
        let right: String = b[right_start..right_end].iter().collect();
        let call: Vec<char> = format!("mod({left}, {right})").chars().collect();
        from = left_start + call.len();
        b.splice(left_start..right_end, call);
    }
    Some(b.into_iter().collect())
}

/// "2024-01-01" is a date, not 2022.
fn looks_like_date(s: &str) -> bool {
    s.as_bytes().windows(10).any(|w| {
        w[4] == b'-' && w[7] == b'-' && w.iter().enumerate().all(|(i, c)| i == 4 || i == 7 || c.is_ascii_digit())
    })
}

/// Rewrites the ways people type calculations into Numbat syntax. Returns the
/// rewritten input and a unit to append to the result (temperature functions
/// return bare numbers).
fn normalize(input: &str) -> (String, Option<&'static str>) {
    let mut s = strip_thousands_commas(input);
    s = currency_after_number(&s);
    s = unit_spellings(&s);
    s = s.replace("% of ", "% * ");
    s = percent_change(&s);
    // "100 usd in eur": Numbat reads `in` as inches.
    if !s.contains(" to ") && !s.contains("->") {
        if let Some(i) = s.rfind(" in ") {
            s.replace_range(i..i + 4, " to ");
        }
    }
    if let Some(t) = temperature(&s) {
        return t;
    }
    (s, None)
}

/// "$100" → "100 $": Numbat wants the symbol after the number.
fn currency_after_number(s: &str) -> String {
    let chars: Vec<char> = s.chars().collect();
    let mut out = String::with_capacity(s.len() + 2);
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        if "$€£¥".contains(c) && chars.get(i + 1).is_some_and(char::is_ascii_digit) {
            let mut end = i + 1;
            while end < chars.len() && (chars[end].is_ascii_digit() || chars[end] == '.') {
                end += 1;
            }
            out.extend(&chars[i + 1..end]);
            out.push(' ');
            out.push(c);
            i = end;
        } else {
            out.push(c);
            i += 1;
        }
    }
    out
}

/// People type data and mass units in any case: "1 gb in mb" means
/// gigabytes, and "100 mbps" means megabits, not millibits.
fn unit_spellings(s: &str) -> String {
    const MAP: &[(&str, &str)] = &[
        ("kb", "kB"), ("KB", "kB"), ("mb", "MB"), ("gb", "GB"), ("tb", "TB"), ("pb", "PB"),
        ("mbps", "Mbps"), ("MBPS", "Mbps"), ("gbps", "Gbps"), ("GBPS", "Gbps"), ("KBPS", "kbps"),
        ("KG", "kg"), ("Kg", "kg"), ("KM", "km"), ("Km", "km"), ("LBS", "lbs"), ("Lbs", "lbs"),
    ];
    let mut out = String::with_capacity(s.len());
    let mut word = String::new();
    let flush = |word: &mut String, out: &mut String| {
        let mapped = MAP.iter().find(|(from, _)| *from == word.as_str()).map_or(word.as_str(), |(_, to)| *to);
        out.push_str(mapped);
        word.clear();
    };
    for c in s.chars() {
        if c.is_ascii_alphabetic() {
            word.push(c);
        } else {
            flush(&mut word, &mut out);
            out.push(c);
        }
    }
    flush(&mut word, &mut out);
    out
}

/// "200 + 15%" → 230 and "100 - 20%" → 80, as other calculators do.
/// Numbat alone reads it as 200 + 0.15.
fn percent_change(s: &str) -> String {
    let Some(body) = s.trim_end().strip_suffix('%') else { return s.to_string() };
    let Some(op) = body.rfind(['+', '-']) else { return s.to_string() };
    let (lhs, rhs) = (body[..op].trim(), body[op + 1..].trim());
    if lhs.is_empty() || rhs.is_empty() || !rhs.chars().all(|c| c.is_ascii_digit() || c == '.') {
        return s.to_string();
    }
    format!("({lhs}) * (1 {} {rhs} / 100)", &body[op..op + 1])
}

/// Numbat prints "100.0 °C", "3.15569e+7 s" and, for 32 °F, "5.68434e-14 °C".
/// Rewrites the leading number plainly: no trailing zeros, no scientific
/// notation between a millionth and a quadrillion, and the float noise of
/// temperature offsets rounded away.
fn tidy_number(out: &str, significant: usize, temperature: bool) -> String {
    let (num, rest) = out.split_once(' ').unwrap_or((out, ""));
    let Ok(mut value) = num.replace(',', "").parse::<f64>() else { return out.to_string() };
    if temperature {
        value = (value * 1e4).round() / 1e4;
    }
    if value != 0.0 && !(1e-6..1e15).contains(&value.abs()) {
        return out.to_string();
    }
    let magnitude = if value == 0.0 { 0 } else { value.abs().log10().floor() as i32 };
    let decimals = (significant as i32 - 1 - magnitude).max(0) as usize;
    let mut text = format!("{value:.decimals$}");
    if text.contains('.') {
        text = text.trim_end_matches('0').trim_end_matches('.').to_string();
    }
    if text == "-0" {
        text = "0".into();
    }
    let (sign, digits) = text.strip_prefix('-').map_or(("", text.as_str()), |d| ("-", d));
    let (int, frac) = digits.split_once('.').map_or((digits, None), |(i, f)| (i, Some(f)));
    let int = if int.len() >= 5 { group_thousands(int) } else { int.to_string() };
    let number = match frac {
        Some(f) => format!("{sign}{int}.{f}"),
        None => format!("{sign}{int}"),
    };
    if rest.is_empty() { number } else { format!("{number} {rest}") }
}

fn group_thousands(digits: &str) -> String {
    let mut grouped = String::with_capacity(digits.len() + digits.len() / 3);
    for (i, c) in digits.chars().enumerate() {
        if i > 0 && (digits.len() - i) % 3 == 0 {
            grouped.push(',');
        }
        grouped.push(c);
    }
    grouped
}

/// "1,000,000" → "1000000", but leaves `max(1, 2)` alone.
fn strip_thousands_commas(s: &str) -> String {
    if s.contains('(') {
        return s.to_string();
    }
    let b: Vec<char> = s.chars().collect();
    let mut out = String::with_capacity(s.len());
    for (i, &c) in b.iter().enumerate() {
        let grouped = c == ','
            && i > 0
            && b[i - 1].is_ascii_digit()
            && b.len() >= i + 4
            && b[i + 1..i + 4].iter().all(char::is_ascii_digit)
            && b.get(i + 4).is_none_or(|n| !n.is_ascii_digit());
        if !grouped {
            out.push(c);
        }
    }
    out
}

/// "72f to c", "72 °F in celsius" → Numbat's `72 °F -> °C`, shown with "°C".
fn temperature(s: &str) -> Option<(String, Option<&'static str>)> {
    let (lhs, rhs) = s
        .rsplit_once(" to ")
        .or_else(|| s.rsplit_once("->"))?;
    let target = match rhs.trim().to_lowercase().as_str() {
        "c" | "°c" | "celsius" => ("°C", Some(" °C")),
        "f" | "°f" | "fahrenheit" => ("°F", Some(" °F")),
        "k" | "kelvin" => ("K", None),
        _ => return None,
    };
    let lhs = lhs.trim();
    let split = lhs.find(|c: char| !(c.is_ascii_digit() || c == '.' || c == '-'))?;
    let (num, unit) = lhs.split_at(split);
    if num.is_empty() || num.parse::<f64>().is_err() {
        return None;
    }
    let source = match unit.trim().to_lowercase().as_str() {
        "c" | "°c" | "celsius" => "°C",
        "f" | "°f" | "fahrenheit" => "°F",
        "k" | "kelvin" => "K",
        _ => return None,
    };
    Some((format!("{num} {source} -> {}", target.0), target.1))
}

/// "89.56560681 €" → "89.57 €". Money gets the decimals its currency uses.
fn round_money(out: &str) -> Option<String> {
    let (num, unit) = out.rsplit_once(' ')?;
    let decimals = currency_decimals(unit)?;
    let value: f64 = num.replace(',', "").parse().ok()?;
    let fixed = format!("{value:.decimals$}");
    let (int, frac) = fixed.split_once('.').map_or((fixed.as_str(), None), |(i, f)| (i, Some(f)));
    let (sign, digits) = int.strip_prefix('-').map_or(("", int), |d| ("-", d));
    let grouped = group_thousands(digits);
    Some(match frac {
        Some(f) => format!("{sign}{grouped}.{f} {unit}"),
        None => format!("{sign}{grouped} {unit}"),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const RATES: &str = r#"<gesmes:Envelope><Cube><Cube time="2026-11-06">
        <Cube currency="USD" rate="1.10"/><Cube currency="GBP" rate="0.85"/>
        <Cube currency="JPY" rate="160.0"/></Cube></Cube></gesmes:Envelope>"#;

    fn eval(calc: &mut AshCalc, s: &str) -> Option<String> {
        calc.eval(s)
    }

    #[test]
    fn arithmetic_units_and_currency() {
        let mut c = new_calc(Some(RATES)).unwrap();
        assert_eq!(eval(&mut c, "2 + 2").as_deref(), Some("4"));
        assert_eq!(eval(&mut c, "7/2").as_deref(), Some("3.5"));
        assert_eq!(eval(&mut c, "5 km to m").as_deref(), Some("5000 m"));
        assert_eq!(eval(&mut c, "110 USD to EUR").as_deref(), Some("100.00 €"));
        assert_eq!(eval(&mut c, "100 eur -> usd").as_deref(), Some("110.00 $"));
    }

    #[test]
    fn natural_phrasing() {
        let mut c = new_calc(Some(RATES)).unwrap();
        let cases = [
            ("100 usd in eur", "90.91 €"),
            ("1 mile in km", "1.60934 km"),
            ("1234567.891 usd to usd", "1,234,567.89 $"),
            ("32f to c", "0 °C"),
            ("212 f to c", "100 °C"),
            ("1 l to ml", "1000 mL"),
            ("200 + 15%", "230"),
            ("100 - 20%", "80"),
            ("1 gb in mb", "1000 MB"),
            ("100 mbps to MB/s", "12.5 MB/s"),
            ("10 KG to lbs", "22.0462 lb"),
            ("$110 to eur", "100.00 €"),
            ("1 year in seconds", "31,556,925 s"),
            ("1 mile in mm", "1,609,344 mm"),
            ("1e12/7", "142,857,142,857"),
            ("123456789.12 usd to eur", "112,233,444.65 €"),
            ("0.1 + 0.2", "0.3"),
            ("10 usd to aed", "36.73 AED"),
            ("20% of 50", "10"),
            ("1,000 * 3", "3000"),
            ("2 x 3", "6"),
            ("72f to c", "22.2222 °C"),
            ("72 °F in celsius", "22.2222 °C"),
            ("1/3", "0.3333333333"),
            ("5 km in miles", "3.10686 mi"),
            ("100 c to f", "212 °F"),
            ("1000000 jpy to eur", "6,250.00 €"),
            ("1 eur to jpy", "160 ¥"),
        ];
        for (q, want) in cases {
            assert_eq!(eval(&mut c, q).as_deref(), Some(want), "{q}");
        }
    }

    #[test]
    fn arithmetic_as_people_type_it() {
        let c = new_calc(None).unwrap();
        let cases = [
            ("8*9", "72"), ("8 * 9", "72"), ("8 *9", "72"), ("8×9", "72"), ("8 × 9", "72"), ("8 x 9", "72"),
            ("8x9", "72"), ("8X9", "72"), ("8 X 9", "72"), ("8x 9", "72"), ("8 x9", "72"), ("2.5x4", "10"),
            ("8·9", "72"), ("8⋅9", "72"), ("8∗9", "72"), ("8＊9", "72"), ("8−9", "-1"),
            ("8*9=", "72"), ("8*9 =", "72"),
            ("2(3+4)", "14"), ("(8)(9)", "72"), ("(2+3)(4)", "20"), ("sqrt(16)(2)", "8"), ("log10(100)", "2"),
            ("1 000 * 3", "3000"), ("10 000 + 5", "10,005"), ("8 * 9 + 1 000", "1072"), ("1 000 000 / 4", "250,000"),
            ("1 000.5 * 2", "2001"),
            ("10 % 3", "1"), ("10%3", "1"), ("2 + 10 % 4", "4"), ("7.5 % 2", "1.5"), ("(10 % 3) * 2", "2"),
            ("100 - 10 % 3", "99"), ("10 % 3 + 1", "2"), ("10 % .3", "0.1"), ("10. % 3", "1"), ("10 % 0.3", "0.1"),
            ("20% of 50", "10"), ("200 + 15%", "230"), ("15% * 200", "30"), ("50%", "0.5"),
            ("0x10 + 0", "16"), ("0x10 * 2", "32"), ("10x10", "100"), ("1920x1080", "2,073,600"),
            ("mod(10, 3)", "1"),
        ];
        for (q, want) in cases {
            assert_eq!(c.eval(q).as_deref(), Some(want), "{q}");
        }
    }

    #[test]
    fn not_arithmetic_or_ambiguous() {
        let c = new_calc(None).unwrap();
        for s in ["8x", "x9", "8x ", "3d", "5 km", "iPhone 15", "iphone 15 pro", "12:30", "2024-01-01", "2+2=4", "1==1",
                  "1 2", "1 2 + 3", "1 0000 + 1", "12 34", "1.5 000", "1 000", "safari", "1Password", "let x = 3",
                  "8 * 9 ==", "4x4 truck", "box 9", "=", "%", "1e3 2",
                  // % as remainder only where nothing binds tighter than + and -.
                  "3*10%4", "2^10 % 3", "-10 % 3", "10 % 2^3", "10 / 4 % 3", "10 % 3!", "10 % 3 km",
                  "3*+10%4", "-+10 % 3", "+10 % 3"] {
            assert_eq!(c.eval(s), None, "{s}");
        }
    }

    #[test]
    fn ignores_non_calculations() {
        let mut c = new_calc(None).unwrap();
        for s in ["", "safari", "42", "2 +", "let x = 3", "1Password", "fn f(x) = 1", "x = 4", "sum(range(1, 1e9))", "now() + 1 day",
                  "3d", "5 km", "2024-01-01", "1000000!", "1c"] {
            assert_eq!(eval(&mut c, s), None, "{s}");
        }
    }

    /// Inputs that once hung (or could hang) the main thread. Each runs in its
    /// own process, because a thread stuck in Numbat cannot be stopped.
    const HANGS: &[&str] = &[
        "gcd(1, NaN)", "gcd(1, ln(-1))", "lcm(1, exp(1000))", "gcd(1, 0/0)", "fibonacci(1e9)", "lucas(1e7)",
        "1e9 // fibonacci", "5 -> fibonacci", "root_newton(sin, cos, 1, 1e-300)", "range(1, 1e9) // sum", "1e300!", "1e15!",
        "1e308!!!!!!!!!!", "factorial(1e15)", "10^10^10^10", "catalan(1e9)", "binom(1e9, 5e8)",
        "gcd(1, 10^400)", "gcd(1, sqrt(-1))", "lcm(2, 1e308*10)", "_poisson(-1,1)", "_linspace_helper(0,1,1e9,0)",
        "\"{(1):>999999999}\"", "\"{(1):.99999999}\"",
    ];

    #[test]
    fn nothing_hangs() {
        let exe = std::env::current_exe().unwrap();
        let deep = format!("{}1{}", "(".repeat(120), ")".repeat(120));
        let mut inputs: Vec<&str> = HANGS.to_vec();
        inputs.push(&deep);
        for input in inputs {
            let mut child = std::process::Command::new(&exe)
                .args(["--exact", "tests::evaluate_one", "--ignored", "--quiet"])
                .env("ASH_EVAL", input)
                .stdout(std::process::Stdio::null())
                .stderr(std::process::Stdio::null())
                .spawn()
                .unwrap();
            let start = std::time::Instant::now();
            let status = loop {
                if let Some(status) = child.try_wait().unwrap() {
                    break Some(status);
                }
                if start.elapsed() > std::time::Duration::from_secs(3) {
                    child.kill().unwrap();
                    break None;
                }
                std::thread::sleep(std::time::Duration::from_millis(10));
            };
            assert!(status.is_some(), "{input} did not finish within 3 s");
            assert!(status.unwrap().success(), "{input} crashed");
        }
    }

    #[test]
    #[ignore = "run by nothing_hangs in a child process"]
    fn evaluate_one() {
        let c = new_calc(None).unwrap();
        let input = std::env::var("ASH_EVAL").unwrap();
        let start = std::time::Instant::now();
        let _ = c.eval(&input);
        assert!(start.elapsed() < std::time::Duration::from_millis(500), "{input} took {:?}", start.elapsed());
    }

    #[test]
    fn functions_beyond_the_bounded_ones_are_refused() {
        let c = new_calc(None).unwrap();
        for s in HANGS {
            assert_eq!(c.eval(s), None, "{s}");
        }
        assert_eq!(c.eval("sqrt(16) + 1").as_deref(), Some("5"));
        assert_eq!(c.eval("mod(10, 3)").as_deref(), Some("1"));
        assert_eq!(c.eval("72 °F in celsius").as_deref(), Some("22.2222 °C"));
    }

    fn stored_sources(ctx: &Context) -> usize {
        (0..).take_while(|&id| ctx.resolver().files.get(id).is_ok()).count()
    }

    #[test]
    fn evaluating_does_not_grow_the_context() {
        let c = new_calc(Some(RATES)).unwrap();
        let before = stored_sources(&c.base);
        for _ in 0..1000 {
            c.eval("12.5 kg to lb");
        }
        assert_eq!(stored_sources(&c.base), before);
        // The copy a single evaluation works on does grow, which is the point.
        let mut copy = c.base.clone();
        let _ = copy.interpret("1 + 1", CodeSource::Text);
        assert_eq!(stored_sources(&copy), before + 1);
    }

    #[test]
    fn currency_without_rates_is_not_a_result() {
        let mut c = new_calc(None).unwrap();
        assert_eq!(eval(&mut c, "10 usd to eur"), None);
    }
}
