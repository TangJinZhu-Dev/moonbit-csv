///|
test "diff: added, removed, changed fields, and unchanged count" {
  let old_bytes = @moonbit-csv.encode_bytes(
    "id,name,score\n1,Alice,90\n2,Bob,80\n3,Cara,70\n",
    Utf8,
  ).unwrap()
  let new_bytes = @moonbit-csv.encode_bytes(
    "id,name,score\n1,Alice,90\n2,Bob,85\n4,Dan,95\n",
    Utf8,
  ).unwrap()
  let old_res = @moonbit-csv.parse_any(old_bytes)
  let new_res = @moonbit-csv.parse_any(new_bytes)
  let diff = old_res.diff_by_key(new_res, "id")
  @test.assert_eq(diff.is_ok(), true)
  @test.assert_eq(diff.has_changes(), true)
  @test.assert_eq(diff.unchanged_count, 1)
  @test.assert_eq(diff.added.length(), 1)
  @test.assert_eq(diff.added[0].get_int("id"), Some(4L))
  @test.assert_eq(diff.removed.length(), 1)
  @test.assert_eq(diff.removed[0].get_int("id"), Some(3L))
  @test.assert_eq(diff.changed.length(), 1)
  @test.assert_eq(diff.changed[0].key, "2")
  @test.assert_eq(diff.changed[0].changes.length(), 1)
  @test.assert_eq(diff.changed[0].changes[0].field, "score")
  @test.assert_eq(diff.changed[0].changes[0].old_value, IntVal(80L))
  @test.assert_eq(diff.changed[0].changes[0].new_value, IntVal(85L))
  assert_true(diff.changed[0].to_string().contains("score: 80 -> 85"))
}

///|
test "diff: identical tables report zero changes" {
  let bytes = @moonbit-csv.encode_bytes("id,city\n1,NYC\n2,LA\n", Utf8).unwrap()
  let r1 = @moonbit-csv.parse_any(bytes)
  let r2 = @moonbit-csv.parse_any(bytes)
  let diff = r1.diff_by_key(r2, "id")
  @test.assert_eq(diff.is_ok(), true)
  @test.assert_eq(diff.has_changes(), false)
  @test.assert_eq(diff.unchanged_count, 2)
  assert_true(diff.summary().contains("=2 unchanged"))
}

///|
test "diff: cross-encoding and cross-dialect diff (GBK semicolon vs UTF-8 BOM tab)" {
  let old_gbk = @moonbit-csv.encode_bytes(
    "编号;姓名;余额\n101;张三;100.0\n102;李四;200.0\n",
    Gbk,
  ).unwrap()
  let new_tsv = @moonbit-csv.encode_bytes(
    "编号\t姓名\t余额\n101\t张三\t100.0\n102\t李四\t250.5\n103\t王五\t300.0\n",
    Utf8Bom,
  ).unwrap()
  let d = @moonbit-csv.parse_any(old_gbk).diff_by_key(
    @moonbit-csv.parse_any(new_tsv),
    "编号",
  )
  @test.assert_eq(d.is_ok(), true)
  @test.assert_eq(d.unchanged_count, 1)
  @test.assert_eq(d.added.length(), 1)
  @test.assert_eq(d.added[0].get_text("姓名"), Some("王五"))
  @test.assert_eq(d.changed.length(), 1)
  @test.assert_eq(d.changed[0].changes[0].field, "余额")
  @test.assert_eq(d.changed[0].changes[0].old_value, FloatVal(200.0))
  @test.assert_eq(d.changed[0].changes[0].new_value, FloatVal(250.5))
}

