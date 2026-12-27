///|
/// Detected or configured CSV dialect describing delimiter, quote character,
/// and whether the first row is a header row.
#derive(Eq, Debug)
pub struct Dialect {
  /// Field separator character (e.g. `','`, `';'`, `'\t'`, `'|'`).
  delimiter : Char
  /// Field quoting character (e.g. `'"'` or `'\''`).
  quote : Char
  /// Whether the first row appears to be a column header row.
  has_header : Bool
}

///|
/// Constructs a `Dialect`.
pub fn Dialect::new(
  delimiter~ : Char = ',',
  quote~ : Char = '"',
  has_header~ : Bool = true,
) -> Dialect {
  { delimiter, quote, has_header, }
}

///|
pub impl Show for Dialect with fn output(self, logger) {
  let delim_label = match self.delimiter {
    '\t' => "\\t"
    c => c.to_string()
  }
  logger.write_string(
    "Dialect(delimiter='\{delim_label}', quote='\{self.quote}', has_header=\{self.has_header})",
  )
}

///|
/// Formats this `Dialect` as a human-readable string.
pub fn Dialect::to_string(self : Dialect) -> String {
  Show::to_string(self)
}

///|
priv enum CellKind {
  Empty
  Int
  Float
  Bool
  Date
  Text
}

///|
fn classify_cell(raw : String) -> CellKind {
  let trimmed = raw.trim().to_owned()
  if trimmed.is_empty() {
    return Empty
  }
  if parse_date_cell(trimmed) is Some(_) {
    return Date
  }
  if parse_int_cell(trimmed) is Some(_) {
    return Int
  }
  if parse_float_cell(trimmed) is Some(_) {
    return Float
  }
  if parse_bool_cell(trimmed) is Some(_) {
    return Bool
  }
  Text
}

///|
fn is_typed_kind(kind : CellKind) -> Bool {
  match kind {
    Int | Float | Bool | Date => true
    Empty | Text => false
  }
}

///|
/// Checks whether a string looks like a lowercase or snake_case/kebab_case
/// header identifier (e.g. `user_id`, `created-at`, `name`, `HTTP_STATUS`).
fn is_identifier_like(s : String) -> Bool {
  let trimmed = s.trim().to_owned()
  if trimmed.is_empty() {
    return false
  }
  let mut has_letter = false
  for ch in trimmed {
    let cp = ch.to_int()
    let is_lower = cp >= 97 && cp <= 122
    let is_upper = cp >= 65 && cp <= 90
    let is_digit = cp >= 48 && cp <= 57
    if is_lower || is_upper {
      has_letter = true
    } else if is_digit || ch == '_' || ch == '-' || ch == '.' {
      ()
    } else {
      return false
    }
  }
  has_letter
}

///|
fn is_all_lower_or_upper_identifier(s : String) -> Bool {
  if !is_identifier_like(s) {
    return false
  }
  let trimmed = s.trim().to_owned()
  let mut has_lower = false
  let mut has_upper = false
  for ch in trimmed {
    let cp = ch.to_int()
    if cp >= 97 && cp <= 122 {
      has_lower = true
    } else if cp >= 65 && cp <= 90 {
      has_upper = true
    }
  }
  // Pure lowercase (e.g. "user_name") or pure UPPERCASE (e.g. "USER_ID")
  // rather than TitleCase (e.g. "Alice").
  !(has_lower && has_upper)
}

