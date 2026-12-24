///|
test "csv: empty input returns empty array" {
  @test.assert_eq(@moonbit-csv.parse_csv(""), [])
}

///|
test "csv: basic rows and columns" {
  let rows = @moonbit-csv.parse_csv("a,b,c\n1,2,3")
  @test.assert_eq(rows, [["a", "b", "c"], ["1", "2", "3"]])
}

///|
test "csv: trailing LF and CRLF do not create extra empty row" {
  @test.assert_eq(@moonbit-csv.parse_csv("a,b\n1,2\n"), [["a", "b"], ["1", "2"]])
  @test.assert_eq(@moonbit-csv.parse_csv("a,b\r\n1,2\r\n"), [
    ["a", "b"],
    ["1", "2"],
  ])
}

///|
test "csv: CRLF line endings without trailing newline" {
  let rows = @moonbit-csv.parse_csv(
    "name,role\r\nAlice,Engineer\r\nBob,Designer",
  )
  @test.assert_eq(rows, [
    ["name", "role"],
    ["Alice", "Engineer"],
    ["Bob", "Designer"],
  ])
}

///|
test "csv: quoted fields with delimiter and spaces" {
  let rows = @moonbit-csv.parse_csv("\"Smith, John\",\"  padded  \",42")
  @test.assert_eq(rows, [["Smith, John", "  padded  ", "42"]])
}

///|
test "csv: escaped double quotes inside quoted fields" {
  let rows = @moonbit-csv.parse_csv(
    "\"She said \"\"hello\"\"\",\"\"\"quoted\"\"\"",
  )
  @test.assert_eq(rows, [["She said \"hello\"", "\"quoted\""]])
}

///|
test "csv: quoted empty field and single quote field" {
  @test.assert_eq(@moonbit-csv.parse_csv("\"\""), [[""]])
  @test.assert_eq(@moonbit-csv.parse_csv("\"\"\"\""), [["\""]])
  @test.assert_eq(@moonbit-csv.parse_csv("\"\",\"\""), [["", ""]])
}

///|
test "csv: quoted fields containing LF and CRLF newlines" {
  let input = "id,note\n1,\"line one\nline two\"\n2,\"first\r\nsecond\""
  let rows = @moonbit-csv.parse_csv(input)
  @test.assert_eq(rows, [
    ["id", "note"],
    ["1", "line one\nline two"],
    ["2", "first\r\nsecond"],
  ])
}

///|
test "csv: empty fields at start middle end and blank row" {
  @test.assert_eq(@moonbit-csv.parse_csv(",b,"), [["", "b", ""]])
  @test.assert_eq(@moonbit-csv.parse_csv("a,,c"), [["a", "", "c"]])
  @test.assert_eq(@moonbit-csv.parse_csv(","), [["", ""]])
  @test.assert_eq(@moonbit-csv.parse_csv("a,b\n\nc,d"), [
    ["a", "b"],
    [""],
    ["c", "d"],
  ])
}

///|
test "csv: custom delimiter semicolon" {
  let input = "city;pop;note\nParis;2161000;\"France; EU\"\nTokyo;13960000;Japan"
  let rows = @moonbit-csv.parse_csv(input, delimiter=';')
  @test.assert_eq(rows, [
    ["city", "pop", "note"],
    ["Paris", "2161000", "France; EU"],
    ["Tokyo", "13960000", "Japan"],
  ])
}

///|
test "csv: custom delimiter tab (TSV)" {
  let input = "key\tvalue\nlang\tMoonBit\nquote\t\"a\tb\""
  let rows = @moonbit-csv.parse_csv(input, delimiter='\t')
  @test.assert_eq(rows, [
    ["key", "value"],
    ["lang", "MoonBit"],
    ["quote", "a\tb"],
  ])
}

///|
test "csv: unicode and CJK characters" {
  let input = "姓名,城市,备注\n张三,上海,\"喜欢编程, 热爱开源\"\n李四,北京,你好🚀"
  let rows = @moonbit-csv.parse_csv(input)
  @test.assert_eq(rows, [
    ["姓名", "城市", "备注"],
    ["张三", "上海", "喜欢编程, 热爱开源"],
    ["李四", "北京", "你好🚀"],
  ])
}

