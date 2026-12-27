///|
/// Strips a leading UTF-8 BOM (`U+FEFF`) from `input` if present.
///
/// Only a single leading BOM at index 0 is removed; any `U+FEFF` later in the
/// string is preserved intact.
pub fn strip_bom(input : String) -> String {
  if input.length() > 0 && input.at(0).to_int() == 0xFEFF {
    input.unsafe_substring(start=1, end=input.length())
  } else {
    input
  }
}

///|
/// Returns the starting UTF-16 offset after stripping an optional leading BOM.
fn bom_start_offset(input : String) -> Int32 {
  if input.length() > 0 && input.at(0).to_int() == 0xFEFF {
    1
  } else {
    0
  }
}

///|
/// Reads one Unicode scalar value (code point) and its UTF-16 code-unit width
/// (`1` for BMP, `2` for surrogate pairs) at UTF-16 offset `pos`.
fn peek_code_point(input : String, len : Int32, pos : Int32) -> (Int32, Int32) {
  let cu = input.at(pos).to_int()
  if cu >= 0xD800 && cu <= 0xDBFF && pos + 1 < len {
    let lo = input.at(pos + 1).to_int()
    if lo >= 0xDC00 && lo <= 0xDFFF {
      return (0x10000 + ((cu - 0xD800) << 10) + (lo - 0xDC00), 2)
    }
  }
  (cu, 1)
}

///|
/// Computes the 1-based Unicode scalar (code point) column of UTF-16 offset
/// `target_pos` on the physical line starting at `line_start`.
fn codepoint_col_on_line(
  input : String,
  line_start : Int32,
  target_pos : Int32,
) -> Int32 {
  let mut col = 1
  let mut i = line_start
  while i < target_pos {
    let cu = input.at(i).to_int()
    if cu >= 0xD800 && cu <= 0xDBFF && i + 1 < target_pos {
      let lo = input.at(i + 1).to_int()
      if lo >= 0xDC00 && lo <= 0xDFFF {
        i += 2
        col += 1
        continue
      }
    }
    i += 1
    col += 1
  }
  col
}

///|
/// Validates that delimiter and quote characters are legal and distinct.
fn validate_csv_chars(delimiter : Char, quote : Char) -> Unit raise CsvError {
  if delimiter == '\n' || delimiter == '\r' || delimiter == quote {
    raise InvalidDelimiter(delimiter~)
  }
  if quote == '\n' || quote == '\r' {
    raise InvalidQuote(quote~)
  }
}

///|
/// Streaming row-by-row CSV reader.
///
/// Scans the input `String` directly via UTF-16 offsets without materializing a
/// full `Array[Char]` or full row table upfront. Automatically strips a leading
/// UTF-8 BOM (`U+FEFF`) and correctly handles embedded newlines (`\n`, `\r\n`)
/// inside quoted fields.
struct CsvReader {
  input : String
  len : Int32
  mut pos : Int32
  mut line : Int32
  mut col : Int32
  mut line_start : Int32
  mut last_quote_pos : Int32
  mut last_quote_line : Int32
  mut last_quote_col : Int32
  mut col_hint : Int32
  mut rows_read : Int32
  delimiter : Char
  quote : Char
}

///|
/// Creates a new streaming `CsvReader` over `input`.
///
/// Automatically strips a leading UTF-8 BOM (`U+FEFF`) if present.
/// Raises `CsvError` if `delimiter` or `quote` is invalid.
pub fn CsvReader::new(
  input : String,
  delimiter~ : Char = ',',
  quote~ : Char = '"',
) -> CsvReader raise CsvError {
  validate_csv_chars(delimiter, quote)
  let start = bom_start_offset(input)
  {
    input,
    len: input.length(),
    pos: start,
    line: 1,
    col: 1,
    line_start: start,
    last_quote_pos: start,
    last_quote_line: 1,
    last_quote_col: 1,
    col_hint: 0,
    rows_read: 0,
    delimiter,
    quote,
  }
}

