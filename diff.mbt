///|
/// A single field-level modification detected between two matched rows.
#derive(Eq, Debug)
pub struct FieldChange {
  /// Column name whose value changed.
  field : String
  /// Value in the `old` table (`Value::Null` if absent/null).
  old_value : Value
  /// Value in the `new` table (`Value::Null` if absent/null).
  new_value : Value
}

///|
pub impl Show for FieldChange with fn output(self, logger) {
  logger.write_string("\{self.field}: \{self.old_value} -> \{self.new_value}")
}

///|
/// Formats this `FieldChange` as `field: old -> new`.
pub fn FieldChange::to_string(self : FieldChange) -> String {
  Show::to_string(self)
}

///|
/// A row present in both `old` and `new` tables under the same primary key
/// whose non-key fields changed.
#derive(Eq, Debug)
pub struct RowDiff {
  /// Canonical string representation of the matched primary key.
  key : String
  /// Original row from the `old` table.
  old_row : TypedRow
  /// Updated row from the `new` table.
  new_row : TypedRow
  /// Ordered list of field-level `old -> new` changes.
  changes : Array[FieldChange]
}

///|
pub impl Show for RowDiff with fn output(self, logger) {
  let buf = StringBuilder()
  buf.write_string("key=\{self.key} [")
  for i, ch in self.changes {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string(ch.to_string())
  }
  buf.write_string("]")
  logger.write_string(buf.to_string())
}

///|
/// Formats this `RowDiff` as a concise summary.
pub fn RowDiff::to_string(self : RowDiff) -> String {
  Show::to_string(self)
}

///|
/// Result of comparing two tables by primary key (`diff_by_key`).
#derive(Eq, Debug)
pub struct DiffResult {
  /// Name of the primary-key column used for matching.
  key_column : String
  /// Rows present only in `new`.
  added : Array[TypedRow]
  /// Rows present only in `old`.
  removed : Array[TypedRow]
  /// Rows present in both tables with one or more changed fields.
  changed : Array[RowDiff]
  /// Count of matched rows with identical values across all columns.
  unchanged_count : Int32
  /// Diagnostics for missing key columns, empty/null keys, or duplicate keys.
  diagnostics : Array[Diagnostic]
}

///|
/// Returns `true` when no key diagnostics (missing/duplicate keys) occurred.
pub fn DiffResult::is_ok(self : DiffResult) -> Bool {
  self.diagnostics.is_empty()
}

///|
/// Returns `true` when at least one row was added, removed, or changed.
pub fn DiffResult::has_changes(self : DiffResult) -> Bool {
  !self.added.is_empty() || !self.removed.is_empty() || !self.changed.is_empty()
}

///|
/// Formats a compact summary of the diff counts and diagnostics.
pub fn DiffResult::summary(self : DiffResult) -> String {
  "key='\{self.key_column}': +\{self.added.length()} added, -\{self.removed.length()} removed, ~\{self.changed.length()} changed, =\{self.unchanged_count} unchanged, \{self.diagnostics.length()} diagnostics"
}

///|
/// Exact semantic equality between two `Value`s (treats numerically equal
/// `IntVal` and `FloatVal` as equal without losing precision above 2^53).
fn values_equal(a : Value, b : Value) -> Bool {
  match (a, b) {
    (IntVal(x), IntVal(y)) => x == y
    (FloatVal(x), FloatVal(y)) => x == y
    (IntVal(x), FloatVal(y)) => compare_int64_double(x, y) == Some(0)
    (FloatVal(x), IntVal(y)) => compare_int64_double(y, x) == Some(0)
    (BoolVal(x), BoolVal(y)) => x == y
    (DateVal(x), DateVal(y)) => x == y
    (TextVal(x), TextVal(y)) => x == y
    (Null, Null) => true
    _ => false
  }
}

///|
fn find_column_1based(schema : Schema, name : String) -> Int32? {
  for i, col in schema.columns {
    if col.name == name {
      return Some(i + 1)
    }
  }
  None
}

///|
fn extract_key_string(row : TypedRow, key_column : String) -> String? {
  match row.get(key_column) {
    None | Some(Null) => None
    Some(TextVal(s)) => {
      let t = trim_fast(s)
      if t.is_empty() {
        None
      } else {
        Some(t)
      }
    }
    Some(FloatVal(f)) => if f == 0.0 { Some("0") } else { Some(f.to_string()) }
    Some(v) => Some(v.to_string())
  }
}

