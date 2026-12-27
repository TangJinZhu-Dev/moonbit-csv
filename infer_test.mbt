///|
test "infer: infers Int, Float, Bool, Date, Text and optional flags" {
  let csv =
    #|id,price,active,created_at,name,note
    #|1,19.99,true,2026-01-01,Alice,vip
    #|2,25.50,false,2026-01-02,Bob,
    #|3,100.0,yes,2026-01-03,Cara,regular
  let table = @moonbit-csv.parse_csv_with_header(csv)
  let schema = @moonbit-csv.infer_schema(table)
  @test.assert_eq(schema.columns, [
    @moonbit-csv.ColumnDef::new("id", Int, optional=false),
    @moonbit-csv.ColumnDef::new("price", Float, optional=false),
    @moonbit-csv.ColumnDef::new("active", Bool, optional=false),
    @moonbit-csv.ColumnDef::new("created_at", Date, optional=false),
    @moonbit-csv.ColumnDef::new("name", Text, optional=false),
    @moonbit-csv.ColumnDef::new("note", Text, optional=true),
  ])
}

///|
test "infer: Int mixed with Float widens to Float, pure 0/1 stays Int" {
  let csv =
    #|flag,qty,amount
    #|0,10,10
    #|1,20,25.5
    #|0,30,30
  let table = @moonbit-csv.parse_csv_with_header(csv)
  let schema = @moonbit-csv.infer_schema(table)
  @test.assert_eq(schema.columns[0].col_type, Int)
  @test.assert_eq(schema.columns[1].col_type, Int)
  @test.assert_eq(schema.columns[2].col_type, Float)
}

///|
test "infer: Bool accepts true/false/yes/no mixed with 1/0" {
  let csv =
    #|ok
    #|true
    #|false
    #|1
    #|0
    #|yes
    #|no
  let table = @moonbit-csv.parse_csv_with_header(csv)
  let schema = @moonbit-csv.infer_schema(table)
  @test.assert_eq(schema.columns[0].col_type, Bool)
}

///|
test "infer: dirty headers rename empty to col_N, dedup duplicates, avoid collisions" {
  let table = @moonbit-csv.CsvTable::new([" col_1 ", "", "amt", "amt", "amt"], [
    ["x", "1", "10", "20", "30"],
    ["y", "2", "11", "21", "31"],
  ])
  let (clean, report) = @moonbit-csv.normalize_table(table)
  // Index 1 is empty, "col_1" already used at index 0 -> collision-safe "col_1_2"
  @test.assert_eq(clean.headers(), ["col_1", "col_1_2", "amt", "amt_2", "amt_3"])
  @test.assert_eq(report.empty_columns, [])
  @test.assert_eq(report.warnings.length(), 3)
  @test.assert_eq(report.warnings[0].kind, EmptyHeader)
  @test.assert_eq(report.warnings[1].kind, DuplicateHeader)
  @test.assert_eq(report.warnings[2].kind, DuplicateHeader)
}

///|
test "infer: detects mixed empty spacer columns" {
  let csv = "id,,name,,score\n1,,Alice,,95\n2,,Bob,,88\n"
  let table = @moonbit-csv.parse_csv_with_header(csv)
  let (schema, decoded, report) = @moonbit-csv.infer_and_decode(table)
  @test.assert_eq(report.empty_columns, ["col_1", "col_3"])
  @test.assert_eq(schema.columns[1].name, "col_1")
  @test.assert_eq(schema.columns[1].col_type, Text)
  @test.assert_eq(schema.columns[1].optional, true)
  @test.assert_eq(schema.columns[3].name, "col_3")
  @test.assert_eq(decoded.is_ok(), true)
  @test.assert_eq(decoded.rows().length(), 2)
  @test.assert_eq(decoded.rows()[0].is_null("col_1"), true)
}