///|
/// Returns `true` when the reader has reached the end of input.
pub fn CsvReader::is_eof(self : CsvReader) -> Bool {
  self.pos >= self.len
}

///|
/// Returns the current 1-based physical line number of the reader cursor.
pub fn CsvReader::current_line(self : CsvReader) -> Int32 {
  self.line
}

///|
/// Returns the number of logical CSV rows yielded so far.
pub fn CsvReader::rows_read(self : CsvReader) -> Int32 {
  self.rows_read
}

///|
/// Reads and returns the next logical CSV row, or `None` at EOF.
///
/// Multi-line quoted fields are kept together as a single field within one row.
/// Raises `CsvError` with 1-based line and column positions on malformed syntax.
pub fn CsvReader::next_row(self : CsvReader) -> Array[String]? raise CsvError {
  if self.pos >= self.len {
    return None
  }
  let input = self.input
  let len = self.len
  let delim_cp = self.delimiter.to_int()
  let quote_cp = self.quote.to_int()
  let row : Array[String] = if self.col_hint > 0 {
    Array(capacity=self.col_hint)
  } else {
    []
  }
  let mut row_done = false
  if delim_cp < 0xD800 && quote_cp < 0xD800 {
    // Fast BMP hot path: scan UTF-16 code units in local registers without
    // per-character surrogate decoding or column tracking (column is computed
    // lazily from `line_start` only on quoted-field open or syntax errors).
    let mut pos = self.pos
    let mut line = self.line
    let mut line_start = self.line_start
    while !row_done {
      if pos >= len {
        // Reached EOF right after a delimiter (e.g. "a,") -> trailing empty field
        row.push("")
        row_done = true
      } else {
        let first_cu = input.at(pos).to_int()
        if first_cu == quote_cp {
          // Quoted field
          let quote_pos = pos
          let quote_line = line
          let quote_col = codepoint_col_on_line(input, line_start, pos)
          self.last_quote_pos = quote_pos
          self.last_quote_line = quote_line
          self.last_quote_col = quote_col
          pos += 1
          let mut seg_start = pos
          let mut buf : StringBuilder? = None
          let mut closed = false
          while pos < len {
            let cu = input.at(pos).to_int()
            if cu == quote_cp {
              let next_pos = pos + 1
              if next_pos < len && input.at(next_pos).to_int() == quote_cp {
                // Escaped doubled quote
                let b = match buf {
                  Some(existing) => existing
                  None => {
                    let created = StringBuilder()
                    buf = Some(created)
                    created
                  }
                }
                if pos > seg_start {
                  b.write_view(input.unsafe_view(start=seg_start, end=pos))
                }
                b.write_char(self.quote)
                pos = next_pos + 1
                seg_start = pos
                continue
              }
              // Closing quote
              let field_end = pos
              pos = next_pos
              closed = true
              match buf {
                Some(b) => {
                  if field_end > seg_start {
                    b.write_view(
                      input.unsafe_view(start=seg_start, end=field_end),
                    )
                  }
                  row.push(b.to_string())
                }
                None =>
                  row.push(
                    input.unsafe_substring(start=seg_start, end=field_end),
                  )
              }
              break
            } else if cu == 13 {
              if pos + 1 < len && input.at(pos + 1).to_int() == 10 {
                pos += 2
              } else {
                pos += 1
              }
              line += 1
              line_start = pos
            } else if cu == 10 {
              pos += 1
              line += 1
              line_start = pos
            } else {
              pos += 1
            }
          }
          if !closed {
            self.pos = pos
            self.line = line
            self.line_start = line_start
            self.col = quote_col
            raise UnterminatedQuote(line=quote_line, col=quote_col)
          }
          // Expect delimiter, newline, or EOF after closing quote
          if pos >= len {
            row_done = true
          } else {
            let ncu = input.at(pos).to_int()
            if ncu == delim_cp {
              pos += 1
            } else if ncu == 13 {
              if pos + 1 < len && input.at(pos + 1).to_int() == 10 {
                pos += 2
              } else {
                pos += 1
              }
              line += 1
              line_start = pos
              row_done = true
            } else if ncu == 10 {
              pos += 1
              line += 1
              line_start = pos
              row_done = true
            } else {
              let err_col = codepoint_col_on_line(input, line_start, pos)
              self.pos = pos
              self.line = line
              self.line_start = line_start
              self.col = err_col
              let (ncp, _) = peek_code_point(input, len, pos)
              let found = ncp.unsafe_to_char()
              raise UnexpectedCharAfterQuote(line~, col=err_col, found~)
            }
          }
        } else {
          // Unquoted field (tight zero-copy scan)
          let field_start = pos
          while pos < len {
            let cu = input.at(pos).to_int()
            if cu == delim_cp || cu == 10 || cu == 13 || cu == quote_cp {
              break
            }
            pos += 1
          }
          if pos >= len {
            row.push(input.unsafe_substring(start=field_start, end=pos))
            row_done = true
          } else {
            let cu = input.at(pos).to_int()
            if cu == delim_cp {
              row.push(input.unsafe_substring(start=field_start, end=pos))
              pos += 1
            } else if cu == 10 {
              row.push(input.unsafe_substring(start=field_start, end=pos))
              pos += 1
              line += 1
              line_start = pos
              row_done = true
            } else if cu == 13 {
              row.push(input.unsafe_substring(start=field_start, end=pos))
              if pos + 1 < len && input.at(pos + 1).to_int() == 10 {
                pos += 2
              } else {
                pos += 1
              }
              line += 1
              line_start = pos
              row_done = true
            } else {
              // cu == quote_cp
              let err_col = codepoint_col_on_line(input, line_start, pos)
              self.pos = pos
              self.line = line
              self.line_start = line_start
              self.col = err_col
              raise BareQuoteInUnquotedField(line~, col=err_col)
            }
          }
        }
      }
    }
    self.pos = pos
    self.line = line
    self.line_start = line_start
    self.col = 1
    if self.col_hint == 0 {
      self.col_hint = row.length()
    }
    self.rows_read += 1
    return Some(row)
  }
  while !row_done {
    if self.pos >= len {
      // Reached EOF right after a delimiter (e.g. "a,") -> trailing empty field
      row.push("")
      row_done = true
    } else {
      let (first_cp, first_w) = peek_code_point(input, len, self.pos)
      if first_cp == quote_cp {
        // Quoted field
        let quote_pos = self.pos
        let quote_line = self.line
        let quote_col = self.col
        self.last_quote_pos = quote_pos
        self.last_quote_line = quote_line
        self.last_quote_col = quote_col
        self.pos += first_w
        self.col += 1
        let mut seg_start = self.pos
        let mut buf : StringBuilder? = None
        let mut closed = false
        while self.pos < len {
          let (cp, w) = peek_code_point(input, len, self.pos)
          if cp == quote_cp {
            let next_pos = self.pos + w
            if next_pos < len {
              let (ncp, nw) = peek_code_point(input, len, next_pos)
              if ncp == quote_cp {
                // Escaped doubled quote
                let b = match buf {
                  Some(existing) => existing
                  None => {
                    let created = StringBuilder()
                    buf = Some(created)
                    created
                  }
                }
                if self.pos > seg_start {
                  b.write_view(input.unsafe_view(start=seg_start, end=self.pos))
                }
                b.write_char(self.quote)
                self.pos = next_pos + nw
                self.col += 2
                seg_start = self.pos
                continue
              }
            }
            // Closing quote
            let field_end = self.pos
            self.pos = next_pos
            self.col += 1
            closed = true
            match buf {
              Some(b) => {
                if field_end > seg_start {
                  b.write_view(
                    input.unsafe_view(start=seg_start, end=field_end),
                  )
                }
                row.push(b.to_string())
              }
              None =>
                row.push(input.unsafe_substring(start=seg_start, end=field_end))
            }
            break
          } else if cp == 13 {
            // '\r'
            if self.pos + 1 < len && input.at(self.pos + 1).to_int() == 10 {
              self.pos += 2
            } else {
              self.pos += 1
            }
            self.line += 1
            self.line_start = self.pos
            self.col = 1
          } else if cp == 10 {
            // '\n'
            self.pos += 1
            self.line += 1
            self.line_start = self.pos
            self.col = 1
          } else {
            self.pos += w
            self.col += 1
          }
        }
        if !closed {
          raise UnterminatedQuote(line=quote_line, col=quote_col)
        }
        // Expect delimiter, newline, or EOF after closing quote
        if self.pos >= len {
          row_done = true
        } else {
          let (ncp, nw) = peek_code_point(input, len, self.pos)
          if ncp == delim_cp {
            self.pos += nw
            self.col += 1
          } else if ncp == 13 {
            if self.pos + 1 < len && input.at(self.pos + 1).to_int() == 10 {
              self.pos += 2
            } else {
              self.pos += 1
            }
            self.line += 1
            self.line_start = self.pos
            self.col = 1
            row_done = true
          } else if ncp == 10 {
            self.pos += 1
            self.line += 1
            self.line_start = self.pos
            self.col = 1
            row_done = true
          } else {
            let found = ncp.unsafe_to_char()
            raise UnexpectedCharAfterQuote(line=self.line, col=self.col, found~)
          }
        }
      } else {
        // Unquoted field (zero-copy substring slice)
        let field_start = self.pos
        while self.pos < len {
          let (cp, w) = peek_code_point(input, len, self.pos)
          if cp == delim_cp {
            row.push(input.unsafe_substring(start=field_start, end=self.pos))
            self.pos += w
            self.col += 1
            break
          } else if cp == 13 {
            row.push(input.unsafe_substring(start=field_start, end=self.pos))
            if self.pos + 1 < len && input.at(self.pos + 1).to_int() == 10 {
              self.pos += 2
            } else {
              self.pos += 1
            }
            self.line += 1
            self.line_start = self.pos
            self.col = 1
            row_done = true
            break
          } else if cp == 10 {
            row.push(input.unsafe_substring(start=field_start, end=self.pos))
            self.pos += 1
            self.line += 1
            self.line_start = self.pos
            self.col = 1
            row_done = true
            break
          } else if cp == quote_cp {
            raise BareQuoteInUnquotedField(line=self.line, col=self.col)
          } else {
            self.pos += w
            self.col += 1
            if self.pos >= len {
              row.push(input.unsafe_substring(start=field_start, end=self.pos))
              row_done = true
            }
          }
        }
      }
    }
  }
  self.rows_read += 1
  Some(row)
}