///|
fn detect_has_header(rows : Array[Array[String]]) -> Bool {
  let non_empty : Array[Array[String]] = []
  for row in rows {
    if !(row.length() == 1 && row[0].trim().is_empty()) {
      non_empty.push(row)
    }
  }
  if non_empty.is_empty() {
    return false
  }
  let first = non_empty[0]
  if first.is_empty() {
    return false
  }
  // Check row 0: headers should not contain numeric, date, or boolean literals.
  let seen : Map[String, Bool] = Map([])
  let mut has_duplicate = false
  let mut empty_in_first = 0
  for cell in first {
    let kind = classify_cell(cell)
    if is_typed_kind(kind) {
      return false
    }
    let key = cell.trim().to_owned()
    if key.is_empty() {
      empty_in_first += 1
    } else if seen.contains(key) {
      has_duplicate = true
    } else {
      seen[key] = true
    }
  }
  if empty_in_first == first.length() {
    return false
  }
  if non_empty.length() == 1 {
    return empty_in_first == 0 && !has_duplicate
  }
  // Compare row 0 against data rows 1..N for column type contrast.
  let mut type_contrast_cols = 0
  let num_cols = first.length()
  for c in 0..<num_cols {
    let mut non_empty_data = 0
    let mut typed_data = 0
    for r in 1..<non_empty.length() {
      match non_empty[r].get(c) {
        Some(cell) => {
          let kind = classify_cell(cell)
          match kind {
            Empty => ()
            _ => {
              non_empty_data += 1
              if is_typed_kind(kind) {
                typed_data += 1
              }
            }
          }
        }
        None => ()
      }
    }
    if non_empty_data > 0 && typed_data * 2 >= non_empty_data {
      type_contrast_cols += 1
    }
  }
  if type_contrast_cols > 0 {
    return true
  }
  // All columns are text in both row 0 and data rows.
  if has_duplicate || empty_in_first > 0 {
    return false
  }
  // Check identifier-style contrast: e.g. `name,role` vs `Alice,Engineer`.
  let mut first_all_ident_case = true
  let mut first_total_len = 0
  for cell in first {
    if !is_all_lower_or_upper_identifier(cell) {
      first_all_ident_case = false
    }
    first_total_len += cell.trim().to_owned().char_length()
  }
  let mut data_ident_case_cells = 0
  let mut data_cells = 0
  let mut data_total_len = 0
  for r in 1..<non_empty.length() {
    for cell in non_empty[r] {
      let t = cell.trim().to_owned()
      if !t.is_empty() {
        data_cells += 1
        data_total_len += t.char_length()
        if is_all_lower_or_upper_identifier(t) {
          data_ident_case_cells += 1
        }
      }
    }
  }
  if first_all_ident_case &&
    data_cells > 0 &&
    data_ident_case_cells * 2 < data_cells {
    return true
  }
  // Check length contrast: short column labels vs noticeably longer data text.
  if data_cells > 0 && first_total_len > 0 {
    let avg_first_x10 = first_total_len * 10 / first.length()
    let avg_data_x10 = data_total_len * 10 / data_cells
    if avg_data_x10 >= avg_first_x10 * 18 / 10 {
      return true
    }
  }
  false
}

///|
/// Counts how many fields in the first `max_rows` rows of `input` begin with
/// `quote` right at field boundary (start of line or immediately after `delimiter`).
fn count_wrapped_fields(
  input : String,
  delimiter : Char,
  quote : Char,
  max_rows : Int32,
) -> Int32 {
  let len = input.length()
  let mut pos = bom_start_offset(input)
  let delim_cp = delimiter.to_int()
  let quote_cp = quote.to_int()
  let mut wrapped = 0
  let mut rows = 0
  while pos < len && rows < max_rows {
    let mut row_done = false
    while !row_done && pos < len {
      let (cp, w) = peek_code_point(input, len, pos)
      if cp == quote_cp {
        pos += w
        let mut closed = false
        while pos < len {
          let (c, cw) = peek_code_point(input, len, pos)
          if c == quote_cp {
            let np = pos + cw
            if np < len {
              let (nc, nw) = peek_code_point(input, len, np)
              if nc == quote_cp {
                pos = np + nw
                continue
              }
            }
            pos = np
            closed = true
            break
          }
          pos += cw
        }
        if !closed {
          return -1
        }
        if pos >= len {
          wrapped += 1
          row_done = true
        } else {
          let (nc, nw) = peek_code_point(input, len, pos)
          if nc == delim_cp {
            wrapped += 1
            pos += nw
          } else if nc == 13 {
            wrapped += 1
            if pos + 1 < len && input.at(pos + 1).to_int() == 10 {
              pos += 2
            } else {
              pos += 1
            }
            row_done = true
          } else if nc == 10 {
            wrapped += 1
            pos += 1
            row_done = true
          } else {
            return -1
          }
        }
      } else {
        while pos < len {
          let (c, cw) = peek_code_point(input, len, pos)
          if c == delim_cp {
            pos += cw
            break
          } else if c == 13 {
            if pos + 1 < len && input.at(pos + 1).to_int() == 10 {
              pos += 2
            } else {
              pos += 1
            }
            row_done = true
            break
          } else if c == 10 {
            pos += 1
            row_done = true
            break
          } else if c == quote_cp {
            return -1
          } else {
            pos += cw
          }
        }
      }
    }
    rows += 1
  }
  wrapped
}