///|
test "infer: majority inference catches dirty outlier cells while strict=true degrades to Text" {
  let csv =
    #|id,amount,dt
    #|1,10.5,2026-01-01
    #|2,20.0,2026-01-02
    #|3,30.5,2026-01-03
    #|4,BAD_NUM,2026-02-30
    #|5,50.0,2026-01-05
  let table = @moonbit-csv.parse_csv_with_header(csv)
  let (schema, decoded, _) = @moonbit-csv.infer_and_decode(table)
  @test.assert_eq(schema.columns[1].col_type, Float)
  @test.assert_eq(schema.columns[2].col_type, Date)
  @test.assert_eq(decoded.rows().length(), 4)
  @test.assert_eq(decoded.errors().length(), 2)
  @test.assert_eq(decoded.errors()[0].row, 5)
  @test.assert_eq(decoded.errors()[0].column, "amount")
  @test.assert_eq(decoded.errors()[1].column, "dt")

  let strict_schema = @moonbit-csv.infer_schema(table, strict=true)
  @test.assert_eq(strict_schema.columns[1].col_type, Text)
  @test.assert_eq(strict_schema.columns[2].col_type, Text)
}

///|
test "infer: parse_any end-to-end on raw GBK semicolon CSV with dirty headers and errors" {
  let text =
    #|订单号;客户;;金额;日期;已支付;金额
    #|1001;张三;;199.5;2026-12-01;true;199.5
    #|1002;李四;;520.0;2026-12-02;true;520.0
    #|1003;王五;;88.0;2026-12-03;false;88.0
    #|1004;赵六;;NOT_NUM;2026-12-04;true;300.0
    #|1005;钱七;;450.0;2026-02-30;true;450.0
  let gbk_bytes = @moonbit-csv.encode_bytes(text, Gbk).unwrap()
  @test.assert_eq(@moonbit-csv.is_valid_utf8(gbk_bytes), false)

  let res = @moonbit-csv.parse_any(gbk_bytes)
  @test.assert_eq(res.encoding, Gbk)
  @test.assert_eq(res.dialect.delimiter, ';')
  @test.assert_eq(res.dialect.has_header, true)
  @test.assert_eq(res.empty_columns, ["col_2"])
  @test.assert_eq(res.schema.columns.length(), 7)
  @test.assert_eq(res.schema.columns[0].name, "订单号")
  @test.assert_eq(res.schema.columns[0].col_type, Int)
  @test.assert_eq(res.schema.columns[2].name, "col_2")
  @test.assert_eq(res.schema.columns[3].col_type, Float)
  @test.assert_eq(res.schema.columns[4].col_type, Date)
  @test.assert_eq(res.schema.columns[5].col_type, Bool)
  @test.assert_eq(res.schema.columns[6].name, "金额_2")
  @test.assert_eq(res.rows.length(), 3)
  @test.assert_eq(res.errors.length(), 2)
  @test.assert_eq(res.errors[0].line, 5)
  @test.assert_eq(res.errors[0].col, 4)
  @test.assert_eq(res.errors[0].field, "金额")
  @test.assert_eq(res.errors[0].kind, TypeError)
  @test.assert_eq(res.errors[1].line, 6)
  @test.assert_eq(res.errors[1].col, 5)
  @test.assert_eq(res.errors[1].field, "日期")
  @test.assert_eq(res.errors[1].kind, TypeError)
}

///|
test "infer: parse_any on UTF-8 BOM tab-delimited multiline CSV" {
  let text = "id\tname\tnote\n1\tAlice\t\"line 1\nline 2\"\n2\tBob\tclean\n"
  let bytes = @moonbit-csv.encode_bytes(text, Utf8Bom).unwrap()
  let res = @moonbit-csv.parse_any(bytes)
  @test.assert_eq(res.encoding, Utf8Bom)
  @test.assert_eq(res.dialect.delimiter, '\t')
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.rows.length(), 2)
  @test.assert_eq(res.rows[0].get_text("note"), Some("line 1\nline 2"))
  // Row 2 starts on physical line 4 because row 1 spans lines 2-3
  @test.assert_eq(res.rows[1].row_number(), 4)
}

