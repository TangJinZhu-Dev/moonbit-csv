///|
/// Errors returned when parsing malformed CSV input or configuring an invalid delimiter/quote.
#derive(Eq, Debug)
pub(all) suberror CsvError {
  /// A quoted field was opened at `(line, col)` (1-based) and reached EOF without a closing quote.
  UnterminatedQuote(line~ : Int32, col~ : Int32)
  /// A closing quote was followed by a character other than the delimiter, newline, or EOF.
  UnexpectedCharAfterQuote(line~ : Int32, col~ : Int32, found~ : Char)
  /// A quote character appeared inside an unquoted field.
  BareQuoteInUnquotedField(line~ : Int32, col~ : Int32)
  /// The configured delimiter cannot be the quote character, `'\n'`, or `'\r'`.
  InvalidDelimiter(delimiter~ : Char)
  /// The configured quote character cannot be `'\n'` or `'\r'`.
  InvalidQuote(quote~ : Char)
  /// In strict-column mode, a row had a different column count than expected.
  ColumnCountMismatch(line~ : Int32, expected~ : Int32, actual~ : Int32)
}

///|
pub impl Show for CsvError with fn output(self, logger) {
  match self {
    UnterminatedQuote(line~, col~) =>
      logger.write_string(
        "CSV error at line \{line}, column \{col}: unterminated quoted field",
      )
    UnexpectedCharAfterQuote(line~, col~, found~) =>
      logger.write_string(
        "CSV error at line \{line}, column \{col}: unexpected character '\{found}' after closing quote",
      )
    BareQuoteInUnquotedField(line~, col~) =>
      logger.write_string(
        "CSV error at line \{line}, column \{col}: bare quote inside unquoted field",
      )
    InvalidDelimiter(delimiter~) =>
      logger.write_string(
        "CSV error: invalid delimiter '\{delimiter}' (cannot be quote or newline)",
      )
    InvalidQuote(quote~) =>
      logger.write_string(
        "CSV error: invalid quote character '\{quote}' (cannot be newline)",
      )
    ColumnCountMismatch(line~, expected~, actual~) =>
      logger.write_string(
        "CSV error at line \{line}: expected \{expected} columns, got \{actual}",
      )
  }
}

///|
/// Formats this `CsvError` as a human-readable message.
pub fn CsvError::to_string(self : CsvError) -> String {
  Show::to_string(self)
}

///|
/// A parsed CSV document with a header row for column-name lookup.
///
/// If duplicate header names occur, `get` and `column` resolve to the first
/// matching column index.
#derive(Eq, Debug)
pub struct CsvTable {
  headers : Array[String]
  rows : Array[Array[String]]
  priv header_index : Map[String, Int32]
}

///|
/// Builds a `CsvTable` from a header row and data rows.
pub fn CsvTable::new(
  headers : Array[String],
  rows : Array[Array[String]],
) -> CsvTable {
  let header_index : Map[String, Int32] = Map([])
  for i, name in headers {
    if !header_index.contains(name) {
      header_index[name] = i
    }
  }
  { headers, rows, header_index, }
}

///|
/// Returns the header column names.
pub fn CsvTable::headers(self : CsvTable) -> Array[String] {
  self.headers
}

///|
/// Returns all data rows (excluding the header row).
pub fn CsvTable::rows(self : CsvTable) -> Array[Array[String]] {
  self.rows
}

///|
/// Returns the number of data rows (excluding the header row).
pub fn CsvTable::row_count(self : CsvTable) -> Int32 {
  self.rows.length()
}

///|
/// Returns the number of header columns.
pub fn CsvTable::column_count(self : CsvTable) -> Int32 {
  self.headers.length()
}

///|
/// Looks up a cell by 0-based `row_index` and header `column_name`.
///
/// Returns `None` if `row_index` is out of bounds, `column_name` is not in the
/// header, or that row has fewer cells than the column's index.
pub fn CsvTable::get(
  self : CsvTable,
  row_index : Int32,
  column_name : String,
) -> String? {
  guard self.header_index.get(column_name) is Some(col_idx) else { return None }
  guard self.rows.get(row_index) is Some(row) else { return None }
  row.get(col_idx)
}

///|
/// Extracts all values for `column_name` across every data row.
///
/// Missing cells in shorter rows are represented as `""`.
/// Returns `None` if `column_name` is not found in the headers.
pub fn CsvTable::column(
  self : CsvTable,
  column_name : String,
) -> Array[String]? {
  guard self.header_index.get(column_name) is Some(col_idx) else { return None }
  let result : Array[String] = []
  for row in self.rows {
    match row.get(col_idx) {
      Some(v) => result.push(v)
      None => result.push("")
    }
  }
  Some(result)
}

