///|
/// Errors returned when parsing malformed INI input.
#derive(Eq, Debug)
pub(all) suberror IniError {
  /// A `[section` header was missing its closing `]`.
  UnclosedSection(line~ : Int32)
  /// A section header `[]` had an empty name after trimming whitespace.
  EmptySectionName(line~ : Int32)
  /// Unexpected non-comment characters followed the closing `]` of a section header.
  UnexpectedTrailingChars(line~ : Int32, content~ : String)
  /// A non-empty, non-comment, non-section line did not contain `=`.
  MissingEquals(line~ : Int32, content~ : String)
  /// A `key=value` line had an empty key before `=`.
  EmptyKey(line~ : Int32)
}

///|
pub impl Show for IniError with fn output(self, logger) {
  match self {
    UnclosedSection(line~) =>
      logger.write_string("INI error at line \{line}: unclosed section header")
    EmptySectionName(line~) =>
      logger.write_string("INI error at line \{line}: empty section name")
    UnexpectedTrailingChars(line~, content~) =>
      logger.write_string(
        "INI error at line \{line}: unexpected trailing text '\{content}' after section header",
      )
    MissingEquals(line~, content~) =>
      logger.write_string(
        "INI error at line \{line}: expected 'key = value', got '\{content}'",
      )
    EmptyKey(line~) =>
      logger.write_string("INI error at line \{line}: empty key before '='")
  }
}

///|
/// Formats this `IniError` as a human-readable message.
pub fn IniError::to_string(self : IniError) -> String {
  Show::to_string(self)
}

///|
/// A parsed INI configuration document.
///
/// Keys declared before any `[section]` header are stored under the empty
/// section name `""`. Section and key insertion order is preserved for
/// deterministic serialization. When duplicate keys occur within the same
/// section, the last value wins.
#derive(Eq, Debug)
struct IniDoc {
  sections : Map[String, Map[String, String]]
}

///|
/// Creates an empty `IniDoc`.
pub fn IniDoc::new() -> IniDoc {
  { sections: Map([]), }
}

///|
/// Looks up `key` in `section`. Use `""` for top-level (global) keys.
pub fn IniDoc::get(self : IniDoc, section : String, key : String) -> String? {
  match self.sections.get(section) {
    Some(entries) => entries.get(key)
    None => None
  }
}

///|
/// Looks up `key` in `section`, returning `default` if absent.
pub fn IniDoc::get_or(
  self : IniDoc,
  section : String,
  key : String,
  default : String,
) -> String {
  self.get(section, key).unwrap_or(default)
}

///|
/// Sets `key = value` in `section`, creating the section if it does not exist.
/// Overwrites any existing value for `key` (last wins).
pub fn IniDoc::set(
  self : IniDoc,
  section : String,
  key : String,
  value : String,
) -> Unit {
  match self.sections.get(section) {
    Some(entries) => entries[key] = value
    None => {
      let entries : Map[String, String] = Map([])
      entries[key] = value
      self.sections[section] = entries
    }
  }
}

///|
/// Ensures `section` exists in the document (preserving empty sections).
pub fn IniDoc::ensure_section(self : IniDoc, section : String) -> Unit {
  if !self.sections.contains(section) {
    self.sections[section] = Map([])
  }
}

///|
/// Returns `true` if `section` is present in the document.
pub fn IniDoc::has_section(self : IniDoc, section : String) -> Bool {
  self.sections.contains(section)
}

///|
/// Returns all section names in insertion order.
/// Includes `""` if global (unsectioned) keys are present.
pub fn IniDoc::sections(self : IniDoc) -> Array[String] {
  self.sections.keys().to_array()
}

///|
/// Returns all keys within `section` in insertion order, or `None` if the
/// section does not exist.
pub fn IniDoc::keys(self : IniDoc, section : String) -> Array[String]? {
  match self.sections.get(section) {
    Some(entries) => Some(entries.keys().to_array())
    None => None
  }
}

///|
/// Returns a shallow copy of the key-value map for `section`, or `None` if absent.
pub fn IniDoc::section(self : IniDoc, section : String) -> Map[String, String]? {
  match self.sections.get(section) {
    Some(entries) => Some(entries.copy())
    None => None
  }
}

///|
/// Trims leading and trailing spaces and tabs from a string slice.
fn trim_ws(s : String) -> String {
  s.trim(chars=" \t").to_owned()
}

