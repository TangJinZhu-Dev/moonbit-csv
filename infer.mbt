///|
/// Category of a structured CSV diagnostic produced by zero-config parsing,
/// schema validation, header normalization, or primary-key diffing.
#derive(Eq, Debug)
pub(all) enum DiagnosticKind {
  /// CSV syntax error (unterminated quote, bare quote, unexpected char, or ragged column count).
  SyntaxError
  /// Cell value failed validation against the expected `ColumnType`.
  TypeError
  /// Required column cell was empty or missing.
  MissingValue
  /// Header cell was empty and automatically named `col_N`.
  EmptyHeader
  /// Duplicate header name was disambiguated with a numeric suffix (`name_2`, ...).
  DuplicateHeader
  /// Column contained no non-empty values across all data rows.
  EmptyColumn
  /// Duplicate primary key encountered during `diff_by_key`.
  DuplicateKey
  /// Missing key column or empty/null primary key encountered during `diff_by_key`.
  MissingKey
}

///|
pub impl Show for DiagnosticKind with fn output(self, logger) {
  match self {
    SyntaxError => logger.write_string("SyntaxError")
    TypeError => logger.write_string("TypeError")
    MissingValue => logger.write_string("MissingValue")
    EmptyHeader => logger.write_string("EmptyHeader")
    DuplicateHeader => logger.write_string("DuplicateHeader")
    EmptyColumn => logger.write_string("EmptyColumn")
    DuplicateKey => logger.write_string("DuplicateKey")
    MissingKey => logger.write_string("MissingKey")
  }
}

///|
/// Formats this `DiagnosticKind` as a string.
pub fn DiagnosticKind::to_string(self : DiagnosticKind) -> String {
  Show::to_string(self)
}

///|
/// Unified diagnostic record with 1-based `line`, 1-based `col`, and `field` name.
#derive(Eq, Debug)
pub struct Diagnostic {
  /// 1-based physical line number (header row = 1, data rows >= 2).
  line : Int32
  /// 1-based column index (or character column for syntax errors).
  col : Int32
  /// Normalized column/field name (empty string for row-level syntax errors).
  field : String
  /// Diagnostic category.
  kind : DiagnosticKind
  /// Raw offending cell text, key, or physical line snippet.
  actual : String
  /// Human-readable diagnostic description.
  message : String
}

///|
pub impl Show for Diagnostic with fn output(self, logger) {
  if self.field.is_empty() {
    logger.write_string(
      "[\{self.kind}] line \{self.line}, col \{self.col}: \{self.message}",
    )
  } else {
    logger.write_string(
      "[\{self.kind}] line \{self.line}, col \{self.col}, field '\{self.field}': \{self.message}",
    )
  }
}

///|
/// Formats this `Diagnostic` as a human-readable string.
pub fn Diagnostic::to_string(self : Diagnostic) -> String {
  Show::to_string(self)
}

///|
/// Unified typed table model shared across zero-config parsing, primary-key
/// diffing (`diff_by_key`), and typed filtering/projection (`filter`/`select`).
#derive(Eq, Debug)
pub struct TypedTable {
  schema : Schema
  rows : Array[TypedRow]
}

///|
/// Constructs a `TypedTable` from a `Schema` and validated `TypedRow`s.
pub fn TypedTable::new(schema : Schema, rows : Array[TypedRow]) -> TypedTable {
  { schema, rows, }
}

///|
/// Returns the table's `Schema`.
pub fn TypedTable::schema(self : TypedTable) -> Schema {
  self.schema
}

///|
/// Returns the table's validated `TypedRow`s.
pub fn TypedTable::rows(self : TypedTable) -> Array[TypedRow] {
  self.rows
}

///|
/// Returns the number of data rows in this `TypedTable`.
pub fn TypedTable::row_count(self : TypedTable) -> Int32 {
  self.rows.length()
}

