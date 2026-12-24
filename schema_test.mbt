///|
test "schema: decode all five column types cleanly" {
  let input = "id,score,active,created,name\n1,98.5,true,2026-03-14,Alice\n2,-42.25,false,2024-02-29,Bob"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("score", Float),
    @moonbit-csv.ColumnDef::new("active", Bool),
    @moonbit-csv.ColumnDef::new("created", Date),
    @moonbit-csv.ColumnDef::new("name", Text),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows().length(), 2)
  let r0 = res.rows()[0]
  @test.assert_eq(r0.row_number(), 2)
  @test.assert_eq(r0.get_int("id"), Some(1L))
  @test.assert_eq(r0.get_float("score"), Some(98.5))
  @test.assert_eq(r0.get_bool("active"), Some(true))
  @test.assert_eq(
    r0.get_date("created"),
    Some(@moonbit-csv.Date::new(2026, 3, 14)),
  )
  @test.assert_eq(r0.get_text("name"), Some("Alice"))
  let r1 = res.rows()[1]
  @test.assert_eq(r1.row_number(), 3)
  @test.assert_eq(r1.get_float("score"), Some(-42.25))
  @test.assert_eq(
    r1.get_date("created"),
    Some(@moonbit-csv.Date::new(2024, 2, 29)),
  )
}

///|
test "schema: Int parsing supports sign, whitespace, and 64-bit values" {
  let input = "v\n 42 \n-99\n+7\n0\n9000000000"
  let schema = @moonbit-csv.Schema::new([@moonbit-csv.ColumnDef::new("v", Int)])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows()[0].get_int("v"), Some(42L))
  @test.assert_eq(res.rows()[1].get_int("v"), Some(-99L))
  @test.assert_eq(res.rows()[2].get_int("v"), Some(7L))
  @test.assert_eq(res.rows()[3].get_int("v"), Some(0L))
  @test.assert_eq(res.rows()[4].get_int("v"), Some(9000000000L))
}

///|
test "schema: Int type errors report row, column, expected, and actual" {
  let input = "id,count\n1,10\n2,3.14\n3,abc\n4,+"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("count", Int),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.rows().length(), 1)
  @test.assert_eq(res.errors().length(), 3)
  let e0 = res.errors()[0]
  @test.assert_eq(e0.row, 3)
  @test.assert_eq(e0.column, "count")
  @test.assert_eq(e0.expected, Int)
  @test.assert_eq(e0.actual, "3.14")
  assert_true(e0.to_string().contains("row 3"))
  assert_true(e0.to_string().contains("count"))
  let e1 = res.errors()[1]
  @test.assert_eq(e1.row, 4)
  @test.assert_eq(e1.actual, "abc")
  let e2 = res.errors()[2]
  @test.assert_eq(e2.row, 5)
  @test.assert_eq(e2.actual, "+")
}

///|
test "schema: Float parsing handles ints, decimals, scientific notation" {
  let input = "x\n42\n-0.5\n1.5e2\n.25\n+3.0E-1"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("x", Float),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows()[0].get_float("x"), Some(42.0))
  @test.assert_eq(res.rows()[1].get_float("x"), Some(-0.5))
  @test.assert_eq(res.rows()[2].get_float("x"), Some(150.0))
  @test.assert_eq(res.rows()[3].get_float("x"), Some(0.25))
  @test.assert_eq(res.rows()[4].get_float("x"), Some(0.3))
}

///|
test "schema: Float rejects NaN, Infinity, and malformed numbers" {
  let input = "x\nNaN\nInfinity\n12px\n1e\n."
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("x", Float),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.rows().length(), 0)
  @test.assert_eq(res.errors().length(), 5)
  @test.assert_eq(res.errors()[0].expected, Float)
  @test.assert_eq(res.errors()[0].actual, "NaN")
  @test.assert_eq(res.errors()[1].actual, "Infinity")
  @test.assert_eq(res.errors()[2].actual, "12px")
}

///|
test "schema: Bool accepts true/false/1/0/yes/no case-insensitively" {
  let input = "flag\ntrue\nFALSE\n1\n0\nYes\nno"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("flag", Bool),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows()[0].get_bool("flag"), Some(true))
  @test.assert_eq(res.rows()[1].get_bool("flag"), Some(false))
  @test.assert_eq(res.rows()[2].get_bool("flag"), Some(true))
  @test.assert_eq(res.rows()[3].get_bool("flag"), Some(false))
  @test.assert_eq(res.rows()[4].get_bool("flag"), Some(true))
  @test.assert_eq(res.rows()[5].get_bool("flag"), Some(false))
}

