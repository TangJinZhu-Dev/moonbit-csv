///|
/// Minimal typed filter expression AST (no SQL parser).
///
/// Comparisons operate on inferred typed `Value`s (numeric values compare
/// numerically, `Date` values compare chronologically, `Text` lexicographically).
#derive(Eq, Debug)
pub(all) enum Expr {
  /// Column equals `Value`.
  Eq(String, Value)
  /// Column does not equal `Value`.
  Ne(String, Value)
  /// Column is strictly greater than `Value`.
  Gt(String, Value)
  /// Column is strictly less than `Value`.
  Lt(String, Value)
  /// Column is greater than or equal to `Value`.
  Gte(String, Value)
  /// Column is less than or equal to `Value`.
  Lte(String, Value)
  /// Column value matches any element in `Array[Value]`.
  In(String, Array[Value])
  /// Column value is `Value::Null` (or absent).
  IsNull(String)
  /// Logical conjunction.
  And(Expr, Expr)
  /// Logical disjunction.
  Or(Expr, Expr)
  /// Logical negation.
  Not(Expr)
}

///|
/// Builds an `Eq(column, value)` predicate.
pub fn Expr::eq(column : String, value : Value) -> Expr {
  Eq(column, value)
}

///|
/// Builds a `Ne(column, value)` predicate.
pub fn Expr::ne(column : String, value : Value) -> Expr {
  Ne(column, value)
}

///|
/// Builds a `Gt(column, value)` predicate.
pub fn Expr::gt(column : String, value : Value) -> Expr {
  Gt(column, value)
}

///|
/// Builds an `Lt(column, value)` predicate.
pub fn Expr::lt(column : String, value : Value) -> Expr {
  Lt(column, value)
}

///|
/// Builds a `Gte(column, value)` predicate.
pub fn Expr::gte(column : String, value : Value) -> Expr {
  Gte(column, value)
}

///|
/// Builds an `Lte(column, value)` predicate.
pub fn Expr::lte(column : String, value : Value) -> Expr {
  Lte(column, value)
}

///|
/// Builds an `In(column, values)` membership predicate.
pub fn Expr::in_list(column : String, values : Array[Value]) -> Expr {
  In(column, values)
}

///|
/// Builds an `IsNull(column)` predicate.
pub fn Expr::is_null(column : String) -> Expr {
  IsNull(column)
}

///|
/// Combines two predicates with logical AND.
pub fn Expr::and_with(self : Expr, other : Expr) -> Expr {
  And(self, other)
}

///|
/// Combines two predicates with logical OR.
pub fn Expr::or_with(self : Expr, other : Expr) -> Expr {
  Or(self, other)
}

///|
/// Negates this predicate.
pub fn Expr::not(self : Expr) -> Expr {
  Not(self)
}

///|
fn compare_dates(a : Date, b : Date) -> Int32 {
  if a.year != b.year {
    return a.year.compare(b.year)
  }
  if a.month != b.month {
    return a.month.compare(b.month)
  }
  a.day.compare(b.day)
}

///|
/// Exact mathematical comparison between an `Int64` and a `Double`, avoiding
/// precision loss for integers above 2^53 and returning `None` for `NaN`.
fn compare_int64_double(i : Int64, d : Double) -> Int32? {
  if d.is_nan() {
    return None
  }
  // -2^63 and +2^63 are exact powers of two in IEEE 754 binary64.
  if d < -9223372036854775808.0 {
    return Some(1)
  }
  if d >= 9223372036854775808.0 {
    return Some(-1)
  }
  // For d in [-2^63, 2^63), d.trunc() converts losslessly to Int64.
  let t = d.trunc()
  let ti = t.to_int64()
  if i < ti {
    Some(-1)
  } else if i > ti {
    Some(1)
  } else if d > t {
    Some(-1)
  } else if d < t {
    Some(1)
  } else {
    Some(0)
  }
}

///|
/// Orders two typed `Value`s.
///
/// Returns `Some(ord)` (`< 0`, `0`, `> 0`) for comparable types:
/// - `IntVal` / `FloatVal` (exact mixed Int64/Double comparison; `NaN` is incomparable)
/// - `DateVal` (chronological calendar order)
/// - `BoolVal` (`false < true`)
/// - `TextVal` (lexicographical order)
/// Returns `None` if either side is `Null`, `NaN`, or the types are incompatible.
pub fn compare_values(a : Value, b : Value) -> Int32? {
  match (a, b) {
    (IntVal(x), IntVal(y)) => Some(x.compare(y))
    (FloatVal(x), FloatVal(y)) =>
      if x.is_nan() || y.is_nan() {
        None
      } else if x < y {
        Some(-1)
      } else if x > y {
        Some(1)
      } else {
        Some(0)
      }
    (IntVal(x), FloatVal(y)) => compare_int64_double(x, y)
    (FloatVal(x), IntVal(y)) =>
      match compare_int64_double(y, x) {
        Some(ord) => Some(-ord)
        None => None
      }
    (DateVal(x), DateVal(y)) => Some(compare_dates(x, y))
    (BoolVal(x), BoolVal(y)) => Some(x.compare(y))
    (TextVal(x), TextVal(y)) => Some(x.compare(y))
    _ => None
  }
}