///|
/// Samples up to `max_rows` logical rows using `(delimiter, quote)` with
/// line-level syntax recovery so a single broken row near the top of a file
/// does not blind dialect sniffing. Returns `(rows, error_count)`.
fn sample_rows(
  input : String,
  delimiter : Char,
  quote : Char,
  max_rows : Int32,
) -> (Array[Array[String]], Int32) {
  let rows : Array[Array[String]] = []
  let mut error_count = 0
  let reader = CsvReader::new(input, delimiter~, quote~) catch {
    _ => return (rows, 1)
  }
  let len = reader.len
  let quote_cp = quote.to_int()
  let mut attempts = 0
  let max_attempts = max_rows * 2
  while rows.length() < max_rows && attempts < max_attempts && !reader.is_eof() {
    attempts += 1
    let start_pos = reader.pos
    let start_line = reader.line
    try {
      match reader.next_row() {
        Some(row) => rows.push(row)
        None => break
      }
    } catch {
      err => {
        error_count += 1
        let skip_pos = match err {
          UnterminatedQuote(line~, ..) =>
            if line > start_line {
              reader.last_quote_pos
            } else {
              start_pos
            }
          UnexpectedCharAfterQuote(line~, ..) =>
            if line > start_line {
              let (els, ele, _) = physical_line_bounds(input, len, reader.pos)
              let q_count = count_quote_in_slice(input, els, ele, quote_cp)
              if q_count > 0 && q_count % 2 == 0 {
                start_pos
              } else {
                reader.pos
              }
            } else {
              reader.pos
            }
          _ => reader.pos
        }
        let (_, _, next_pos) = physical_line_bounds(input, len, skip_pos)
        reader.pos = next_pos
        reader.line = start_line + 1
        reader.line_start = next_pos
        reader.col = 1
      }
    }
  }
  (rows, error_count)
}

///|
/// Scores a candidate `(delimiter, quote)` parse on the sampled rows.
fn score_sample(
  rows : Array[Array[String]],
  error_count : Int32,
  wrapped : Int32,
) -> Int32 {
  let non_empty : Array[Array[String]] = []
  for row in rows {
    if !(row.length() == 1 && row[0].trim().is_empty()) {
      non_empty.push(row)
    }
  }
  if non_empty.is_empty() {
    return 0
  }
  // Frequency map of column counts >= 2
  let freq : Map[Int32, Int32] = Map([])
  for row in non_empty {
    let cols = row.length()
    if cols >= 2 {
      freq[cols] = freq.get(cols).unwrap_or(0) + 1
    }
  }
  let mut mode_cols = 0
  let mut mode_freq = 0
  freq.each(fn(cols, count) {
    if count > mode_freq || (count == mode_freq && cols > mode_cols) {
      mode_freq = count
      mode_cols = cols
    }
  })
  if mode_cols < 2 || mode_freq == 0 {
    return 0
  }
  let total = non_empty.length()
  let consistency = mode_freq * 1000 / total // 0..1000
  let capped_cols = if mode_cols > 50 { 50 } else { mode_cols }
  let wrap_bonus = if wrapped > 0 { 500 } else { 0 }
  let mut score = consistency * 100 + capped_cols * 10 + wrap_bonus
  if error_count > 0 {
    // Penalize proportionally to error rate while keeping valid-row signal alive
    score = score * total / (total + error_count * 3)
  }
  score
}

///|
/// Returns `true` when `sample` (after any optional leading BOM) is empty or
/// contains only whitespace, without copying the entire string.
fn is_blank_after_bom(sample : String) -> Bool {
  let start = bom_start_offset(sample)
  let len = sample.length()
  if start >= len {
    return true
  }
  sample.unsafe_view(start~, end=len).trim().is_empty()
}