///|
/// Returns the number of columns defined in this `TypedTable`'s schema.
pub fn TypedTable::column_count(self : TypedTable) -> Int32 {
  self.schema.columns.length()
}

///|
/// Returns the ordered column names of this `TypedTable`.
pub fn TypedTable::column_names(self : TypedTable) -> Array[String] {
  let names : Array[String] = []
  for col in self.schema.columns {
    names.push(col.name)
  }
  names
}

///|
/// Converts a `TypedTable` into a string `CsvTable` (`Value::Null` becomes `""`).
pub fn TypedTable::to_csv_table(self : TypedTable) -> CsvTable {
  let headers = self.column_names()
  let out_rows : Array[Array[String]] = []
  for row in self.rows {
    let cells : Array[String] = []
    for name in headers {
      match row.get(name) {
        Some(Null) | None => cells.push("")
        Some(v) => cells.push(v.to_string())
      }
    }
    out_rows.push(cells)
  }
  CsvTable::new(headers, out_rows)
}

///|
/// Serializes this `TypedTable` back to CSV text.
pub fn TypedTable::to_csv(
  self : TypedTable,
  delimiter~ : Char = ',',
  line_ending~ : String = "\n",
  quote~ : Char = '"',
) -> String {
  self.to_csv_table().to_csv(delimiter~, line_ending~, quote~)
}

///|
/// Result of normalizing potentially dirty CSV headers (empty headers,
/// duplicate header names, ragged extra columns, and all-empty spacer columns).
#derive(Eq, Debug)
pub struct HeaderReport {
  /// Cleaned, unique header names.
  headers : Array[String]
  /// Names of columns whose data cells are completely empty across sampled rows.
  empty_columns : Array[String]
  /// Structured warnings emitted during header cleaning.
  warnings : Array[Diagnostic]
}

///|
fn alloc_unique_name(base : String, used : Map[String, Bool]) -> String {
  if !used.contains(base) {
    used[base] = true
    return base
  }
  let mut suffix = 2
  while true {
    let candidate = "\{base}_\{suffix}"
    if !used.contains(candidate) {
      used[candidate] = true
      return candidate
    }
    suffix += 1
  }
  base
}

///|
/// Normalizes raw header cells against `rows`:
/// - Trims surrounding whitespace on header names
/// - Names empty or missing header cells `col_N` (0-based index, collision-safe)
/// - Disambiguates duplicate header names with `_2`, `_3`, ... suffixes
/// - Detects completely empty columns (`empty_columns`)
pub fn normalize_headers(
  raw_headers : Array[String],
  rows : Array[Array[String]],
) -> HeaderReport {
  let mut max_cols = raw_headers.length()
  for row in rows {
    if row.length() > max_cols {
      max_cols = row.length()
    }
  }
  let headers : Array[String] = []
  let empty_columns : Array[String] = []
  let warnings : Array[Diagnostic] = []
  let used : Map[String, Bool] = Map([])
  for c in 0..<max_cols {
    let raw = raw_headers.get(c).unwrap_or("")
    let trimmed = raw.trim().to_owned()
    let col_1based = c + 1
    let final_name = if trimmed.is_empty() {
      let base = "col_\{c}"
      let name = alloc_unique_name(base, used)
      warnings.push({
        line: 1,
        col: col_1based,
        field: name,
        kind: EmptyHeader,
        actual: raw,
        message: "Empty header at column \{col_1based}; renamed to '\{name}'",
      })
      name
    } else if used.contains(trimmed) {
      let name = alloc_unique_name(trimmed, used)
      warnings.push({
        line: 1,
        col: col_1based,
        field: name,
        kind: DuplicateHeader,
        actual: trimmed,
        message: "Duplicate header '\{trimmed}' at column \{col_1based}; renamed to '\{name}'",
      })
      name
    } else {
      used[trimmed] = true
      trimmed
    }
    headers.push(final_name)
    if !rows.is_empty() {
      let mut all_empty = true
      for row in rows {
        match row.get(c) {
          Some(cell) =>
            if !cell.trim().is_empty() {
              all_empty = false
              break
            }
          None => ()
        }
      }
      if all_empty {
        empty_columns.push(final_name)
        warnings.push({
          line: 1,
          col: col_1based,
          field: final_name,
          kind: EmptyColumn,
          actual: "",
          message: "Column '\{final_name}' has only empty values",
        })
      }
    }
  }
  { headers, empty_columns, warnings, }
}