///|
/// Splits INI text into logical lines, handling both CRLF and LF.
fn split_lines(input : String) -> Array[String] {
  let chars = input.to_array()
  let len = chars.length()
  let lines : Array[String] = []
  let mut i = 0
  let buf = StringBuilder()
  while i < len {
    let ch = chars[i]
    if ch == '\r' {
      lines.push(buf.to_string())
      buf.reset()
      if i + 1 < len && chars[i + 1] == '\n' {
        i += 2
      } else {
        i += 1
      }
    } else if ch == '\n' {
      lines.push(buf.to_string())
      buf.reset()
      i += 1
    } else {
      buf.write_char(ch)
      i += 1
    }
  }
  if !buf.is_empty() {
    lines.push(buf.to_string())
  }
  lines
}

///|
/// Parses INI configuration text into an `IniDoc`.
///
/// Supported syntax and rules:
/// - Sections: `[section]` (whitespace inside brackets is trimmed; optional
///   trailing `;` or `#` comments after `]` are allowed). Re-opening an
///   existing section merges keys into it.
/// - Key-value pairs: `key = value` (splits on the first `=`; leading and
///   trailing spaces/tabs around keys and values are trimmed).
/// - Global keys before any `[section]` header are stored under section `""`.
/// - Comments: lines starting with `;` or `#` (after optional whitespace) are
///   ignored. `#` and `;` inside values (e.g. hex colors `#ff0000`) are kept intact.
/// - Duplicate keys: **last wins** — a later assignment to the same key in the
///   same section overwrites the earlier value.
///
/// Raises `IniError` with 1-based line numbers on malformed syntax.
/// Handle errors with `try ... catch { e => ... }`.
pub fn parse_ini(input : String) -> IniDoc raise IniError {
  let doc = IniDoc::new()
  let lines = split_lines(input)
  let mut current_section = ""
  for idx, raw_line in lines {
    let line_num = idx + 1
    let trimmed = trim_ws(raw_line)
    if trimmed.is_empty() {
      continue
    }
    let first = trimmed.get_char(0)
    match first {
      Some(';') | Some('#') => continue
      Some('[') => {
        let rest = trimmed[1:].to_owned()
        match rest.split_once("]") {
          None => raise UnclosedSection(line=line_num)
          Some((raw_name, trailing)) => {
            let section_name = trim_ws(raw_name.to_owned())
            if section_name.is_empty() {
              raise EmptySectionName(line=line_num)
            }
            let trailing_trimmed = trim_ws(trailing.to_owned())
            if !trailing_trimmed.is_empty() {
              match trailing_trimmed.get_char(0) {
                Some(';') | Some('#') => ()
                _ =>
                  raise UnexpectedTrailingChars(
                    line=line_num,
                    content=trailing_trimmed,
                  )
              }
            }
            current_section = section_name
            doc.ensure_section(section_name)
          }
        }
      }
      _ =>
        match trimmed.split_once("=") {
          None => raise MissingEquals(line=line_num, content=trimmed)
          Some((raw_key, raw_val)) => {
            let key = trim_ws(raw_key.to_owned())
            if key.is_empty() {
              raise EmptyKey(line=line_num)
            }
            let value = trim_ws(raw_val.to_owned())
            doc.set(current_section, key, value)
          }
        }
    }
  }
  doc
}

///|
/// Serializes this `IniDoc` back to INI text.
///
/// Global keys (section `""`) are emitted first, followed by each named
/// `[section]` separated by a blank line.
pub fn IniDoc::to_ini(self : IniDoc) -> String {
  let buf = StringBuilder()
  let mut wrote_any = false
  // Emit global (unsectioned) keys first if present
  match self.sections.get("") {
    Some(global_entries) =>
      if !global_entries.is_empty() {
        for key, value in global_entries {
          buf.write_string("\{key} = \{value}\n")
        }
        wrote_any = true
      }
    None => ()
  }
  // Emit named sections in insertion order
  for name, entries in self.sections {
    if name.is_empty() {
      continue
    }
    if wrote_any {
      buf.write_char('\n')
    }
    buf.write_string("[\{name}]\n")
    for key, value in entries {
      buf.write_string("\{key} = \{value}\n")
    }
    wrote_any = true
  }
  buf.to_string()
}

///|
/// Serializes an `IniDoc` back to INI text.
pub fn stringify_ini(doc : IniDoc) -> String {
  doc.to_ini()
}