///|
test "schema: Bool rejects invalid tokens" {
  let input = "flag\nmaybe\n2"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("flag", Bool),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.rows().length(), 0)
  @test.assert_eq(res.errors().length(), 2)
  @test.assert_eq(res.errors()[0].row, 2)
  @test.assert_eq(res.errors()[0].expected, Bool)
  @test.assert_eq(res.errors()[0].actual, "maybe")
  @test.assert_eq(res.errors()[1].row, 3)
  @test.assert_eq(res.errors()[1].actual, "2")
}

///|
test "schema: Date validates leap years and calendar bounds" {
  let input = "d\n2000-02-29\n2024-02-29\n2026-12-31"
  let schema = @moonbit-csv.Schema::new([@moonbit-csv.ColumnDef::new("d", Date)])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows().length(), 3)
  @test.assert_eq(
    res.rows()[0].get_date("d").unwrap().to_string(),
    "2000-02-29",
  )
}

///|
test "schema: Date rejects invalid calendar dates and formats" {
  let input = "d\n2025-02-29\n1900-02-29\n2026-13-01\n2026-04-31\n2026/01/01\n2026-1-5"
  let schema = @moonbit-csv.Schema::new([@moonbit-csv.ColumnDef::new("d", Date)])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.rows().length(), 0)
  @test.assert_eq(res.errors().length(), 6)
  @test.assert_eq(res.errors()[0].row, 2)
  @test.assert_eq(res.errors()[0].column, "d")
  @test.assert_eq(res.errors()[0].expected, Date)
  @test.assert_eq(res.errors()[0].actual, "2025-02-29")
  @test.assert_eq(res.errors()[1].actual, "1900-02-29")
  @test.assert_eq(res.errors()[2].actual, "2026-13-01")
  @test.assert_eq(res.errors()[3].actual, "2026-04-31")
  @test.assert_eq(res.errors()[4].actual, "2026/01/01")
  @test.assert_eq(res.errors()[5].actual, "2026-1-5")
}

///|
test "schema: optional columns decode empty cells to Null" {
  let input = "id,score,note\n1,,\n2,9.5,ok\n3,  ,has text"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("score", Float, optional=true),
    @moonbit-csv.ColumnDef::new("note", Text, optional=true),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows().length(), 3)
  @test.assert_eq(res.rows()[0].is_null("score"), true)
  @test.assert_eq(res.rows()[0].is_null("note"), true)
  @test.assert_eq(res.rows()[0].get("score"), Some(Null))
  @test.assert_eq(res.rows()[0].get_float("score"), None)
  @test.assert_eq(res.rows()[1].get_float("score"), Some(9.5))
  @test.assert_eq(res.rows()[1].get_text("note"), Some("ok"))
  @test.assert_eq(res.rows()[2].is_null("score"), true)
  @test.assert_eq(res.rows()[2].get_text("note"), Some("has text"))
}

///|
test "schema: optional column absent from CSV header decodes to Null" {
  let input = "id,name\n1,Alice\n2,Bob"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("name", Text),
    @moonbit-csv.ColumnDef::new("nickname", Text, optional=true),
    @moonbit-csv.ColumnDef::new("age", Int, optional=true),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows().length(), 2)
  @test.assert_eq(res.rows()[0].is_null("nickname"), true)
  @test.assert_eq(res.rows()[0].is_null("age"), true)
}

///|
test "schema: missing required column in header reports error at row 1" {
  let input = "id,name\n1,Alice"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("email", Text),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.is_ok(), false)
  @test.assert_eq(res.rows().length(), 0)
  @test.assert_eq(res.errors().length(), 1)
  @test.assert_eq(res.errors()[0].row, 1)
  @test.assert_eq(res.errors()[0].column, "email")
  @test.assert_eq(res.errors()[0].expected, Text)
}

///|
test "schema: required column empty cell reports error" {
  let input = "id,name\n1,\n2,Bob"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("name", Text),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.rows().length(), 1)
  @test.assert_eq(res.rows()[0].get_text("name"), Some("Bob"))
  @test.assert_eq(res.errors().length(), 1)
  @test.assert_eq(res.errors()[0].row, 2)
  @test.assert_eq(res.errors()[0].column, "name")
  @test.assert_eq(res.errors()[0].expected, Text)
  @test.assert_eq(res.errors()[0].actual, "")
}