///|
/// Normalizes a `CsvTable`'s headers (empty headers -> `col_N`, duplicates ->
/// `name_2`, ragged widths expanded) and returns `(normalized_table, report)`.
pub fn normalize_table(table : CsvTable) -> (CsvTable, HeaderReport) {
  let report = normalize_headers(table.headers, table.rows)
  (CsvTable::new(report.headers, table.rows), report)
}

///|
/// Returns `true` when `raw` is an explicit textual boolean literal
/// (`true`, `false`, `yes`, `no`), excluding numeric `0`/`1`.
fn is_strict_bool_literal(raw : String) -> Bool {
  let lower = raw.trim().to_owned().to_lower()
  match lower {
    "true" | "false" | "yes" | "no" => true
    _ => false
  }
}

///|
/// Infers a single column's `(ColumnType, optional)` from sampled cells.
fn infer_column_type(
  rows : Array[Array[String]],
  col_idx : Int32,
  limit : Int32,
  strict : Bool,
) -> (ColumnType, Bool) {
  let mut empty_count = 0
  let mut non_empty = 0
  let mut date_ok = 0
  let mut int_ok = 0
  let mut float_ok = 0
  let mut bool_ok = 0
  let mut strict_bool_ok = 0
  for r in 0..<limit {
    let raw = rows[r].get(col_idx).unwrap_or("")
    let trimmed = raw.trim().to_owned()
    if trimmed.is_empty() {
      empty_count += 1
    } else {
      non_empty += 1
      if parse_date_cell(trimmed) is Some(_) {
        date_ok += 1
      }
      if parse_int_cell(trimmed) is Some(_) {
        int_ok += 1
      }
      if parse_float_cell(trimmed) is Some(_) {
        float_ok += 1
      }
      if parse_bool_cell(trimmed) is Some(_) {
        bool_ok += 1
        if is_strict_bool_literal(trimmed) {
          strict_bool_ok += 1
        }
      }
    }
  }
  let optional = empty_count > 0 || non_empty == 0
  if non_empty == 0 {
    return (Text, true)
  }
  // Exact 100% consensus first (with Int widening to Float when mixed).
  if date_ok == non_empty {
    return (Date, optional)
  }
  if int_ok == non_empty {
    return (Int, optional)
  }
  if float_ok == non_empty {
    return (Float, optional)
  }
  if bool_ok == non_empty && strict_bool_ok > 0 {
    return (Bool, optional)
  }
  // Majority inference (>= 75% for >= 4 non-empty samples) so dirty outliers
  // can be surfaced as TypeError diagnostics during full-table validation.
  if !strict && non_empty >= 4 {
    if date_ok * 4 >= non_empty * 3 {
      return (Date, optional)
    }
    if int_ok * 4 >= non_empty * 3 && float_ok == int_ok {
      return (Int, optional)
    }
    if float_ok * 4 >= non_empty * 3 {
      return (Float, optional)
    }
    if bool_ok * 4 >= non_empty * 3 && strict_bool_ok > 0 {
      return (Bool, optional)
    }
  }
  (Text, optional)
}

