///|
test "dialect: sniff standard comma CSV with header" {
  let sample = "id,name,score\n1,Alice,95.5\n2,Bob,88.0\n"
  let d = @moonbit-csv.sniff_dialect(sample)
  @test.assert_eq(d.delimiter, ',')
  @test.assert_eq(d.quote, '"')
  @test.assert_eq(d.has_header, true)
}

///|
test "dialect: sniff semicolon-delimited CSV with commas in values" {
  let sample = "id;city;tags\n1;Paris;eu,capital\n2;Berlin;eu,tech,art\n3;Tokyo;asia"
  let d = @moonbit-csv.sniff_dialect(sample)
  @test.assert_eq(d.delimiter, ';')
  @test.assert_eq(d.quote, '"')
  @test.assert_eq(d.has_header, true)
}

///|
test "dialect: sniff tab-delimited TSV" {
  let sample = "ts\tlevel\tlatency_ms\n2026-05-01\tINFO\t12\n2026-05-02\tWARN\t45"
  let d = @moonbit-csv.sniff_dialect(sample)
  @test.assert_eq(d.delimiter, '\t')
  @test.assert_eq(d.quote, '"')
  @test.assert_eq(d.has_header, true)
}

///|
test "dialect: sniff pipe-delimited PSV" {
  let sample = "id|service|ok\n101|gateway|true\n102|billing|false"
  let d = @moonbit-csv.sniff_dialect(sample)
  @test.assert_eq(d.delimiter, '|')
  @test.assert_eq(d.quote, '"')
  @test.assert_eq(d.has_header, true)
}

///|
test "dialect: sniff single-quoted CSV" {
  let sample = "name,note,score\n'Smith, John','alpha, beta',98\n'Doe, Jane','gamma',87"
  let d = @moonbit-csv.sniff_dialect(sample)
  @test.assert_eq(d.delimiter, ',')
  @test.assert_eq(d.quote, '\'')
  @test.assert_eq(d.has_header, true)
}

///|
test "dialect: apostrophes in text do not misdetect single quote" {
  let sample = "id,name,note\n1,O'Brien,\"don't panic, carry on\"\n2,D'Angelo,it's fine"
  let d = @moonbit-csv.sniff_dialect(sample)
  @test.assert_eq(d.delimiter, ',')
  @test.assert_eq(d.quote, '"')
  @test.assert_eq(d.has_header, true)
}

///|
test "dialect: detect headerless CSV with numbers and dates" {
  let sample = "1,Alice,2026-01-01,true\n2,Bob,2026-01-02,false\n3,Cara,2026-01-03,true"
  let d = @moonbit-csv.sniff_dialect(sample)
  @test.assert_eq(d.delimiter, ',')
  @test.assert_eq(d.has_header, false)
}

///|
test "dialect: detect headerless semicolon numeric data" {
  let sample = "10;20.5;30\n40;50.5;60\n70;80.5;90"
  let d = @moonbit-csv.sniff_dialect(sample)
  @test.assert_eq(d.delimiter, ';')
  @test.assert_eq(d.has_header, false)
}

///|
test "dialect: detect headerless all-text rows vs lowercase-identifier header" {
  let no_header = "Alice,Engineer,NYC\nBob,Designer,LA\nCara,Manager,SF"
  @test.assert_eq(@moonbit-csv.sniff_dialect(no_header).has_header, false)

  let with_header = "user_name,job_role,home_city\nAlice,Engineer,New York\nBob,Designer,Los Angeles"
  @test.assert_eq(@moonbit-csv.sniff_dialect(with_header).has_header, true)
}

///|
test "dialect: sniff with leading UTF-8 BOM" {
  let sample = "\u{FEFF}id;name;active\n1;Alice;true\n2;Bob;false"
  let d = @moonbit-csv.sniff_dialect(sample)
  @test.assert_eq(d.delimiter, ';')
  @test.assert_eq(d.quote, '"')
  @test.assert_eq(d.has_header, true)
}

///|
test "dialect: sniff handles embedded newlines inside quoted fields" {
  let sample = "id|title|body\n1|Hello|\"line 1\nline 2\"\n2|World|\"line 3; with; semi\""
  let d = @moonbit-csv.sniff_dialect(sample)
  @test.assert_eq(d.delimiter, '|')
  @test.assert_eq(d.quote, '"')
  @test.assert_eq(d.has_header, true)
}

///|
test "dialect: empty and whitespace-only input return default dialect" {
  @test.assert_eq(
    @moonbit-csv.sniff_dialect(""),
    @moonbit-csv.Dialect::new(delimiter=',', quote='"', has_header=false),
  )
  @test.assert_eq(
    @moonbit-csv.sniff_dialect("   \n  "),
    @moonbit-csv.Dialect::new(delimiter=',', quote='"', has_header=false),
  )
}

///|
test "dialect: single-row header vs single-row numeric" {
  let header_row = "id\tname\temail"
  let d1 = @moonbit-csv.sniff_dialect(header_row)
  @test.assert_eq(d1.delimiter, '\t')
  @test.assert_eq(d1.has_header, true)

  let data_row = "100\t200\t300"
  let d2 = @moonbit-csv.sniff_dialect(data_row)
  @test.assert_eq(d2.delimiter, '\t')
  @test.assert_eq(d2.has_header, false)
}

