///|
/// Supported column types for typed CSV schema decoding.
#derive(Eq, Debug)
pub(all) enum ColumnType {
  Int
  Float
  Bool
  Date
  Text
}

///|
pub impl Show for ColumnType with fn output(self, logger) {
  match self {
    Int => logger.write_string("Int")
    Float => logger.write_string("Float")
    Bool => logger.write_string("Bool")
    Date => logger.write_string("Date")
    Text => logger.write_string("Text")
  }
}

///|
/// Formats this `ColumnType` as a string.
pub fn ColumnType::to_string(self : ColumnType) -> String {
  Show::to_string(self)
}

///|
/// Calendar date (`YYYY-MM-DD`, ISO 8601) decoded from a `Date` column.
#derive(Eq, Debug)
pub struct Date {
  year : Int32
  month : Int32
  day : Int32
}

///|
/// Constructs a `Date` value.
pub fn Date::new(year : Int32, month : Int32, day : Int32) -> Date {
  { year, month, day, }
}

///|
fn pad_digits(n : Int32, width : Int32) -> String {
  let s = n.to_string()
  if s.length() >= width {
    s
  } else {
    String::make(width - s.length(), '0') + s
  }
}

///|
pub impl Show for Date with fn output(self, logger) {
  logger.write_string(
    "\{pad_digits(self.year, 4)}-\{pad_digits(self.month, 2)}-\{pad_digits(self.day, 2)}",
  )
}

///|
/// Formats this `Date` as `YYYY-MM-DD`.
pub fn Date::to_string(self : Date) -> String {
  Show::to_string(self)
}

///|
/// A typed cell value produced by schema decoding.
#derive(Eq, Debug)
pub(all) enum Value {
  IntVal(Int64)
  FloatVal(Double)
  BoolVal(Bool)
  DateVal(Date)
  TextVal(String)
  Null
}

///|
pub impl Show for Value with fn output(self, logger) {
  match self {
    IntVal(v) => logger.write_string(v.to_string())
    FloatVal(v) => logger.write_string(v.to_string())
    BoolVal(v) => logger.write_string(v.to_string())
    DateVal(v) => logger.write_string(v.to_string())
    TextVal(v) => logger.write_string(v)
    Null => logger.write_string("null")
  }
}

///|
/// Formats this `Value` as a string.
pub fn Value::to_string(self : Value) -> String {
  Show::to_string(self)
}

///|
/// Definition of a single expected column in a CSV `Schema`.
#derive(Eq, Debug)
pub struct ColumnDef {
  /// Header name of the column.
  name : String
  /// Expected data type for cells in this column.
  col_type : ColumnType
  /// When `true`, empty cells (or an absent column header) decode to `Value::Null`.
  optional : Bool
}

///|
/// Creates a `ColumnDef`.
pub fn ColumnDef::new(
  name : String,
  col_type : ColumnType,
  optional~ : Bool = false,
) -> ColumnDef {
  { name, col_type, optional, }
}

///|
/// Schema describing expected CSV columns and their types.
#derive(Eq, Debug)
pub struct Schema {
  columns : Array[ColumnDef]
}

///|
/// Creates a `Schema` from an array of `ColumnDef` definitions.
pub fn Schema::new(columns : Array[ColumnDef]) -> Schema {
  { columns, }
}

///|
/// Detailed error returned when a CSV cell or header violates the `Schema`.
#derive(Eq, Debug)
pub struct SchemaError {
  /// 1-based CSV row number (header row = 1, first data row = 2).
  row : Int32
  /// Name of the schema column that failed validation.
  column : String
  /// Expected column type.
  expected : ColumnType
  /// Actual raw cell text encountered (or `""` if empty/missing).
  actual : String
  /// Human-readable error message.
  message : String
}

///|
pub impl Show for SchemaError with fn output(self, logger) {
  logger.write_string(self.message)
}

///|
/// Formats this `SchemaError` as a human-readable string.
pub fn SchemaError::to_string(self : SchemaError) -> String {
  Show::to_string(self)
}

///|
/// A validated, typed CSV data row keyed by column name.
#derive(Eq, Debug)
pub struct TypedRow {
  /// 1-based CSV row number (header row = 1, first data row = 2).
  row_number : Int32
  values : Map[String, Value]
}

///|
/// Returns the 1-based CSV row number for this row.
pub fn TypedRow::row_number(self : TypedRow) -> Int32 {
  self.row_number
}

///|
/// Looks up a typed `Value` by column name.
pub fn TypedRow::get(self : TypedRow, column : String) -> Value? {
  self.values.get(column)
}

///|
/// Extracts an `Int64` value from `column`, or `None` if absent, null, or different type.
pub fn TypedRow::get_int(self : TypedRow, column : String) -> Int64? {
  match self.values.get(column) {
    Some(IntVal(v)) => Some(v)
    _ => None
  }
}

///|
/// Extracts a `Double` value from `column`, or `None` if absent, null, or different type.
pub fn TypedRow::get_float(self : TypedRow, column : String) -> Double? {
  match self.values.get(column) {
    Some(FloatVal(v)) => Some(v)
    _ => None
  }
}