///|
/// Infers a typed `Schema` from raw headers and data rows.
///
/// Automatically normalizes dirty headers (empty -> `col_N`, duplicate ->
/// `name_2`) and inspects up to `sample_size` rows (all rows when `sample_size <= 0`).
/// When `strict = false` (default), columns with >= 75% typed majority (with at
/// least 4 non-empty cells) retain their inferred type so dirty outlier cells
/// are reported during validation; when `strict = true`, 100% consensus is required.
pub fn infer_schema_from_rows(
  headers : Array[String],
  rows : Array[Array[String]],
  sample_size~ : Int32 = 100,
  strict~ : Bool = false,
) -> Schema {
  let report = normalize_headers(headers, rows)
  let limit = if sample_size <= 0 || sample_size > rows.length() {
    rows.length()
  } else {
    sample_size
  }
  let cols : Array[ColumnDef] = []
  for c, name in report.headers {
    let (col_type, optional) = infer_column_type(rows, c, limit, strict)
    cols.push(ColumnDef::new(name, col_type, optional~))
  }
  Schema::new(cols)
}

///|
/// Infers a typed `Schema` from a `CsvTable`.
///
/// Normalizes dirty headers (`col_N` / duplicate suffixes), detects `optional`
/// columns from empty cells, and infers `Int`/`Float`/`Bool`/`Date`/`Text`.
pub fn infer_schema(
  table : CsvTable,
  sample_size~ : Int32 = 100,
  strict~ : Bool = false,
) -> Schema {
  infer_schema_from_rows(table.headers, table.rows, sample_size~, strict~)
}

///|
/// Infers a schema from `table` (normalizing dirty headers first) and decodes
/// the entire table, returning `(schema, DecodeResult, HeaderReport)`.
pub fn infer_and_decode(
  table : CsvTable,
  sample_size~ : Int32 = 100,
  strict~ : Bool = false,
) -> (Schema, DecodeResult, HeaderReport) {
  let (clean_table, report) = normalize_table(table)
  let schema = infer_schema(clean_table, sample_size~, strict~)
  let decoded = decode_table_with_schema(clean_table, schema)
  (schema, decoded, report)
}

///|
/// Result of the zero-config `parse_any` / `diagnose_any` pipeline:
/// encoding sniff -> decode -> dialect sniff -> header cleanup & schema
/// inference -> streaming validation with `line`/`col`/`field` diagnostics.
#derive(Eq, Debug)
pub struct ParseAnyResult {
  /// Automatically detected character encoding.
  encoding : Encoding
  /// Automatically sniffed CSV dialect.
  dialect : Dialect
  /// Automatically inferred (and header-normalized) schema.
  schema : Schema
  /// Validated typed data rows.
  rows : Array[TypedRow]
  /// Syntax and schema validation errors (`line`, `col`, `field`).
  errors : Array[Diagnostic]
  /// Structural warnings (empty headers, duplicate headers, all-empty columns).
  warnings : Array[Diagnostic]
  /// Names of columns that were completely empty across all data rows.
  empty_columns : Array[String]
  /// Total number of non-header rows scanned from the stream.
  total_data_rows : Int32
}

///|
/// Returns `true` when zero syntax/validation errors were recorded.
pub fn ParseAnyResult::is_ok(self : ParseAnyResult) -> Bool {
  self.errors.is_empty()
}

///|
/// Views the validated rows and inferred schema as a unified `TypedTable`.
pub fn ParseAnyResult::to_typed_table(self : ParseAnyResult) -> TypedTable {
  TypedTable::new(self.schema, self.rows)
}

///|
/// Returns all diagnostics (`errors` followed by `warnings`).
pub fn ParseAnyResult::all_diagnostics(
  self : ParseAnyResult,
) -> Array[Diagnostic] {
  let all : Array[Diagnostic] = []
  for e in self.errors {
    all.push(e)
  }
  for w in self.warnings {
    all.push(w)
  }
  all
}