///|
/// Drains all remaining rows from this `CsvReader` into an `Array`.
pub fn CsvReader::collect(
  self : CsvReader,
) -> Array[Array[String]] raise CsvError {
  let rows : Array[Array[String]] = []
  while true {
    match self.next_row() {
      Some(row) => rows.push(row)
      None => break
    }
  }
  rows
}

///|
/// Error report produced by `parse_recovering` when a malformed row is skipped.
#derive(Eq, Debug)
pub struct RowError {
  /// 1-based physical line number where the error occurred.
  line : Int32
  /// 1-based column number where the error occurred.
  col : Int32
  /// The underlying structured `CsvError`.
  error : CsvError
  /// Human-readable description of why the row was rejected.
  reason : String
  /// Raw text of the offending physical line (without line terminator).
  raw_line : String
}

///|
pub impl Show for RowError with fn output(self, logger) {
  logger.write_string(
    "RowError(line=\{self.line}, col=\{self.col}): \{self.reason}",
  )
}

///|
/// Formats this `RowError` as a human-readable string.
pub fn RowError::to_string(self : RowError) -> String {
  Show::to_string(self)
}

///|
/// Finds the start of the physical line containing `pos` (excluding any leading
/// BOM on line 1), the end of the line content (before `\r`/`\n`), and the
/// offset of the next physical line.
fn physical_line_bounds(
  input : String,
  len : Int32,
  pos : Int32,
) -> (Int32, Int32, Int32) {
  let min_start = bom_start_offset(input)
  let mut line_start = if pos < min_start { min_start } else { pos }
  while line_start > min_start {
    let prev = input.at(line_start - 1).to_int()
    if prev == 10 || prev == 13 {
      break
    }
    line_start -= 1
  }
  let mut line_end = if pos < min_start { min_start } else { pos }
  while line_end < len {
    let cu = input.at(line_end).to_int()
    if cu == 10 || cu == 13 {
      break
    }
    line_end += 1
  }
  let next_start = if line_end < len {
    let cu = input.at(line_end).to_int()
    if cu == 13 && line_end + 1 < len && input.at(line_end + 1).to_int() == 10 {
      line_end + 2
    } else {
      line_end + 1
    }
  } else {
    len
  }
  (line_start, line_end, next_start)
}