///|
/// Extracts a `Bool` value from `column`, or `None` if absent, null, or different type.
pub fn TypedRow::get_bool(self : TypedRow, column : String) -> Bool? {
  match self.values.get(column) {
    Some(BoolVal(v)) => Some(v)
    _ => None
  }
}

///|
/// Extracts a `Date` value from `column`, or `None` if absent, null, or different type.
pub fn TypedRow::get_date(self : TypedRow, column : String) -> Date? {
  match self.values.get(column) {
    Some(DateVal(v)) => Some(v)
    _ => None
  }
}

///|
/// Extracts a `String` value from `column`, or `None` if absent, null, or different type.
pub fn TypedRow::get_text(self : TypedRow, column : String) -> String? {
  match self.values.get(column) {
    Some(TextVal(v)) => Some(v)
    _ => None
  }
}

///|
/// Returns `true` if `column` decoded to `Value::Null`.
pub fn TypedRow::is_null(self : TypedRow, column : String) -> Bool {
  match self.values.get(column) {
    Some(Null) => true
    _ => false
  }
}

///|
/// Result of decoding a CSV document against a `Schema`.
#derive(Eq, Debug)
pub struct DecodeResult {
  /// All rows that passed schema validation.
  rows : Array[TypedRow]
  /// All schema validation errors found across header and rows.
  errors : Array[SchemaError]
}

///|
/// Returns `true` when decoding produced zero schema errors.
pub fn DecodeResult::is_ok(self : DecodeResult) -> Bool {
  self.errors.is_empty()
}

///|
/// Returns the decoded valid rows.
pub fn DecodeResult::rows(self : DecodeResult) -> Array[TypedRow] {
  self.rows
}

///|
/// Returns the collected schema errors.
pub fn DecodeResult::errors(self : DecodeResult) -> Array[SchemaError] {
  self.errors
}

///|
fn is_ascii_digit(cu : Int32) -> Bool {
  cu >= 48 && cu <= 57
}

///|
/// Trims leading/trailing whitespace, returning `raw` directly without
/// allocating when neither boundary character is whitespace.
fn trim_fast(raw : String) -> String {
  let len = raw.length()
  if len == 0 {
    return raw
  }
  let first = raw.at(0).to_int()
  let last = raw.at(len - 1).to_int()
  if first > 32 && first < 127 && last > 32 && last < 127 {
    return raw
  }
  raw.trim().to_owned()
}

///|
/// Strictly parses a decimal base-10 integer string into `Int64`.
fn parse_int_cell(raw : String) -> Int64? {
  let trimmed = trim_fast(raw)
  let len = trimmed.length()
  if len == 0 {
    return None
  }
  let mut i = 0
  let first = trimmed.at(0).to_int()
  if first == 43 || first == 45 {
    // '+' or '-'
    if len == 1 {
      return None
    }
    i = 1
  }
  while i < len {
    if !is_ascii_digit(trimmed.at(i).to_int()) {
      return None
    }
    i += 1
  }
  Some(@string.parse_int64(trimmed)) catch {
    _ => None
  }
}

///|
/// Strictly parses a decimal floating-point number (rejecting NaN/Infinity).
fn parse_float_cell(raw : String) -> Double? {
  let trimmed = trim_fast(raw)
  let len = trimmed.length()
  if len == 0 {
    return None
  }
  let mut i = 0
  let first = trimmed.at(0).to_int()
  if first == 43 || first == 45 {
    i = 1
  }
  let mut has_digits = false
  while i < len && is_ascii_digit(trimmed.at(i).to_int()) {
    has_digits = true
    i += 1
  }
  if i < len && trimmed.at(i).to_int() == 46 {
    // '.'
    i += 1
    while i < len && is_ascii_digit(trimmed.at(i).to_int()) {
      has_digits = true
      i += 1
    }
  }
  if !has_digits {
    return None
  }
  if i < len {
    let ch = trimmed.at(i).to_int()
    if ch == 101 || ch == 69 {
      // 'e' or 'E'
      i += 1
      if i < len &&
        (trimmed.at(i).to_int() == 43 || trimmed.at(i).to_int() == 45) {
        i += 1
      }
      let mut exp_digits = false
      while i < len && is_ascii_digit(trimmed.at(i).to_int()) {
        exp_digits = true
        i += 1
      }
      if !exp_digits {
        return None
      }
    }
  }
  if i != len {
    return None
  }
  try {
    let v = @string.parse_double(trimmed)
    if v.is_nan() || v.is_inf() {
      None
    } else {
      Some(v)
    }
  } catch {
    _ => None
  }
}

///|
/// Parses a boolean cell (`true`/`false`/`1`/`0`/`yes`/`no`, case-insensitive).
fn parse_bool_cell(raw : String) -> Bool? {
  let trimmed = trim_fast(raw)
  let len = trimmed.length()
  if len == 0 || len > 5 {
    return None
  }
  let lower = trimmed.to_lower()
  match lower {
    "true" | "1" | "yes" => Some(true)
    "false" | "0" | "no" => Some(false)
    _ => None
  }
}