///|
/// Automatically sniffs the CSV `Dialect` (delimiter, quote character, and
/// header presence) from `sample`.
///
/// Inspects up to the first 20 logical rows (after stripping any leading UTF-8
/// BOM) across candidate delimiters `','`, `';'`, `'\t'`, and `'|'` and quote
/// characters `'"'` and `'\''`.
pub fn sniff_dialect(sample : String) -> Dialect {
  if is_blank_after_bom(sample) {
    return { delimiter: ',', quote: '"', has_header: false, }
  }
  let candidates : Array[Char] = [',', ';', '\t', '|']
  let max_rows = 20
  let mut best_delim = ','
  let mut best_quote = '"'
  let mut best_score = 0
  let mut best_rows : Array[Array[String]] = []
  for delim in candidates {
    let double_wrapped = count_wrapped_fields(sample, delim, '"', max_rows)
    let single_wrapped = count_wrapped_fields(sample, delim, '\'', max_rows)
    let chosen_quote = if double_wrapped > 0 {
      '"'
    } else if single_wrapped > 0 {
      '\''
    } else {
      '"'
    }
    let wrapped = if chosen_quote == '"' {
      double_wrapped
    } else {
      single_wrapped
    }
    let (rows, err_count) = sample_rows(sample, delim, chosen_quote, max_rows)
    let score = score_sample(rows, err_count, wrapped)
    if score > best_score {
      best_score = score
      best_delim = delim
      best_quote = chosen_quote
      best_rows = rows
    }
  }
  if best_score == 0 {
    // Single-column CSV (no multi-column delimiter found); still detect quote/header.
    let single_wrapped = count_wrapped_fields(sample, ',', '\'', max_rows)
    let double_wrapped = count_wrapped_fields(sample, ',', '"', max_rows)
    best_quote = if double_wrapped == 0 && single_wrapped > 0 {
      '\''
    } else {
      '"'
    }
    let (rows, _) = sample_rows(sample, ',', best_quote, max_rows)
    best_rows = rows
  }
  let has_header = detect_has_header(best_rows)
  { delimiter: best_delim, quote: best_quote, has_header, }
}

///|
/// Creates a streaming `CsvReader` configured from a `Dialect`.
pub fn CsvReader::from_dialect(
  input : String,
  dialect : Dialect,
) -> CsvReader raise CsvError {
  CsvReader::new(input, delimiter=dialect.delimiter, quote=dialect.quote)
}

///|
/// Parses CSV text using the delimiter and quote settings from `dialect`.
pub fn parse_csv_with_dialect(
  input : String,
  dialect : Dialect,
) -> Array[Array[String]] raise CsvError {
  parse_csv(input, delimiter=dialect.delimiter, quote=dialect.quote)
}

///|
/// Sniffs the dialect of `input` and parses all rows automatically.
pub fn parse_csv_auto(
  input : String,
) -> (Dialect, Array[Array[String]]) raise CsvError {
  let dialect = sniff_dialect(input)
  let rows = parse_csv_with_dialect(input, dialect)
  (dialect, rows)
}

///|
/// Parses CSV text into a `CsvTable` using `dialect`.
///
/// If `dialect.has_header` is `true`, row 0 is used as headers. If `false`,
/// all rows are kept as data rows and synthetic headers (`col_0`, `col_1`, ...)
/// are generated automatically.
pub fn parse_table_with_dialect(
  input : String,
  dialect : Dialect,
) -> CsvTable raise CsvError {
  let all_rows = parse_csv_with_dialect(input, dialect)
  if all_rows.is_empty() {
    return CsvTable::new([], [])
  }
  if dialect.has_header {
    let headers = all_rows[0]
    let data_rows : Array[Array[String]] = []
    for i in 1..<all_rows.length() {
      data_rows.push(all_rows[i])
    }
    CsvTable::new(headers, data_rows)
  } else {
    let mut max_cols = 0
    for row in all_rows {
      if row.length() > max_cols {
        max_cols = row.length()
      }
    }
    let headers : Array[String] = []
    for i in 0..<max_cols {
      headers.push("col_\{i}")
    }
    CsvTable::new(headers, all_rows)
  }
}

///|
/// Sniffs the dialect of `input` and parses it into a `CsvTable` automatically.
pub fn parse_table_auto(input : String) -> (Dialect, CsvTable) raise CsvError {
  let dialect = sniff_dialect(input)
  let table = parse_table_with_dialect(input, dialect)
  (dialect, table)
}

///|
/// Sniffs the dialect of `input`, parses it, and decodes rows against `schema`.
pub fn decode_with_schema_auto(
  input : String,
  schema : Schema,
) -> (Dialect, DecodeResult) raise CsvError {
  let dialect = sniff_dialect(input)
  let result = decode_with_schema(
    input,
    schema,
    delimiter=dialect.delimiter,
    quote=dialect.quote,
  )
  (dialect, result)
}