///|
/// Counts occurrences of `quote_cp` in `input[start..end]`.
fn count_quote_in_slice(
  input : String,
  start : Int32,
  end : Int32,
  quote_cp : Int32,
) -> Int32 {
  let mut count = 0
  let mut i = start
  while i < end {
    let (cp, w) = peek_code_point(input, end, i)
    if cp == quote_cp {
      count += 1
    }
    i += w
  }
  count
}

///|
/// Advances `reader` to the next syntactically valid row, skipping malformed
/// lines and invoking `on_error` for each skipped row/line.
fn recover_next_row_step(
  reader : CsvReader,
  input : String,
  quote_cp : Int32,
  strict_columns : Bool,
  expected_cols : Ref[Int32?],
  on_error : (RowError) -> Unit,
) -> (Int32, Array[String])? {
  let len = reader.len
  while !reader.is_eof() {
    let start_pos = reader.pos
    let start_line = reader.line
    let start_col = reader.col
    try {
      match reader.next_row() {
        Some(row) =>
          if strict_columns {
            match expected_cols.val {
              None => {
                expected_cols.val = Some(row.length())
                return Some((start_line, row))
              }
              Some(exp) =>
                if row.length() == exp {
                  return Some((start_line, row))
                } else {
                  let (ls, le, _) = physical_line_bounds(input, len, start_pos)
                  let raw_line = input.unsafe_substring(start=ls, end=le)
                  let err = ColumnCountMismatch(
                    line=start_line,
                    expected=exp,
                    actual=row.length(),
                  )
                  on_error({
                    line: start_line,
                    col: start_col,
                    error: err,
                    reason: err.to_string(),
                    raw_line,
                  })
                }
            }
          } else {
            return Some((start_line, row))
          }
        None => return None
      }
    } catch {
      err => {
        let (err_line, err_col) = match err {
          UnterminatedQuote(line~, col~) => (line, col)
          UnexpectedCharAfterQuote(line~, col~, ..) => (line, col)
          BareQuoteInUnquotedField(line~, col~) => (line, col)
          ColumnCountMismatch(line~, ..) => (line, 1)
          InvalidDelimiter(_) | InvalidQuote(_) => (start_line, start_col)
        }
        match err {
          UnterminatedQuote(_) => {
            // Skip through the physical line where the unclosed quote opened so
            // valid rows following it can still be recovered cleanly.
            let target_pos = if err_line > start_line {
              reader.last_quote_pos
            } else {
              start_pos
            }
            let (ls, le, next_pos) = physical_line_bounds(
              input, len, target_pos,
            )
            let raw_line = input.unsafe_substring(start=ls, end=le)
            on_error({
              line: err_line,
              col: err_col,
              error: err,
              reason: err.to_string(),
              raw_line,
            })
            reader.pos = next_pos
            reader.line = err_line + 1
            reader.line_start = next_pos
            reader.col = 1
          }
          UnexpectedCharAfterQuote(line~, ..) =>
            if line > start_line {
              let (els, ele, enext) = physical_line_bounds(
                input,
                len,
                reader.pos,
              )
              let q_count = count_quote_in_slice(input, els, ele, quote_cp)
              if q_count > 0 && q_count % 2 == 0 {
                // This later line has balanced quotes and was poisoned by an
                // unclosed quote opened at `(last_quote_line, last_quote_col)`.
                // Skip through that opening line and recover everything after it.
                let open_line = reader.last_quote_line
                let open_col = reader.last_quote_col
                let (sls, sle, snext) = physical_line_bounds(
                  input,
                  len,
                  reader.last_quote_pos,
                )
                let raw_line = input.unsafe_substring(start=sls, end=sle)
                let root_err = UnterminatedQuote(line=open_line, col=open_col)
                on_error({
                  line: open_line,
                  col: open_col,
                  error: root_err,
                  reason: root_err.to_string(),
                  raw_line,
                })
                reader.pos = snext
                reader.line = open_line + 1
                reader.line_start = snext
                reader.col = 1
              } else {
                let raw_line = input.unsafe_substring(start=els, end=ele)
                on_error({
                  line: err_line,
                  col: err_col,
                  error: err,
                  reason: err.to_string(),
                  raw_line,
                })
                reader.pos = enext
                reader.line = err_line + 1
                reader.line_start = enext
                reader.col = 1
              }
            } else {
              let (ls, le, next_pos) = physical_line_bounds(
                input,
                len,
                reader.pos,
              )
              let raw_line = input.unsafe_substring(start=ls, end=le)
              on_error({
                line: err_line,
                col: err_col,
                error: err,
                reason: err.to_string(),
                raw_line,
              })
              reader.pos = next_pos
              reader.line = err_line + 1
              reader.line_start = next_pos
              reader.col = 1
            }
          _ => {
            let (ls, le, next_pos) = physical_line_bounds(
              input,
              len,
              reader.pos,
            )
            let raw_line = input.unsafe_substring(start=ls, end=le)
            on_error({
              line: err_line,
              col: err_col,
              error: err,
              reason: err.to_string(),
              raw_line,
            })
            reader.pos = next_pos
            reader.line = err_line + 1
            reader.line_start = next_pos
            reader.col = 1
          }
        }
      }
    }
  }
  None
}