///|
test "dialect: parse_csv_auto parses without specifying delimiter" {
  let input = "id;user;score\n1;Alice;99\n2;Bob;84"
  let (dialect, rows) = @moonbit-csv.parse_csv_auto(input)
  @test.assert_eq(dialect.delimiter, ';')
  @test.assert_eq(dialect.has_header, true)
  @test.assert_eq(rows, [
    ["id", "user", "score"],
    ["1", "Alice", "99"],
    ["2", "Bob", "84"],
  ])
}

///|
test "dialect: parse_table_auto with header and without header" {
  let with_hdr = "id|name\n1|Alice\n2|Bob"
  let (d1, t1) = @moonbit-csv.parse_table_auto(with_hdr)
  @test.assert_eq(d1.delimiter, '|')
  @test.assert_eq(d1.has_header, true)
  @test.assert_eq(t1.headers(), ["id", "name"])
  @test.assert_eq(t1.row_count(), 2)
  @test.assert_eq(t1.get(0, "name"), Some("Alice"))

  let no_hdr = "1|Alice\n2|Bob"
  let (d2, t2) = @moonbit-csv.parse_table_auto(no_hdr)
  @test.assert_eq(d2.delimiter, '|')
  @test.assert_eq(d2.has_header, false)
  @test.assert_eq(t2.headers(), ["col_0", "col_1"])
  @test.assert_eq(t2.row_count(), 2)
  @test.assert_eq(t2.get(1, "col_1"), Some("Bob"))
}

///|
test "dialect: parse_csv_with_dialect and Dialect::to_string" {
  let d = @moonbit-csv.Dialect::new(delimiter='\t', quote='\'', has_header=true)
  assert_true(d.to_string().contains("\\t"))
  let rows = @moonbit-csv.parse_csv_with_dialect("a\tb\n'x\ty'\t1", d)
  @test.assert_eq(rows, [["a", "b"], ["x\ty", "1"]])
}

///|
test "dialect: decode_with_schema_auto end-to-end with BOM and semicolon" {
  let input = "\u{FEFF}id;date;ok\n1;2026-06-15;true\n2;2026-06-16;false"
  let schema = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("date", Date),
    @moonbit-csv.ColumnDef::new("ok", Bool),
  ])
  let (dialect, result) = @moonbit-csv.decode_with_schema_auto(input, schema)
  @test.assert_eq(dialect.delimiter, ';')
  @test.assert_eq(result.is_ok(), true)
  @test.assert_eq(result.rows().length(), 2)
  @test.assert_eq(result.rows()[0].get_int("id"), Some(1L))
  @test.assert_eq(
    result.rows()[0].get_date("date"),
    Some(@moonbit-csv.Date::new(2026, 6, 15)),
  )
  @test.assert_eq(result.rows()[1].get_bool("ok"), Some(false))
}

///|
test "dialect: sniff large >20 row input accurately" {
  let buf = StringBuilder()
  buf.write_string("req_id|status|ms\n")
  for i in 1..<=40 {
    buf.write_string("\{i}|200|\{i * 3}\n")
  }
  let d = @moonbit-csv.sniff_dialect(buf.to_string())
  @test.assert_eq(d.delimiter, '|')
  @test.assert_eq(d.quote, '"')
  @test.assert_eq(d.has_header, true)
}

///|
test "dialect: sniff recovers past unclosed quote on row 1 or row 2" {
  let broken_row1 = "1;Alice;\"unclosed\n2;Bob;ok\n3;Cara;ok\n4;Dan;ok"
  let d1 = @moonbit-csv.sniff_dialect(broken_row1)
  @test.assert_eq(d1.delimiter, ';')
  @test.assert_eq(d1.quote, '"')

  let broken_row2 = "id;name;note\n1;Alice;\"unclosed\n2;Bob;ok\n3;Cara;ok"
  let d2 = @moonbit-csv.sniff_dialect(broken_row2)
  @test.assert_eq(d2.delimiter, ';')
  @test.assert_eq(d2.has_header, true)
}

///|
test "dialect: delimiter ambiguity with unquoted/quoted commas and pipes in values" {
  // Semicolon has consistent 2 columns on all rows; commas appear only in data rows
  let semi = "id;coords\n1;10,20,30\n2;40,50,60\n3;70,80,90"
  @test.assert_eq(@moonbit-csv.sniff_dialect(semi).delimiter, ';')

  // Single-quoted fields containing double quotes and commas inside
  let sq = "name,quote\n'Alice','She said \"hi\", ok'\n'Bob','He said \"bye\", ok'"
  let d_sq = @moonbit-csv.sniff_dialect(sq)
  @test.assert_eq(d_sq.delimiter, ',')
  @test.assert_eq(d_sq.quote, '\'')

  // Single-column CSV with header vs without header
  let single_hdr = "score\n10\n20\n30"
  let d_sh = @moonbit-csv.sniff_dialect(single_hdr)
  @test.assert_eq(d_sh.delimiter, ',')
  @test.assert_eq(d_sh.has_header, true)
}

///|
test "dialect: mixed CR/CRLF/LF line endings sniff accurately" {
  let mixed = "id;city;score\r1;Beijing;99.5\r\n2;Shanghai;88.0\n3;Shenzhen;91.0\r"
  let d = @moonbit-csv.sniff_dialect(mixed)
  @test.assert_eq(d.delimiter, ';')
  @test.assert_eq(d.has_header, true)
}