///|
/// Formats a compact human-readable summary of the zero-config pipeline result.
pub fn ParseAnyResult::summary(self : ParseAnyResult) -> String {
  let buf = StringBuilder()
  buf.write_string(
    "encoding=\{self.encoding}, dialect=\{self.dialect}, cols=\{self.schema.columns.length()}, valid_rows=\{self.rows.length()}/\{self.total_data_rows}, errors=\{self.errors.length()}, warnings=\{self.warnings.length()}",
  )
  if !self.empty_columns.is_empty() {
    buf.write_string(", empty_columns=[")
    for i, name in self.empty_columns {
      if i > 0 {
        buf.write_string(", ")
      }
      buf.write_string(name)
    }
    buf.write_string("]")
  }
  buf.to_string()
}

///|
/// Reads the next syntactically valid row from `reader`, skipping malformed
/// lines and appending `SyntaxError` diagnostics with 1-based physical `line`/`col`.
fn next_recovered_row(
  reader : CsvReader,
  input : String,
  quote_cp : Int32,
  strict_columns : Bool,
  expected_cols : Ref[Int32?],
  errors : Array[Diagnostic],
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
                  errors.push({
                    line: start_line,
                    col: start_col,
                    field: "",
                    kind: SyntaxError,
                    actual: raw_line,
                    message: err.to_string(),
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
            let (ls, le, next_pos) = physical_line_bounds(input, len, start_pos)
            let raw_line = input.unsafe_substring(start=ls, end=le)
            errors.push({
              line: err_line,
              col: err_col,
              field: "",
              kind: SyntaxError,
              actual: raw_line,
              message: err.to_string(),
            })
            reader.pos = next_pos
            reader.line = start_line + 1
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
                let (sls, sle, snext) = physical_line_bounds(
                  input, len, start_pos,
                )
                let raw_line = input.unsafe_substring(start=sls, end=sle)
                let q_col = first_quote_col_in_slice(input, sls, sle, quote_cp)
                let root_err = UnterminatedQuote(line=start_line, col=q_col)
                errors.push({
                  line: start_line,
                  col: q_col,
                  field: "",
                  kind: SyntaxError,
                  actual: raw_line,
                  message: root_err.to_string(),
                })
                reader.pos = snext
                reader.line = start_line + 1
                reader.col = 1
              } else {
                let raw_line = input.unsafe_substring(start=els, end=ele)
                errors.push({
                  line: err_line,
                  col: err_col,
                  field: "",
                  kind: SyntaxError,
                  actual: raw_line,
                  message: err.to_string(),
                })
                reader.pos = enext
                reader.line = err_line + 1
                reader.col = 1
              }
            } else {
              let (ls, le, next_pos) = physical_line_bounds(
                input,
                len,
                reader.pos,
              )
              let raw_line = input.unsafe_substring(start=ls, end=le)
              errors.push({
                line: err_line,
                col: err_col,
                field: "",
                kind: SyntaxError,
                actual: raw_line,
                message: err.to_string(),
              })
              reader.pos = next_pos
              reader.line = err_line + 1
              reader.col = 1
            }
          _ => {
            let (ls, le, next_pos) = physical_line_bounds(
              input,
              len,
              reader.pos,
            )
            let raw_line = input.unsafe_substring(start=ls, end=le)
            errors.push({
              line: err_line,
              col: err_col,
              field: "",
              kind: SyntaxError,
              actual: raw_line,
              message: err.to_string(),
            })
            reader.pos = next_pos
            reader.line = err_line + 1
            reader.col = 1
          }
        }
      }
    }
  }
  None
}