///|
/// Evaluates `expr` against a single `TypedRow`.
pub fn eval_expr(row : TypedRow, expr : Expr) -> Bool {
  match expr {
    Eq(col, target) => {
      let cell = row.get(col).unwrap_or(Null)
      values_equal(cell, target)
    }
    Ne(col, target) => {
      let cell = row.get(col).unwrap_or(Null)
      !values_equal(cell, target)
    }
    Gt(col, target) =>
      match compare_values(row.get(col).unwrap_or(Null), target) {
        Some(ord) => ord > 0
        None => false
      }
    Lt(col, target) =>
      match compare_values(row.get(col).unwrap_or(Null), target) {
        Some(ord) => ord < 0
        None => false
      }
    Gte(col, target) =>
      match compare_values(row.get(col).unwrap_or(Null), target) {
        Some(ord) => ord >= 0
        None => false
      }
    Lte(col, target) =>
      match compare_values(row.get(col).unwrap_or(Null), target) {
        Some(ord) => ord <= 0
        None => false
      }
    In(col, list) => {
      let cell = row.get(col).unwrap_or(Null)
      for item in list {
        if values_equal(cell, item) {
          return true
        }
      }
      false
    }
    IsNull(col) =>
      match row.get(col) {
        None | Some(Null) => true
        Some(_) => false
      }
    And(lhs, rhs) => eval_expr(row, lhs) && eval_expr(row, rhs)
    Or(lhs, rhs) => eval_expr(row, lhs) || eval_expr(row, rhs)
    Not(inner) => !eval_expr(row, inner)
  }
}

///|
/// Filters rows of `table` keeping only rows where `eval_expr(row, expr)` is `true`.
pub fn filter(table : TypedTable, expr : Expr) -> TypedTable {
  let matched : Array[TypedRow] = []
  for row in table.rows {
    if eval_expr(row, expr) {
      matched.push(row)
    }
  }
  { schema: table.schema, rows: matched, }
}

///|
/// Projects `table` to the requested ordered subset of `columns`.
///
/// Columns not present in `table.schema` are skipped; duplicate names in
/// `columns` are kept once in order of first appearance.
pub fn select(table : TypedTable, columns : Array[String]) -> TypedTable {
  let col_defs : Map[String, ColumnDef] = Map([])
  for col in table.schema.columns {
    col_defs[col.name] = col
  }
  let projected_cols : Array[ColumnDef] = []
  let seen : Map[String, Bool] = Map([])
  for name in columns {
    if !seen.contains(name) {
      match col_defs.get(name) {
        Some(def) => {
          seen[name] = true
          projected_cols.push(def)
        }
        None => ()
      }
    }
  }
  let projected_rows : Array[TypedRow] = []
  for row in table.rows {
    let values : Map[String, Value] = Map([])
    for col in projected_cols {
      values[col.name] = row.get(col.name).unwrap_or(Null)
    }
    projected_rows.push({ row_number: row.row_number, values, })
  }
  { schema: Schema::new(projected_cols), rows: projected_rows, }
}

///|
/// Applies an optional `predicate` filter and optional `columns` projection to `table`.
pub fn query(
  table : TypedTable,
  predicate~ : Expr? = None,
  columns~ : Array[String]? = None,
) -> TypedTable {
  let filtered = match predicate {
    Some(expr) => filter(table, expr)
    None => table
  }
  match columns {
    Some(cols) => select(filtered, cols)
    None => filtered
  }
}

///|
/// Method shorthand for `filter(self, expr)`.
pub fn TypedTable::filter(self : TypedTable, expr : Expr) -> TypedTable {
  filter(self, expr)
}

///|
/// Method shorthand for `select(self, columns)`.
pub fn TypedTable::select(
  self : TypedTable,
  columns : Array[String],
) -> TypedTable {
  select(self, columns)
}

///|
/// Method shorthand for `query(self, predicate~, columns~)`.
pub fn TypedTable::query(
  self : TypedTable,
  predicate~ : Expr? = None,
  columns~ : Array[String]? = None,
) -> TypedTable {
  query(self, predicate~, columns~)
}

///|
/// Filters validated rows of a `ParseAnyResult` directly.
pub fn ParseAnyResult::filter(self : ParseAnyResult, expr : Expr) -> TypedTable {
  filter(self.to_typed_table(), expr)
}

///|
/// Projects columns of a `ParseAnyResult` directly.
pub fn ParseAnyResult::select(
  self : ParseAnyResult,
  columns : Array[String],
) -> TypedTable {
  select(self.to_typed_table(), columns)
}

///|
/// Filters and/or projects a `ParseAnyResult` directly.
pub fn ParseAnyResult::query(
  self : ParseAnyResult,
  predicate~ : Expr? = None,
  columns~ : Array[String]? = None,
) -> TypedTable {
  query(self.to_typed_table(), predicate~, columns~)
}