///|
/// Converts a data row into a `Map[String, String]` keyed by header name.
///
/// Returns `None` if `row_index` is out of bounds.
pub fn CsvTable::row_as_map(
  self : CsvTable,
  row_index : Int32,
) -> Map[String, String]? {
  guard self.rows.get(row_index) is Some(row) else { return None }
  let result : Map[String, String] = Map([])
  for i, name in self.headers {
    if !result.contains(name) {
      result[name] = row.get(i).unwrap_or("")
    }
  }
  Some(result)
}

///|
/// Serializes this table (headers followed by all data rows) back to CSV text.
pub fn CsvTable::to_csv(
  self : CsvTable,
  delimiter~ : Char = ',',
  line_ending~ : String = "\n",
  quote~ : Char = '"',
) -> String {
  if self.headers.is_empty() && self.rows.is_empty() {
    return ""
  }
  let all_rows : Array[Array[String]] = []
  all_rows.push(self.headers)
  for row in self.rows {
    all_rows.push(row)
  }
  stringify_csv(all_rows, delimiter~, line_ending~, quote~)
}

///|
/// Parses CSV text into a 2D array of string fields (`Array[Array[String]]`).
///
/// Supports:
/// - RFC 4180 quoted fields (`"..."` or custom quote) and escaped quotes (`""`)
/// - Quoted fields containing delimiters and embedded newlines (`\n`, `\r\n`)
/// - Custom single-character delimiters (e.g. `','`, `';'`, `'\t'`, `'|'`)
/// - Automatic UTF-8 BOM (`U+FEFF`) stripping
/// - Both LF (`\n`) and CRLF (`\r\n`) line endings
/// - Trailing newline at EOF (does not produce an extra empty row)
/// - Empty fields (`a,,c`, `,`)
///
/// Raises `CsvError` with 1-based line and column information on malformed input.
pub fn parse_csv(
  input : String,
  delimiter~ : Char = ',',
  quote~ : Char = '"',
) -> Array[Array[String]] raise CsvError {
  CsvReader::new(input, delimiter~, quote~).collect()
}

///|
/// Parses CSV text using the first row as column headers.
///
/// Automatically strips a leading UTF-8 BOM (`U+FEFF`).
/// Empty input produces an empty `CsvTable` (0 headers, 0 rows).
/// Raises `CsvError` on malformed CSV input.
pub fn parse_csv_with_header(
  input : String,
  delimiter~ : Char = ',',
  quote~ : Char = '"',
) -> CsvTable raise CsvError {
  let all_rows = parse_csv(input, delimiter~, quote~)
  if all_rows.is_empty() {
    return CsvTable::new([], [])
  }
  let headers = all_rows[0]
  let data_rows : Array[Array[String]] = []
  for i in 1..<all_rows.length() {
    data_rows.push(all_rows[i])
  }
  CsvTable::new(headers, data_rows)
}

///|
/// Checks whether a CSV field needs to be enclosed in quotes.
fn field_needs_quotes(field : String, delimiter : Char, quote : Char) -> Bool {
  for ch in field {
    if ch == delimiter || ch == quote || ch == '\n' || ch == '\r' {
      return true
    }
  }
  false
}

///|
/// Writes a single CSV field to `buf`, quoting and escaping `quote` when needed.
fn write_csv_field(
  buf : StringBuilder,
  field : String,
  delimiter : Char,
  quote : Char,
  force_quote : Bool,
) -> Unit {
  if force_quote || field_needs_quotes(field, delimiter, quote) {
    buf.write_char(quote)
    for ch in field {
      if ch == quote {
        buf.write_char(quote)
        buf.write_char(quote)
      } else {
        buf.write_char(ch)
      }
    }
    buf.write_char(quote)
  } else {
    buf.write_string(field)
  }
}

///|
/// Serializes rows (`Array[Array[String]]`) back to CSV text.
///
/// Fields containing the delimiter, quote character, `\n`, or `\r` are
/// automatically quoted, with embedded quotes escaped by doubling. A
/// single-column row containing an empty string (`[""]`) is emitted as `""`
/// so that `parse_csv(stringify_csv(rows))` preserves it faithfully.
pub fn stringify_csv(
  rows : Array[Array[String]],
  delimiter~ : Char = ',',
  line_ending~ : String = "\n",
  quote~ : Char = '"',
) -> String {
  let buf = StringBuilder()
  for r_idx, row in rows {
    if r_idx > 0 {
      buf.write_string(line_ending)
    }
    let single_empty = row.length() == 1 && row[0].is_empty()
    for c_idx, field in row {
      if c_idx > 0 {
        buf.write_char(delimiter)
      }
      write_csv_field(buf, field, delimiter, quote, single_empty)
    }
  }
  buf.to_string()
}