///|
/// Parses CSV in strict-recovery mode, returning `(valid_rows, row_errors)`.
///
/// Unlike `parse_csv`, malformed rows (unterminated quotes, bare quotes in
/// unquoted fields, unexpected characters after a closing quote, or optional
/// column-count mismatches when `strict_columns=true`) are recorded in the
/// error array with 1-based line numbers and reasons, skipped, and parsing
/// continues on subsequent rows.
///
/// Automatically strips a leading UTF-8 BOM (`U+FEFF`).
/// Raises `CsvError` only if `delimiter` or `quote` itself is invalid.
pub fn parse_recovering(
  input : String,
  delimiter~ : Char = ',',
  quote~ : Char = '"',
  strict_columns~ : Bool = false,
) -> (Array[Array[String]], Array[RowError]) raise CsvError {
  let reader = CsvReader::new(input, delimiter~, quote~)
  let rows : Array[Array[String]] = []
  let errors : Array[RowError] = []
  let quote_cp = quote.to_int()
  let expected_cols : Ref[Int32?] = Ref(None)
  while true {
    match
      recover_next_row_step(
        reader,
        input,
        quote_cp,
        strict_columns,
        expected_cols,
        fn(re) { errors.push(re) },
      ) {
      Some((_, row)) => rows.push(row)
      None => break
    }
  }
  (rows, errors)
}