///|
test "csv: parse_csv_with_header and cell lookup" {
  let input = "id,name,lang\n1,Alice,MoonBit\n2,Bob,Rust\n"
  let table = @moonbit-csv.parse_csv_with_header(input)
  @test.assert_eq(table.headers(), ["id", "name", "lang"])
  @test.assert_eq(table.row_count(), 2)
  @test.assert_eq(table.column_count(), 3)
  @test.assert_eq(table.get(0, "name"), Some("Alice"))
  @test.assert_eq(table.get(1, "lang"), Some("Rust"))
  @test.assert_eq(table.get(2, "name"), None)
  @test.assert_eq(table.get(0, "missing"), None)
}

///|
test "csv: parse_csv_with_header on empty and header-only input" {
  let empty = @moonbit-csv.parse_csv_with_header("")
  @test.assert_eq(empty.headers(), [])
  @test.assert_eq(empty.row_count(), 0)
  @test.assert_eq(empty.to_csv(), "")

  let header_only = @moonbit-csv.parse_csv_with_header("a,b,c\n")
  @test.assert_eq(header_only.headers(), ["a", "b", "c"])
  @test.assert_eq(header_only.row_count(), 0)
  @test.assert_eq(header_only.get(0, "a"), None)
  @test.assert_eq(header_only.to_csv(), "a,b,c")
}

///|
test "csv: parse_csv_with_header ragged row and column extraction" {
  let table = @moonbit-csv.parse_csv_with_header("a,b,c\n1,2\n4,5,6")
  @test.assert_eq(table.get(0, "c"), None)
  @test.assert_eq(table.get(1, "c"), Some("6"))
  @test.assert_eq(table.column("c"), Some(["", "6"]))
  @test.assert_eq(table.column("nope"), None)
}

///|
test "csv: row_as_map and duplicate header first column wins" {
  let table = @moonbit-csv.parse_csv_with_header("k,v,k\n1,hello,99")
  @test.assert_eq(table.get(0, "k"), Some("1"))
  let row_map = table.row_as_map(0).unwrap()
  @test.assert_eq(row_map.get("k"), Some("1"))
  @test.assert_eq(row_map.get("v"), Some("hello"))
  @test.assert_eq(table.row_as_map(5), None)
}

///|
test "csv: stringify basic and automatic quoting" {
  let rows = [
    ["name", "bio"],
    ["Alice", "Likes \"MoonBit\", coffee"],
    ["Bob", "Line 1\nLine 2"],
  ]
  let expected = "name,bio\nAlice,\"Likes \"\"MoonBit\"\", coffee\"\nBob,\"Line 1\nLine 2\""
  @test.assert_eq(@moonbit-csv.stringify_csv(rows), expected)
}

///|
test "csv: stringify custom delimiter and CRLF line ending" {
  let rows = [["a;b", "c"], ["1", "2"]]
  let out = @moonbit-csv.stringify_csv(rows, delimiter=';', line_ending="\r\n")
  @test.assert_eq(out, "\"a;b\";c\r\n1;2")
}

///|
test "csv: roundtrip parse and stringify with tricky values" {
  let original = [
    ["plain", "has,comma", "has \"quote\"", "multi\nline", ""],
    ["", "\"\"", "a\r\nb", "中文,测试", "end"],
    [""],
  ]
  let encoded = @moonbit-csv.stringify_csv(original)
  let decoded = @moonbit-csv.parse_csv(encoded)
  @test.assert_eq(decoded, original)
}

///|
test "csv: table to_csv roundtrip" {
  let input = "name;score;note\nAlice;98;\"Great; top 1%\"\nBob;85;Solid"
  let table = @moonbit-csv.parse_csv_with_header(input, delimiter=';')
  let out = table.to_csv(delimiter=';')
  let reparsed = @moonbit-csv.parse_csv_with_header(out, delimiter=';')
  @test.assert_eq(reparsed, table)
}

///|
test "csv: error unterminated quote reports opening line and column" {
  let input = "a,b\n1,\"unclosed\nstill open"
  let err = @test.expect_error(() => @moonbit-csv.parse_csv(input))
  match err {
    UnterminatedQuote(line~, col~) => {
      @test.assert_eq(line, 2)
      @test.assert_eq(col, 3)
      assert_true(err.to_string().contains("line 2"))
    }
    _ => fail("expected UnterminatedQuote error")
  }
}

///|
test "csv: error unexpected char after closing quote" {
  let input = "a,b\n\"ok\"bad,2"
  let err = @test.expect_error(() => @moonbit-csv.parse_csv(input))
  match err {
    UnexpectedCharAfterQuote(line~, col~, found~) => {
      @test.assert_eq(line, 2)
      @test.assert_eq(col, 5)
      @test.assert_eq(found, 'b')
      assert_true(err.to_string().contains("unexpected character"))
    }
    _ => fail("expected UnexpectedCharAfterQuote error")
  }
}