///|
fn is_leap_year(year : Int32) -> Bool {
  (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
}

///|
fn days_in_month(year : Int32, month : Int32) -> Int32 {
  match month {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => if is_leap_year(year) { 29 } else { 28 }
    _ => 0
  }
}

///|
/// Strictly parses an ISO 8601 calendar date (`YYYY-MM-DD`).
fn parse_date_cell(raw : String) -> Date? {
  let trimmed = trim_fast(raw)
  if trimmed.length() != 10 {
    return None
  }
  if trimmed.at(4).to_int() != 45 || trimmed.at(7).to_int() != 45 {
    // '-'
    return None
  }
  let d0 = trimmed.at(0).to_int()
  let d1 = trimmed.at(1).to_int()
  let d2 = trimmed.at(2).to_int()
  let d3 = trimmed.at(3).to_int()
  let d5 = trimmed.at(5).to_int()
  let d6 = trimmed.at(6).to_int()
  let d8 = trimmed.at(8).to_int()
  let d9 = trimmed.at(9).to_int()
  if !is_ascii_digit(d0) ||
    !is_ascii_digit(d1) ||
    !is_ascii_digit(d2) ||
    !is_ascii_digit(d3) ||
    !is_ascii_digit(d5) ||
    !is_ascii_digit(d6) ||
    !is_ascii_digit(d8) ||
    !is_ascii_digit(d9) {
    return None
  }
  let year = (d0 - 48) * 1000 + (d1 - 48) * 100 + (d2 - 48) * 10 + (d3 - 48)
  let month = (d5 - 48) * 10 + (d6 - 48)
  let day = (d8 - 48) * 10 + (d9 - 48)
  if month < 1 || month > 12 {
    return None
  }
  let max_day = days_in_month(year, month)
  if day < 1 || day > max_day {
    return None
  }
  Some({ year, month, day, })
}

///|
/// Decodes and validates a parsed `CsvTable` against `schema`.
///
/// Row numbers in `TypedRow` and `SchemaError` are 1-based CSV row numbers
/// (`1` = header row, `2` = first data row).
///
/// - Required columns missing from the header produce `SchemaError` at row 1.
/// - Optional columns (`optional = true`) missing from the header or having
///   empty cells decode to `Value::Null`.
/// - Rows with one or more type/missing-value errors are omitted from `rows`
///   and every failing cell is recorded in `errors`.
pub fn decode_table_with_schema(
  table : CsvTable,
  schema : Schema,
) -> DecodeResult {
  if table.headers.is_empty() && table.rows.is_empty() {
    return { rows: [], errors: [], }
  }
  let header_map : Map[String, Int32] = Map([])
  for i, h in table.headers {
    if !header_map.contains(h) {
      header_map[h] = i
    }
  }
  let errors : Array[SchemaError] = []
  let mut missing_required_col = false
  for col in schema.columns {
    if !header_map.contains(col.name) && !col.optional {
      missing_required_col = true
      errors.push({
        row: 1,
        column: col.name,
        expected: col.col_type,
        actual: "",
        message: "Schema error at row 1, column '\{col.name}': missing required \{col.col_type} column in header",
      })
    }
  }
  if missing_required_col {
    return { rows: [], errors, }
  }
  let decoded_rows : Array[TypedRow] = []
  for r_idx, raw_row in table.rows {
    let row_num = r_idx + 2
    let values : Map[String, Value] = Map([])
    let mut row_valid = true
    for col in schema.columns {
      match header_map.get(col.name) {
        None => values[col.name] = Null
        Some(col_idx) => {
          let raw_cell = raw_row.get(col_idx).unwrap_or("")
          let is_empty = match col.col_type {
            Text => raw_cell.is_empty()
            _ => raw_cell.trim().is_empty()
          }
          if is_empty {
            if col.optional {
              values[col.name] = Null
            } else {
              row_valid = false
              errors.push({
                row: row_num,
                column: col.name,
                expected: col.col_type,
                actual: raw_cell,
                message: "Schema error at row \{row_num}, column '\{col.name}': expected \{col.col_type}, got empty value",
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
                  row: row_num,
                  column: col.name,
                  expected: col.col_type,
                  actual: raw_cell,
                  message: "Schema error at row \{row_num}, column '\{col.name}': expected \{col.col_type}, got '\{raw_cell}'",
                })
              }
            }
          }
        }
      }
    }
    if row_valid {
      decoded_rows.push({ row_number: row_num, values, })
    }
  }
  { rows: decoded_rows, errors, }
}

///|
/// Parses CSV text (with header row and automatic BOM stripping) and validates
/// every row against `schema`.
///
/// Raises `CsvError` on malformed CSV syntax; returns type and missing-column
/// violations in `DecodeResult::errors`.
pub fn decode_with_schema(
  input : String,
  schema : Schema,
  delimiter~ : Char = ',',
  quote~ : Char = '"',
) -> DecodeResult raise CsvError {
  let table = parse_csv_with_header(input, delimiter~, quote~)
  decode_table_with_schema(table, schema)
}