///|
test "diff: duplicate keys in old and new produce DuplicateKey diagnostics" {
  let old_bytes = @moonbit-csv.encode_bytes("id,val\n1,a\n1,a_dup\n2,b\n", Utf8).unwrap()
  let new_bytes = @moonbit-csv.encode_bytes(
    "id,val\n1,a\n2,b2\n2,b_dup\n",
    Utf8,
  ).unwrap()
  let diff = @moonbit-csv.parse_any(old_bytes).diff_by_key(
    @moonbit-csv.parse_any(new_bytes),
    "id",
  )
  @test.assert_eq(diff.is_ok(), false)
  @test.assert_eq(diff.diagnostics.length(), 2)
  @test.assert_eq(diff.diagnostics[0].kind, DuplicateKey)
  @test.assert_eq(diff.diagnostics[0].line, 3)
  @test.assert_eq(diff.diagnostics[0].actual, "1")
  @test.assert_eq(diff.diagnostics[1].kind, DuplicateKey)
  @test.assert_eq(diff.diagnostics[1].line, 4)
  @test.assert_eq(diff.diagnostics[1].actual, "2")
  // First occurrences are still diffed cleanly
  @test.assert_eq(diff.unchanged_count, 1)
  @test.assert_eq(diff.changed.length(), 1)
}

///|
test "diff: missing/empty key cells produce MissingKey diagnostics" {
  let old_bytes = @moonbit-csv.encode_bytes("id,val\n1,a\n,orphan\n2,b\n", Utf8).unwrap()
  let new_bytes = @moonbit-csv.encode_bytes("id,val\n1,a\n2,b\n", Utf8).unwrap()
  let diff = @moonbit-csv.parse_any(old_bytes).diff_by_key(
    @moonbit-csv.parse_any(new_bytes),
    "id",
  )
  @test.assert_eq(diff.is_ok(), false)
  @test.assert_eq(diff.diagnostics.length(), 1)
  @test.assert_eq(diff.diagnostics[0].kind, MissingKey)
  @test.assert_eq(diff.diagnostics[0].line, 3)
  @test.assert_eq(diff.diagnostics[0].field, "id")
  @test.assert_eq(diff.unchanged_count, 2)
}

///|
test "diff: missing key column in schema produces MissingKey diagnostic" {
  let old_bytes = @moonbit-csv.encode_bytes("id,val\n1,a\n", Utf8).unwrap()
  let new_bytes = @moonbit-csv.encode_bytes("code,val\n1,a\n", Utf8).unwrap()
  let diff = @moonbit-csv.parse_any(old_bytes).diff_by_key(
    @moonbit-csv.parse_any(new_bytes),
    "id",
  )
  @test.assert_eq(diff.is_ok(), false)
  @test.assert_eq(diff.diagnostics.length(), 1)
  @test.assert_eq(diff.diagnostics[0].kind, MissingKey)
  @test.assert_eq(diff.diagnostics[0].field, "id")
}

///|
test "diff: schema evolution (added/removed columns) and Int/Float numeric equivalence" {
  let old_bytes = @moonbit-csv.encode_bytes(
    "id,price,legacy\n1,10,x\n2,20,y\n",
    Utf8,
  ).unwrap()
  let new_bytes = @moonbit-csv.encode_bytes(
    "id,price,region\n1,10.0,cn\n2,20.5,us\n",
    Utf8,
  ).unwrap()
  let diff = @moonbit-csv.parse_any(old_bytes).diff_by_key(
    @moonbit-csv.parse_any(new_bytes),
    "id",
  )
  @test.assert_eq(diff.changed.length(), 2)
  // For id=1: price 10 == 10.0 (no spurious price diff), only legacy->Null and region Null->cn
  @test.assert_eq(diff.changed[0].changes.length(), 2)
  @test.assert_eq(diff.changed[0].changes[0].field, "legacy")
  @test.assert_eq(diff.changed[0].changes[0].new_value, Null)
  @test.assert_eq(diff.changed[0].changes[1].field, "region")
  @test.assert_eq(diff.changed[0].changes[1].old_value, Null)
  @test.assert_eq(diff.changed[0].changes[1].new_value, TextVal("cn"))
}

///|
test "diff: diff_csv_by_key works directly on CsvTable" {
  let t1 = @moonbit-csv.parse_csv_with_header("k,v\na,1\nb,2\n")
  let t2 = @moonbit-csv.parse_csv_with_header("k,v\na,1\nb,3\nc,4\n")
  let diff = @moonbit-csv.diff_csv_by_key(t1, t2, "k")
  @test.assert_eq(diff.is_ok(), true)
  @test.assert_eq(diff.unchanged_count, 1)
  @test.assert_eq(diff.changed.length(), 1)
  @test.assert_eq(diff.added.length(), 1)
}