///|
/// Validates a single raw CSV row against `schema`, appending field-level
/// `Diagnostic`s (with 1-based `line`, 1-based `col`, and `field` name) to `errors`.
fn validate_stream_row(
  raw_row : Array[String],
  line_num : Int32,
  schema : Schema,
  non_empty_seen : Array[Bool],
  errors : Array[Diagnostic],
) -> TypedRow? {
  let values : Map[String, Value] = Map([])
  let mut row_valid = true
  for c, col in schema.columns {
    let raw_cell = raw_row.get(c).unwrap_or("")
    if !raw_cell.trim().is_empty() {
      non_empty_seen[c] = true
    }
    let is_empty = match col.col_type {
      Text => raw_cell.is_empty()
      _ => raw_cell.trim().is_empty()
    }
    let col_1based = c + 1
    if is_empty {
      if col.optional {
        values[col.name] = Null
      } else {
        row_valid = false
        errors.push({
          line: line_num,
          col: col_1based,
          field: col.name,
          kind: MissingValue,
          actual: raw_cell,
          message: "expected \{col.col_type}, got empty value",
        })
      }
    } else {
      let parsed : Value? = match col.col_type {
        Int =>
          match parse_int_cell(raw_cell) {
            Some(v) => Some(IntVal(v))
            None => None
          }
        Float =>
          match parse_float_cell(raw_cell) {
            Some(v) => Some(FloatVal(v))
            None => None
          }
        Bool =>
          match parse_bool_cell(raw_cell) {
            Some(v) => Some(BoolVal(v))
            None => None
          }
        Date =>
          match parse_date_cell(raw_cell) {
            Some(v) => Some(DateVal(v))
            None => None
          }
        Text => Some(TextVal(raw_cell))
      }
      match parsed {
        Some(v) => values[col.name] = v
        None => {
          row_valid = false
          errors.push({
            line: line_num,
            col: col_1based,
            field: col.name,
            kind: TypeError,
            actual: raw_cell,
            message: "expected \{col.col_type}, got '\{raw_cell}'",
          })
        }
      }
    }
  }
  if row_valid {
    Some({ row_number: line_num, values, })
  } else {
    None
  }
}