///|
/// Indexes rows of `table` by `key_column`, recording `MissingKey` and
/// `DuplicateKey` diagnostics while preserving first-occurrence order.
fn index_rows_by_key(
  table : TypedTable,
  key_column : String,
  key_col_1based : Int32,
  side : String,
  diagnostics : Array[Diagnostic],
) -> (Array[String], Map[String, TypedRow]) {
  let order : Array[String] = []
  let index : Map[String, TypedRow] = Map([])
  for row in table.rows {
    match extract_key_string(row, key_column) {
      None =>
        diagnostics.push({
          line: row.row_number,
          col: key_col_1based,
          field: key_column,
          kind: MissingKey,
          actual: "",
          message: "Missing or empty key in \{side} table at line \{row.row_number}",
        })
      Some(k) =>
        if index.contains(k) {
          diagnostics.push({
            line: row.row_number,
            col: key_col_1based,
            field: key_column,
            kind: DuplicateKey,
            actual: k,
            message: "Duplicate key '\{k}' in \{side} table at line \{row.row_number}",
          })
        } else {
          order.push(k)
          index[k] = row
        }
    }
  }
  (order, index)
}

///|
/// Compares two `TypedTable`s by `key_column`, returning added rows, removed
/// rows, field-level `old -> new` changes for modified rows, and structured
/// diagnostics for missing key columns, empty/null keys, or duplicate keys.
pub fn diff_by_key(
  old : TypedTable,
  new : TypedTable,
  key_column : String,
) -> DiffResult {
  let diagnostics : Array[Diagnostic] = []
  let old_key_col = find_column_1based(old.schema, key_column)
  let new_key_col = find_column_1based(new.schema, key_column)
  if old_key_col is None {
    diagnostics.push({
      line: 1,
      col: 0,
      field: key_column,
      kind: MissingKey,
      actual: "",
      message: "Key column '\{key_column}' not found in old table",
    })
  }
  if new_key_col is None {
    diagnostics.push({
      line: 1,
      col: 0,
      field: key_column,
      kind: MissingKey,
      actual: "",
      message: "Key column '\{key_column}' not found in new table",
    })
  }
  if !diagnostics.is_empty() {
    return {
      key_column,
      added: [],
      removed: [],
      changed: [],
      unchanged_count: 0,
      diagnostics,
    }
  }
  let (old_order, old_index) = index_rows_by_key(
    old,
    key_column,
    old_key_col.unwrap(),
    "old",
    diagnostics,
  )
  let (new_order, new_index) = index_rows_by_key(
    new,
    key_column,
    new_key_col.unwrap(),
    "new",
    diagnostics,
  )
  // Build deterministic union of column names across both schemas.
  let all_cols : Array[String] = []
  let seen_cols : Map[String, Bool] = Map([])
  for col in old.schema.columns {
    if !seen_cols.contains(col.name) {
      seen_cols[col.name] = true
      all_cols.push(col.name)
    }
  }
  for col in new.schema.columns {
    if !seen_cols.contains(col.name) {
      seen_cols[col.name] = true
      all_cols.push(col.name)
    }
  }
  let removed : Array[TypedRow] = []
  let changed : Array[RowDiff] = []
  let mut unchanged_count = 0
  for key in old_order {
    let old_row = old_index.get(key).unwrap()
    match new_index.get(key) {
      None => removed.push(old_row)
      Some(new_row) => {
        let field_changes : Array[FieldChange] = []
        for col_name in all_cols {
          if col_name == key_column {
            continue
          }
          let ov = old_row.get(col_name).unwrap_or(Null)
          let nv = new_row.get(col_name).unwrap_or(Null)
          if !values_equal(ov, nv) {
            field_changes.push({
              field: col_name,
              old_value: ov,
              new_value: nv,
            })
          }
        }
        if field_changes.is_empty() {
          unchanged_count += 1
        } else {
          changed.push({ key, old_row, new_row, changes: field_changes, })
        }
      }
    }
  }
  let added : Array[TypedRow] = []
  for key in new_order {
    if !old_index.contains(key) {
      added.push(new_index.get(key).unwrap())
    }
  }
  { key_column, added, removed, changed, unchanged_count, diagnostics, }
}

///|
/// Compares two `ParseAnyResult` snapshots by `key_column`.
pub fn ParseAnyResult::diff_by_key(
  self : ParseAnyResult,
  other : ParseAnyResult,
  key_column : String,
) -> DiffResult {
  diff_by_key(self.to_typed_table(), other.to_typed_table(), key_column)
}

///|
/// Compares two `CsvTable`s by `key_column` by inferring strict typed schemas
/// across all rows (so no rows are dropped) and running `diff_by_key`.
pub fn diff_csv_by_key(
  old : CsvTable,
  new : CsvTable,
  key_column : String,
) -> DiffResult {
  let (old_schema, old_dec, _) = infer_and_decode(
    old,
    sample_size=0,
    strict=true,
  )
  let (new_schema, new_dec, _) = infer_and_decode(
    new,
    sample_size=0,
    strict=true,
  )
  diff_by_key(
    TypedTable::new(old_schema, old_dec.rows),
    TypedTable::new(new_schema, new_dec.rows),
    key_column,
  )
}