///|
test "diff: triple duplicate keys record every extra duplicate line" {
  let old_bytes = @moonbit-csv.encode_bytes(
    "id,val\n1,first\n1,second\n1,third\n",
    Utf8,
  ).unwrap()
  let new_bytes = @moonbit-csv.encode_bytes("id,val\n1,first\n", Utf8).unwrap()
  let diff = @moonbit-csv.parse_any(old_bytes).diff_by_key(
    @moonbit-csv.parse_any(new_bytes),
    "id",
  )
  @test.assert_eq(diff.is_ok(), false)
  @test.assert_eq(diff.diagnostics.length(), 2)
  @test.assert_eq(diff.diagnostics[0].kind, DuplicateKey)
  @test.assert_eq(diff.diagnostics[0].line, 3)
  @test.assert_eq(diff.diagnostics[1].kind, DuplicateKey)
  @test.assert_eq(diff.diagnostics[1].line, 4)
  @test.assert_eq(diff.unchanged_count, 1)
}

///|
test "diff: diff_csv_by_key does not drop rows beyond 100-row default sample" {
  let old_rows : Array[Array[String]] = []
  let new_rows : Array[Array[String]] = []
  for i in 1..<=115 {
    let val = if i == 112 { "TEXT_AFTER_100" } else { i.to_string() }
    old_rows.push([i.to_string(), val])
    let new_val = if i == 112 { "TEXT_CHANGED" } else { i.to_string() }
    new_rows.push([i.to_string(), new_val])
  }
  let t1 = @moonbit-csv.CsvTable::new(["id", "code"], old_rows)
  let t2 = @moonbit-csv.CsvTable::new(["id", "code"], new_rows)
  let diff = @moonbit-csv.diff_csv_by_key(t1, t2, "id")
  @test.assert_eq(diff.is_ok(), true)
  @test.assert_eq(diff.unchanged_count, 114)
  @test.assert_eq(diff.changed.length(), 1)
  @test.assert_eq(diff.changed[0].key, "112")
}

///|
test "diff: header-only empty table vs populated table and large Int64 precision" {
  let empty_hdr = @moonbit-csv.parse_any(
    @moonbit-csv.encode_bytes("id,val\n", Utf8).unwrap(),
  )
  let non_empty = @moonbit-csv.parse_any(
    @moonbit-csv.encode_bytes("id,val\n1,10\n2,20\n", Utf8).unwrap(),
  )
  let d_add = empty_hdr.diff_by_key(non_empty, "id")
  @test.assert_eq(d_add.is_ok(), true)
  @test.assert_eq(d_add.added.length(), 2)
  @test.assert_eq(d_add.removed.length(), 0)

  // Int64 above 2^53 must NOT falsely equal nearby Double
  let schema_i = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Int),
    @moonbit-csv.ColumnDef::new("big", Int),
  ])
  let schema_f = @moonbit-csv.Schema::new([
    @moonbit-csv.ColumnDef::new("id", Float),
    @moonbit-csv.ColumnDef::new("big", Float),
  ])
  let dec_old = @moonbit-csv.decode_with_schema(
    "id,big\n0,9007199254740993\n", schema_i,
  )
  let dec_new = @moonbit-csv.decode_with_schema(
    "id,big\n-0.0,9007199254740992.0\n", schema_f,
  )
  let d_prec = @moonbit-csv.diff_by_key(
    @moonbit-csv.TypedTable::new(schema_i, dec_old.rows()),
    @moonbit-csv.TypedTable::new(schema_f, dec_new.rows()),
    "id",
  )
  // Key 0 matches -0.0, and big 9007199254740993 != 9007199254740992.0
  @test.assert_eq(d_prec.is_ok(), true)
  @test.assert_eq(d_prec.changed.length(), 1)
  @test.assert_eq(d_prec.changed[0].key, "0")
  @test.assert_eq(d_prec.changed[0].changes[0].field, "big")
}