///|
test "csv: error bare quote inside unquoted field" {
  let input = "a,b\nc,de\"fg"
  let err = @test.expect_error(() => @moonbit-csv.parse_csv(input))
  match err {
    BareQuoteInUnquotedField(line~, col~) => {
      @test.assert_eq(line, 2)
      @test.assert_eq(col, 5)
      assert_true(err.to_string().contains("bare quote"))
    }
    _ => fail("expected BareQuoteInUnquotedField error")
  }
}

///|
test "csv: error invalid delimiter rejected" {
  let e1 = @test.expect_error(() => @moonbit-csv.parse_csv("a,b", delimiter='"'))
  let e2 = @test.expect_error(() => {
    @moonbit-csv.parse_csv("a,b", delimiter='\n')
  })
  let e3 = @test.expect_error(() => {
    @moonbit-csv.parse_csv("a,b", delimiter='\r')
  })
  assert_true(e1 is InvalidDelimiter(delimiter='"'))
  assert_true(e2 is InvalidDelimiter(delimiter='\n'))
  assert_true(e3 is InvalidDelimiter(delimiter='\r'))
}

///|
test "csv: strip_bom handles leading BOM, BOM-only, and interior BOM" {
  @test.assert_eq(@moonbit-csv.strip_bom("\u{FEFF}a,b\n1,2"), "a,b\n1,2")
  @test.assert_eq(@moonbit-csv.strip_bom("a,b\n1,2"), "a,b\n1,2")
  @test.assert_eq(@moonbit-csv.strip_bom("\u{FEFF}"), "")
  @test.assert_eq(@moonbit-csv.strip_bom("a,\u{FEFF}b"), "a,\u{FEFF}b")
}

///|
test "csv: parse_csv automatically strips UTF-8 BOM" {
  let rows = @moonbit-csv.parse_csv("\u{FEFF}id,name\n1,Alice")
  @test.assert_eq(rows, [["id", "name"], ["1", "Alice"]])
  @test.assert_eq(@moonbit-csv.parse_csv("\u{FEFF}"), [])
}

///|
test "csv: parse_csv_with_header automatically strips UTF-8 BOM from first column" {
  let table = @moonbit-csv.parse_csv_with_header("\u{FEFF}id,name\n1,Alice")
  @test.assert_eq(table.headers(), ["id", "name"])
  @test.assert_eq(table.get(0, "id"), Some("1"))
  @test.assert_eq(table.get(0, "name"), Some("Alice"))
}

///|
test "csv: custom single-quote character parse and stringify" {
  let input = "name,note\n'Smith, John','it''s ok'"
  let rows = @moonbit-csv.parse_csv(input, quote='\'')
  @test.assert_eq(rows, [["name", "note"], ["Smith, John", "it's ok"]])
  let encoded = @moonbit-csv.stringify_csv(rows, quote='\'')
  @test.assert_eq(encoded, input)
}

///|
test "csv: invalid quote character rejected" {
  let e1 = @test.expect_error(() => @moonbit-csv.parse_csv("a,b", quote='\n'))
  let e2 = @test.expect_error(() => @moonbit-csv.parse_csv("a,b", quote='\r'))
  let e3 = @test.expect_error(() => {
    @moonbit-csv.parse_csv("a,b", delimiter='\'', quote='\'')
  })
  assert_true(e1 is InvalidQuote(quote='\n'))
  assert_true(e2 is InvalidQuote(quote='\r'))
  assert_true(e3 is InvalidDelimiter(delimiter='\''))
}

///|
test "csv: custom delimiter pipe" {
  let input = "id|service|msg\n1|auth|\"ok | fast\""
  let rows = @moonbit-csv.parse_csv(input, delimiter='|')
  @test.assert_eq(rows, [["id", "service", "msg"], ["1", "auth", "ok | fast"]])
}

///|
test "csv: surrogate pair emoji does not skew error column" {
  let input = "a,b\n🚀,x\"y"
  let err = @test.expect_error(() => @moonbit-csv.parse_csv(input))
  match err {
    BareQuoteInUnquotedField(line~, col~) => {
      @test.assert_eq(line, 2)
      @test.assert_eq(col, 4)
    }
    _ => fail("expected BareQuoteInUnquotedField")
  }
}

///|
test "csv: bare CR line endings handled" {
  let rows = @moonbit-csv.parse_csv("a,b\r1,2\r3,4\r")
  @test.assert_eq(rows, [["a", "b"], ["1", "2"], ["3", "4"]])
}