///|
test "infer: parse_any on UTF-16LE and UTF-16BE BOM CSV" {
  let text = "id,城市,分值\n1,北京,98.5\n2,上海,91.0\n"
  let le = @moonbit-csv.encode_bytes(text, Utf16Le).unwrap()
  let be = @moonbit-csv.encode_bytes(text, Utf16Be).unwrap()
  let r_le = @moonbit-csv.parse_any(le)
  let r_be = @moonbit-csv.parse_any(be)
  @test.assert_eq(r_le.encoding, Utf16Le)
  @test.assert_eq(r_be.encoding, Utf16Be)
  @test.assert_eq(r_le.is_ok(), true)
  @test.assert_eq(r_be.is_ok(), true)
  @test.assert_eq(r_le.rows[0].get_text("城市"), Some("北京"))
  @test.assert_eq(r_be.rows[1].get_float("分值"), Some(91.0))
}

///|
test "infer: diagnose_any flags syntax error, ragged row, and type error with exact physical lines" {
  let text =
    #|id;score;note
    #|1;95.5;"multi
    #|line"
    #|2;"unclosed quote
    #|3;only_two
    #|4;88.0;ok1
    #|5;77.5;ok2
    #|6;66.0;ok3
    #|7;BAD;bad_float
  let bytes = @moonbit-csv.encode_bytes(text, Utf8).unwrap()
  let rep = @moonbit-csv.diagnose_any(bytes)
  @test.assert_eq(rep.is_ok(), false)
  // Valid rows: #1, #4, #5, #6
  @test.assert_eq(rep.rows.length(), 4)
  // Errors: line 4 unclosed quote, line 5 column count mismatch, line 9 BAD float
  @test.assert_eq(rep.errors.length(), 3)
  @test.assert_eq(rep.errors[0].kind, SyntaxError)
  @test.assert_eq(rep.errors[0].line, 4)
  @test.assert_eq(rep.errors[1].kind, SyntaxError)
  @test.assert_eq(rep.errors[1].line, 5)
  @test.assert_eq(rep.errors[2].kind, TypeError)
  @test.assert_eq(rep.errors[2].line, 9)
  @test.assert_eq(rep.errors[2].col, 2)
  @test.assert_eq(rep.errors[2].field, "score")
}

///|
test "infer: parse_any streaming validation beyond small sample_size catches late errors" {
  let buf = StringBuilder()
  buf.write_string("id,qty\n")
  for i in 1..<=10 {
    buf.write_string("\{i},\{i * 10}\n")
  }
  buf.write_string("11,NOT_INT\n")
  buf.write_string("12,\n")
  let bytes = @moonbit-csv.encode_bytes(buf.to_string(), Utf8).unwrap()
  let res = @moonbit-csv.parse_any(bytes, sample_size=5)
  @test.assert_eq(res.schema.columns[1].col_type, Int)
  @test.assert_eq(res.schema.columns[1].optional, false)
  @test.assert_eq(res.rows.length(), 10)
  @test.assert_eq(res.errors.length(), 2)
  @test.assert_eq(res.errors[0].kind, TypeError)
  @test.assert_eq(res.errors[0].line, 12)
  @test.assert_eq(res.errors[0].field, "qty")
  @test.assert_eq(res.errors[1].kind, MissingValue)
  @test.assert_eq(res.errors[1].line, 13)
  @test.assert_eq(res.errors[1].field, "qty")
}