///|
/// Zero-config entry point for arbitrary raw CSV `bytes`:
/// 1. Detects encoding (`UTF-8` / `UTF-8-BOM` / `GBK` / `UTF-16LE` / `UTF-16BE`) and decodes to text.
/// 2. Sniffs CSV dialect (delimiter, quote, header presence).
/// 3. Streams rows with syntax error recovery, buffering only the first `sample_size`
///    data rows to normalize dirty headers and infer column types (`Schema`).
/// 4. Validates all rows in a streaming pass, recording `line`/`col`/`field` diagnostics.
pub fn parse_any(
  bytes : Bytes,
  sample_size~ : Int32 = 100,
  strict_columns~ : Bool = false,
  has_header~ : Bool? = None,
) -> ParseAnyResult {
  let (text, encoding) = decode_bytes(bytes)
  let dialect = sniff_dialect(text)
  let use_header = has_header.unwrap_or(dialect.has_header)
  let errors : Array[Diagnostic] = []
  let warnings : Array[Diagnostic] = []
  let empty_columns : Array[String] = []
  let reader = CsvReader::from_dialect(text, dialect) catch {
    err => {
      errors.push({
        line: 1,
        col: 1,
        field: "",
        kind: SyntaxError,
        actual: "",
        message: err.to_string(),
      })
      return {
        encoding,
        dialect,
        schema: Schema::new([]),
        rows: [],
        errors,
        warnings,
        empty_columns,
        total_data_rows: 0,
      }
    }
  }
  let quote_cp = dialect.quote.to_int()
  let expected_cols : Ref[Int32?] = Ref(None)
  let first = next_recovered_row(
    reader, text, quote_cp, strict_columns, expected_cols, errors,
  )
  match first {
    None =>
      return {
        encoding,
        dialect,
        schema: Schema::new([]),
        rows: [],
        errors,
        warnings,
        empty_columns,
        total_data_rows: 0,
      }
    Some((first_line, first_row)) => {
      let raw_headers : Array[String] = []
      let sample_buffer : Array[(Int32, Array[String])] = []
      let sample_rows_only : Array[Array[String]] = []
      if use_header {
        for h in first_row {
          raw_headers.push(h)
        }
      } else {
        sample_buffer.push((first_line, first_row))
        sample_rows_only.push(first_row)
      }
      let target_sample = if sample_size <= 0 { 100 } else { sample_size }
      while sample_buffer.length() < target_sample {
        match
          next_recovered_row(
            reader, text, quote_cp, strict_columns, expected_cols, errors,
          ) {
          Some((ln, r)) => {
            sample_buffer.push((ln, r))
            sample_rows_only.push(r)
          }
          None => break
        }
      }
      // Build synthetic headers if headerless, or normalize dirty headers if present.
      let clean_headers : Array[String] = []
      if use_header {
        let hdr_report = normalize_headers(raw_headers, [])
        // Expand if any sampled data row is wider than the header row.
        let mut max_cols = raw_headers.length()
        for r in sample_rows_only {
          if r.length() > max_cols {
            max_cols = r.length()
          }
        }
        let full_report = if max_cols > raw_headers.length() {
          normalize_headers(raw_headers, sample_rows_only)
        } else {
          hdr_report
        }
        for h in full_report.headers {
          clean_headers.push(h)
        }
        // Keep only EmptyHeader / DuplicateHeader warnings now; EmptyColumn is
        // computed accurately across the entire stream below.
        for w in full_report.warnings {
          match w.kind {
            EmptyColumn => ()
            _ => warnings.push(w)
          }
        }
      } else {
        let mut max_cols = 0
        for r in sample_rows_only {
          if r.length() > max_cols {
            max_cols = r.length()
          }
        }
        for c in 0..<max_cols {
          clean_headers.push("col_\{c}")
        }
      }
      // Infer column types from the sampled rows.
      let cols : Array[ColumnDef] = []
      let non_empty_seen : Array[Bool] = []
      for c, name in clean_headers {
        let (col_type, optional) = infer_column_type(
          sample_rows_only,
          c,
          sample_rows_only.length(),
          false,
        )
        cols.push(ColumnDef::new(name, col_type, optional~))
        non_empty_seen.push(false)
      }
      let schema = Schema::new(cols)
      // Validate sampled rows first, then stream all remaining rows on the fly.
      let valid_rows : Array[TypedRow] = []
      let mut total_data_rows = 0
      for pair in sample_buffer {
        let (ln, r) = pair
        total_data_rows += 1
        match validate_stream_row(r, ln, schema, non_empty_seen, errors) {
          Some(typed) => valid_rows.push(typed)
          None => ()
        }
      }
      while true {
        match
          next_recovered_row(
            reader, text, quote_cp, strict_columns, expected_cols, errors,
          ) {
          Some((ln, r)) => {
            total_data_rows += 1
            match validate_stream_row(r, ln, schema, non_empty_seen, errors) {
              Some(typed) => valid_rows.push(typed)
              None => ()
            }
          }
          None => break
        }
      }
      // Record columns that remained empty across the entire stream.
      if total_data_rows > 0 {
        for c, seen in non_empty_seen {
          if !seen {
            let name = schema.columns[c].name
            empty_columns.push(name)
            warnings.push({
              line: 1,
              col: c + 1,
              field: name,
              kind: EmptyColumn,
              actual: "",
              message: "Column '\{name}' has only empty values across all \{total_data_rows} rows",
            })
          }
        }
      }
      {
        encoding,
        dialect,
        schema,
        rows: valid_rows,
        errors,
        warnings,
        empty_columns,
        total_data_rows,
      }
    }
  }
}

///|
/// Strict zero-config diagnostic entry point for raw CSV `bytes`.
///
/// Runs the full `parse_any` pipeline with `strict_columns=true` so ragged
/// column-count mismatches are also flagged alongside syntax, schema, and
/// dirty-header/empty-column diagnostics.
pub fn diagnose_any(
  bytes : Bytes,
  sample_size~ : Int32 = 100,
  has_header~ : Bool? = None,
) -> ParseAnyResult {
  parse_any(bytes, sample_size~, strict_columns=true, has_header~)
}