///|
test "schema: multiple errors in same row and across rows are all reported" {
  let input = "id,score,day\n1,10.0,2026-01-01\nbad_id,bad_score,bad_day\n3,30.0,2026-01-03"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("score", Float),
    @moonbit-csv.ColumnDef::new("day", Date),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.rows().length(), 2)
  @test.assert_eq(res.rows()[0].row_number(), 2)
  @test.assert_eq(res.rows()[1].row_number(), 4)
  @test.assert_eq(res.errors().length(), 3)
  @test.assert_eq(res.errors()[0].column, "id")
  @test.assert_eq(res.errors()[1].column, "score")
  @test.assert_eq(res.errors()[2].column, "day")
  @test.assert_eq(res.errors()[0].row, 3)
  @test.assert_eq(res.errors()[1].row, 3)
  @test.assert_eq(res.errors()[2].row, 3)
}

///|
test "schema: ragged short row with optional vs required trailing column" {
  let input = "id,tag\n1\n2,core"
  let opt_schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("tag", Text, optional=true),
  ])
  let r1 = @moonbit-csv.decode_with_schema(input, opt_schema)
  @test.assert_eq(r1.is_ok(), true)
  @test.assert_eq(r1.rows()[0].is_null("tag"), true)

  let req_schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("tag", Text),
  ])
  let r2 = @moonbit-csv.decode_with_schema(input, req_schema)
  @test.assert_eq(r2.rows().length(), 1)
  @test.assert_eq(r2.errors().length(), 1)
  @test.assert_eq(r2.errors()[0].row, 2)
  @test.assert_eq(r2.errors()[0].column, "tag")
}

///|
test "schema: BOM-prefixed CSV decodes first column cleanly" {
  let input = "\u{FEFF}id,ok\n42,true"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("ok", Bool),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows()[0].get_int("id"), Some(42L))
}

///|
test "schema: custom delimiter and quote in decode_with_schema" {
  let input = "id;name;active\n1;'Smith; John';yes"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("name", Text),
    @moonbit-csv.ColumnDef::new("active", Bool),
  ])
  let res = @moonbit-csv.decode_with_schema(
    input,
    schema,
    delimiter=';',
    quote='\'',
  )
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows()[0].get_text("name"), Some("Smith; John"))
  @test.assert_eq(res.rows()[0].get_bool("active"), Some(true))
}

///|
test "schema: empty input returns empty ok DecodeResult" {
  let schema = @moonbit-csv.Schema::new([@moonbit-csv.ColumnDef::new("id", Int)])
  let res = @moonbit-csv.decode_with_schema("", schema)
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows().length(), 0)
  @test.assert_eq(res.errors().length(), 0)
}

///|
test "schema: extra unmentioned CSV columns are ignored cleanly" {
  let input = "id,extra1,score,extra2\n7,foo,12.5,bar"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("score", Float),
  ])
  let res = @moonbit-csv.decode_with_schema(input, schema)
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows()[0].get_int("id"), Some(7L))
  @test.assert_eq(res.rows()[0].get_float("score"), Some(12.5))
  @test.assert_eq(res.rows()[0].get("extra1"), None)
}

///|
test "schema: Value, ColumnType, Date formatting and decode_table_with_schema" {
  @test.assert_eq(@moonbit-csv.ColumnType::Int.to_string(), "Int")
  @test.assert_eq(@moonbit-csv.ColumnType::Date.to_string(), "Date")
  @test.assert_eq(@moonbit-csv.Value::IntVal(5L).to_string(), "5")
  @test.assert_eq(@moonbit-csv.Value::Null.to_string(), "null")
  @test.assert_eq(@moonbit-csv.Date::new(2026, 1, 9).to_string(), "2026-01-09")

  let table = @moonbit-csv.CsvTable::new(["k", "n"], [["a", "10"], ["b", "x"]])
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("k", Text),
    @moonbit-csv.ColumnDef::new("n", Int),
  ])
  let res = @moonbit-csv.decode_table_with_schema(table, schema)
  @test.assert_eq(res.rows().length(), 1)
  @test.assert_eq(res.errors().length(), 1)
  @test.assert_eq(res.errors()[0].row, 3)
}