///|
test "infer: parse_any on headerless CSV and empty bytes" {
  let no_hdr = @moonbit-csv.encode_bytes("1,Alice,95.5\n2,Bob,88.0\n", Utf8).unwrap()
  let r1 = @moonbit-csv.parse_any(no_hdr)
  @test.assert_eq(r1.dialect.has_header, false)
  @test.assert_eq(r1.to_typed_table().column_names(), [
    "col_0", "col_1", "col_2",
  ])
  @test.assert_eq(r1.rows.length(), 2)
  @test.assert_eq(r1.rows[0].get_int("col_0"), Some(1L))

  let empty = @moonbit-csv.parse_any(Bytes::make(0, b'\x00'))
  @test.assert_eq(empty.is_ok(), true)
  @test.assert_eq(empty.rows.length(), 0)
  @test.assert_eq(empty.schema.columns.length(), 0)
}

///|
test "infer: Diagnostic::to_string and ParseAnyResult::summary and all_diagnostics" {
  let bytes = @moonbit-csv.encode_bytes(
    "id,,val\n1,,10\n2,,20\n3,,30\n4,,BAD\n",
    Utf8,
  ).unwrap()
  let res = @moonbit-csv.parse_any(bytes)
  assert_true(res.summary().contains("encoding=UTF-8"))
  assert_true(res.summary().contains("empty_columns=[col_1]"))
  @test.assert_eq(
    res.all_diagnostics().length(),
    res.errors.length() + res.warnings.length(),
  )
  assert_true(res.errors[0].to_string().contains("field 'val'"))
}

///|
test "infer: header-only CSV and BOM-only bytes edge cases" {
  let hdr_only = @moonbit-csv.encode_bytes("id,name,score\n", Utf8).unwrap()
  let r1 = @moonbit-csv.parse_any(hdr_only)
  @test.assert_eq(r1.is_ok(), true)
  @test.assert_eq(r1.dialect.has_header, true)
  @test.assert_eq(r1.schema.columns.length(), 3)
  @test.assert_eq(r1.rows.length(), 0)
  @test.assert_eq(r1.total_data_rows, 0)
  @test.assert_eq(r1.empty_columns, [])
  @test.assert_eq(r1.warnings.length(), 0)

  // Dirty header-only CSV with explicit has_header=Some(true)
  let dirty_hdr = @moonbit-csv.encode_bytes("id,,amt,amt\n", Utf8).unwrap()
  let r2 = @moonbit-csv.parse_any(dirty_hdr, has_header=Some(true))
  @test.assert_eq(r2.dialect.has_header, true)
  @test.assert_eq(r2.to_typed_table().column_names(), [
    "id", "col_1", "amt", "amt_2",
  ])
  @test.assert_eq(r2.warnings.length(), 2)
  @test.assert_eq(r2.empty_columns, [])

  // Explicit has_header=Some(false) overrides sniffed true and updates res.dialect
  let force_no_hdr = @moonbit-csv.encode_bytes("id,score\n1,95\n", Utf8).unwrap()
  let r3 = @moonbit-csv.parse_any(force_no_hdr, has_header=Some(false))
  @test.assert_eq(r3.dialect.has_header, false)
  @test.assert_eq(r3.to_typed_table().column_names(), ["col_0", "col_1"])
  @test.assert_eq(r3.total_data_rows, 2)

  // UTF-8 BOM-only and UTF-16LE BOM-only files
  let bom_only = Bytes::from_array([b'\xEF', b'\xBB', b'\xBF'])
  let r_bom = @moonbit-csv.parse_any(bom_only)
  @test.assert_eq(r_bom.encoding, Utf8Bom)
  @test.assert_eq(r_bom.is_ok(), true)
  @test.assert_eq(r_bom.rows.length(), 0)
}

///|
test "infer: Int64 min/max and overflow handling" {
  let csv = "id,big\n1,9223372036854775807\n2,-9223372036854775808\n"
  let res = @moonbit-csv.parse_any(
    @moonbit-csv.encode_bytes(csv, Utf8).unwrap(),
  )
  @test.assert_eq(res.is_ok(), true)
  @test.assert_eq(res.schema.columns[1].col_type, Int)
  @test.assert_eq(res.rows[0].get_int("big"), Some(9223372036854775807L))
  @test.assert_eq(res.rows[1].get_int("big"), Some(-9223372036854775808L))
}
