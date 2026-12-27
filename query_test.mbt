///|
fn sample_query_table() -> @moonbit-csv.TypedTable {
  let csv =
    #|id,name,age,score,active,joined,tag
    #|1,Alice,9,95.5,true,2026-01-10,vip
    #|2,Bob,20,82.0,false,2026-03-15,std
    #|3,Cara,100,99.0,true,2026-06-01,vip
    #|4,Dan,35,60.0,true,2026-02-20,
    #|5,Eve,15,88.5,false,2026-12-01,trial
  let bytes = @moonbit-csv.encode_bytes(csv, Utf8).unwrap()
  @moonbit-csv.parse_any(bytes).to_typed_table()
}

///|
test "query: numeric Gt and Lt compare numerically rather than lexicographically" {
  let t = sample_query_table()
  // Lexicographically "100" < "20" < "9", but numerically 9 < 15 < 20 < 35 < 100!
  let over_20 = @moonbit-csv.filter(
    t,
    @moonbit-csv.Expr::gt("age", IntVal(20L)),
  )
  @test.assert_eq(over_20.row_count(), 2)
  @test.assert_eq(over_20.rows()[0].get_text("name"), Some("Cara"))
  @test.assert_eq(over_20.rows()[1].get_text("name"), Some("Dan"))

  let under_20 = @moonbit-csv.filter(
    t,
    @moonbit-csv.Expr::lt("age", IntVal(20L)),
  )
  @test.assert_eq(under_20.row_count(), 2)
  @test.assert_eq(under_20.rows()[0].get_text("name"), Some("Alice"))
  @test.assert_eq(under_20.rows()[1].get_text("name"), Some("Eve"))
}

///|
test "query: mixed Int/Float numeric comparisons (Gte, Lte, Eq)" {
  let t = sample_query_table()
  let high = t.filter(@moonbit-csv.Expr::gte("score", IntVal(90L)))
  @test.assert_eq(high.row_count(), 2)
  let exact = t.filter(@moonbit-csv.Expr::eq("score", IntVal(82L)))
  @test.assert_eq(exact.row_count(), 1)
  @test.assert_eq(exact.rows()[0].get_text("name"), Some("Bob"))
  let low = t.filter(@moonbit-csv.Expr::lte("age", FloatVal(15.0)))
  @test.assert_eq(low.row_count(), 2)
}

///|
test "query: Eq, Ne, and chronological Date comparisons" {
  let t = sample_query_table()
  let after_march = t.filter(
    @moonbit-csv.Expr::gt("joined", DateVal(@moonbit-csv.Date::new(2026, 3, 1))),
  )
  @test.assert_eq(after_march.row_count(), 3)
  let not_vip = t.filter(@moonbit-csv.Expr::ne("tag", TextVal("vip")))
  // Bob ("std"), Dan (Null), Eve ("trial")
  @test.assert_eq(not_vip.row_count(), 3)
  let active = t.filter(@moonbit-csv.Expr::eq("active", BoolVal(true)))
  @test.assert_eq(active.row_count(), 3)
}

///|
test "query: In operator with strings, ints, and empty list" {
  let t = sample_query_table()
  let by_name = t.filter(
    @moonbit-csv.Expr::in_list("name", [TextVal("Alice"), TextVal("Eve")]),
  )
  @test.assert_eq(by_name.row_count(), 2)

  let by_id = t.filter(
    @moonbit-csv.Expr::in_list("id", [IntVal(2L), IntVal(4L)]),
  )
  @test.assert_eq(by_id.row_count(), 2)

  let empty_in = t.filter(@moonbit-csv.Expr::in_list("id", []))
  @test.assert_eq(empty_in.row_count(), 0)
}

///|
test "query: compound And, Or, Not, and IsNull expressions" {
  let t = sample_query_table()
  let expr = @moonbit-csv.Expr::eq("active", BoolVal(true))
    .and_with(@moonbit-csv.Expr::gt("score", FloatVal(90.0)))
    .or_with(@moonbit-csv.Expr::is_null("tag"))
  let res = t.filter(expr)
  // Alice (active & 95.5), Cara (active & 99.0), Dan (tag is null)
  @test.assert_eq(res.row_count(), 3)
  @test.assert_eq(res.rows()[0].get_text("name"), Some("Alice"))
  @test.assert_eq(res.rows()[1].get_text("name"), Some("Cara"))
  @test.assert_eq(res.rows()[2].get_text("name"), Some("Dan"))

  let non_null_tag = t.filter(@moonbit-csv.Expr::is_null("tag").not())
  @test.assert_eq(non_null_tag.row_count(), 4)
}

///|
test "query: ordering comparisons against Null safely return false" {
  let t = sample_query_table()
  let gt_null = t.filter(@moonbit-csv.Expr::gt("tag", TextVal("a")))
  // Dan has tag=Null -> must NOT match gt("a")
  for row in gt_null.rows() {
    @test.assert_eq(row.is_null("tag"), false)
  }
  let lt_null = t.filter(@moonbit-csv.Expr::lt("tag", TextVal("z")))
  for row in lt_null.rows() {
    @test.assert_eq(row.is_null("tag"), false)
  }
}

///|
test "query: select projects, reorders, deduplicates, and ignores unknown columns" {
  let t = sample_query_table()
  let proj = @moonbit-csv.select(t, [
    "name", "score", "name", "nonexistent", "id",
  ])
  @test.assert_eq(proj.column_names(), ["name", "score", "id"])
  @test.assert_eq(proj.column_count(), 3)
  @test.assert_eq(proj.row_count(), 5)
  @test.assert_eq(proj.rows()[0].get_text("name"), Some("Alice"))
  @test.assert_eq(proj.rows()[0].get_float("score"), Some(95.5))
  @test.assert_eq(proj.rows()[0].get_int("id"), Some(1L))
  @test.assert_eq(proj.rows()[0].get("age"), None)
}

///|
test "query: combined query (filter + select) and to_csv output" {
  let t = sample_query_table()
  let out = t.query(
    predicate=Some(
      @moonbit-csv.Expr::eq("tag", TextVal("vip")).and_with(
        @moonbit-csv.Expr::gt("age", IntVal(10L)),
      ),
    ),
    columns=Some(["id", "name", "score"]),
  )
  @test.assert_eq(out.row_count(), 1)
  @test.assert_eq(out.to_csv(), "id,name,score\n3,Cara,99")
}

///|
test "query: end-to-end parse_any on GBK bytes -> filter -> select" {
  let gbk = @moonbit-csv.encode_bytes(
    "单号;城市;金额\n1;北京;120.5\n2;上海;80.0\n3;深圳;350.0\n4;北京;210.0\n",
    Gbk,
  ).unwrap()
  let parsed = @moonbit-csv.parse_any(gbk)
  let bj_big = parsed
    .filter(
      @moonbit-csv.Expr::eq("城市", TextVal("北京")).and_with(
        @moonbit-csv.Expr::gt("金额", FloatVal(150.0)),
      ),
    )
    .select(["单号", "金额"])
  @test.assert_eq(bj_big.row_count(), 1)
  @test.assert_eq(bj_big.rows()[0].get_int("单号"), Some(4L))
  @test.assert_eq(bj_big.rows()[0].get_float("金额"), Some(210.0))
}

///|
test "query: compare_values exact Int64/Double precision above 2^53 and bounds" {
  // 2^53 + 1 > 2^53 (must not lose precision via Int64::to_double)
  @test.assert_eq(
    @moonbit-csv.compare_values(
      IntVal(9007199254740993L),
      FloatVal(9007199254740992.0),
    ),
    Some(1),
  )
  @test.assert_eq(
    @moonbit-csv.compare_values(
      FloatVal(9007199254740992.0),
      IntVal(9007199254740993L),
    ),
    Some(-1),
  )
  // Int64::max_value (2^63 - 1) < 2^63 (9223372036854775808.0)
  @test.assert_eq(
    @moonbit-csv.compare_values(
      IntVal(9223372036854775807L),
      FloatVal(9223372036854775808.0),
    ),
    Some(-1),
  )
  // Int64::min_value (-2^63) == -9223372036854775808.0
  @test.assert_eq(
    @moonbit-csv.compare_values(
      IntVal(-9223372036854775808L),
      FloatVal(-9223372036854775808.0),
    ),
    Some(0),
  )
  // Fractional negative and -0.0 == 0.0 == 0L
  @test.assert_eq(
    @moonbit-csv.compare_values(IntVal(0L), FloatVal(-0.5)),
    Some(1),
  )
  @test.assert_eq(
    @moonbit-csv.compare_values(IntVal(0L), FloatVal(-0.0)),
    Some(0),
  )
  @test.assert_eq(
    @moonbit-csv.compare_values(FloatVal(-0.0), FloatVal(0.0)),
    Some(0),
  )
}

///|
test "query: NaN and incompatible type comparisons safely evaluate to None/false" {
  let nan = 0.0 / 0.0
  @test.assert_eq(
    @moonbit-csv.compare_values(FloatVal(nan), FloatVal(1.0)),
    None,
  )
  @test.assert_eq(
    @moonbit-csv.compare_values(FloatVal(1.0), FloatVal(nan)),
    None,
  )
  @test.assert_eq(@moonbit-csv.compare_values(IntVal(1L), FloatVal(nan)), None)
  @test.assert_eq(@moonbit-csv.compare_values(FloatVal(nan), IntVal(1L)), None)
  // Incompatible types return None
  @test.assert_eq(@moonbit-csv.compare_values(TextVal("10"), IntVal(10L)), None)
  @test.assert_eq(@moonbit-csv.compare_values(BoolVal(true), IntVal(1L)), None)
  @test.assert_eq(
    @moonbit-csv.compare_values(
      DateVal(@moonbit-csv.Date::new(2026, 1, 1)),
      TextVal("2026-01-01"),
    ),
    None,
  )

  let t = sample_query_table()
  @test.assert_eq(
    t.filter(@moonbit-csv.Expr::gt("score", FloatVal(nan))).row_count(),
    0,
  )
  @test.assert_eq(
    t.filter(@moonbit-csv.Expr::lt("score", FloatVal(nan))).row_count(),
    0,
  )
  @test.assert_eq(
    t.filter(@moonbit-csv.Expr::eq("score", FloatVal(nan))).row_count(),
    0,
  )
  @test.assert_eq(
    t.filter(@moonbit-csv.Expr::ne("score", FloatVal(nan))).row_count(),
    5,
  )
  // Incompatible column predicate matches 0 rows
  @test.assert_eq(
    t.filter(@moonbit-csv.Expr::gt("name", IntVal(10L))).row_count(),
    0,
  )
  // Missing column in Expr
  @test.assert_eq(
    t.filter(@moonbit-csv.Expr::is_null("does_not_exist")).row_count(),
    5,
  )
  @test.assert_eq(
    t.filter(@moonbit-csv.Expr::gt("does_not_exist", IntVal(0L))).row_count(),
    0,
  )
  // Bool ordering false < true
  @test.assert_eq(
    t.filter(@moonbit-csv.Expr::gt("active", BoolVal(false))).row_count(),
    3,
  )
}
