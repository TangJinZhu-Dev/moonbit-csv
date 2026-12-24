///|
/// Raw GBK-encoded Chinese semicolon CSV header+rows constructed from actual
/// GBK bytes (non-UTF-8!) to demonstrate zero-config encoding sniffing without
/// filesystem I/O in Wasm/CLI targets.
///
/// Decodes as:
///   订单号;客户;;金额;日期;已支付;金额;备注
///   1001;张三;;199.50;2026-12-01;true;199.50;普通订单
///   ...
fn build_dirty_gbk_export_v1() -> Bytes {
  let csv_text =
    #|订单号;客户;;金额;日期;已支付;金额;备注
    #|1001;张三;;199.50;2026-12-01;true;199.50;普通订单
    #|1002;李四;;520.00;2026-12-02;true;520.00;"加急件
    #|送货前联系"
    #|1003;王五;;88.00;2026-12-03;false;88.00;
    #|1004;赵六;;NOT_NUM;2026-12-04;true;300.00;金额类型错误
    #|1005;钱七;;450.00;2026-02-30;true;450.00;非法闰日
    #|1006;孙八;;1280.00;2026-12-06;yes;1280.00;VIP客户
    #|1007;周九;;"未闭合引号的脏行
    #|1008;吴十;;310.00;2026-12-07;true;310.00;正常恢复
    #|
  @moonbit-csv.encode_bytes(csv_text, Gbk).unwrap()
}

///|
/// Today's snapshot exported as UTF-8 with BOM + tab delimiter (simulating a
/// cross-system export upgrade), with added, removed, changed, and duplicate-key rows.
fn build_utf8_bom_export_v2() -> Bytes {
  let tsv_text =
    #|订单号	客户	金额	日期	已支付	备注
    #|1001	张三	199.50	2026-12-01	true	普通订单
    #|1002	李四	599.00	2026-12-02	true	已改价加急
    #|1006	孙八	1280.00	2026-12-06	true	VIP客户
    #|1008	吴十	310.00	2026-12-07	true	正常恢复
    #|1009	郑十一	960.00	2026-12-08	true	新增大单
    #|1009	郑十一重复	960.00	2026-12-08	true	重复主键演示
    #|
  @moonbit-csv.encode_bytes(tsv_text, Utf8Bom).unwrap()
}

///|
/// UTF-16LE BOM sample to demonstrate Unicode BOM + surrogate-pair decoding.
fn build_utf16le_sample() -> Bytes {
  let text = "id,城市,标签\n1,北京,🚀加速\n2,上海,标准\n"
  @moonbit-csv.encode_bytes(text, Utf16Le).unwrap()
}

///|
fn main {
  println("=== moonbit-csv Zero-Config Pipeline Demo ===")
  println(
    "Raw Bytes -> Encoding Sniff -> Dialect Sniff -> Schema Infer -> Stream Diagnostics -> Key Diff & Query",
  )
  println("")

  // 1. Raw GBK bytes -> Zero-config detect + decode + dialect + infer + diagnose
  let gbk_bytes = build_dirty_gbk_export_v1()
  println(
    "[1] Zero-Config Parse & Diagnose on Raw GBK Export (\{gbk_bytes.length()} bytes, valid_utf8=\{@moonbit-csv.is_valid_utf8(gbk_bytes)})",
  )
  let v1 = @moonbit-csv.diagnose_any(gbk_bytes)
  println("    Summary : \{v1.summary()}")
  println("    Inferred Schema:")
  for col in v1.schema.columns {
    let opt = if col.optional { "?" } else { "" }
    println("      - \{col.name}: \{col.col_type}\{opt}")
  }
  if !v1.warnings.is_empty() {
    println("    Header/Structure Warnings (\{v1.warnings.length()}):")
    for w in v1.warnings {
      println("      - \{w}")
    }
  }
  if !v1.errors.is_empty() {
    println("    Validation/Syntax Errors (\{v1.errors.length()}):")
    for e in v1.errors {
      println("      - \{e}")
    }
  }
  println("    Valid Typed Rows (\{v1.rows.length()}):")
  for r in v1.rows {
    let id = r.get_int("订单号").unwrap_or(0L)
    let name = r.get_text("客户").unwrap_or("?")
    let amt = r.get_float("金额").unwrap_or(0.0)
    let dt = r.get_date("日期").map(fn(d) { d.to_string() }).unwrap_or("?")
    let paid = r.get_bool("已支付").unwrap_or(false)
    let note = if r.is_null("备注") {
      "<null>"
    } else {
      r.get_text("备注").unwrap_or("").replace_all(old="\n", new=" \\n ")
    }
    println(
      "      #\{id} | \{name} | ¥\{amt} | \{dt} | paid=\{paid} | \{note}",
    )
  }
  println("")

  // 2. Cross-Encoding Primary-Key Diff (GBK semicolon v1 vs UTF-8-BOM TSV v2)
  let v2_bytes = build_utf8_bom_export_v2()
  let v2 = @moonbit-csv.parse_any(v2_bytes)
  println(
    "[2] Cross-Encoding Primary-Key Diff (v1: \{v1.encoding}/';' vs v2: \{v2.encoding}/'\\t')",
  )
  let v1_clean = v1.select([
    "订单号", "客户", "金额", "日期", "已支付", "备注",
  ])
  let diff = @moonbit-csv.diff_by_key(
    v1_clean,
    v2.to_typed_table(),
    "订单号",
  )
  println("    \{diff.summary()}")
  for r in diff.added {
    let id = r.get_int("订单号").unwrap_or(0L)
    let name = r.get_text("客户").unwrap_or("?")
    let amt = r.get_float("金额").unwrap_or(0.0)
    println("      + ADDED   #\{id} (\{name}, ¥\{amt})")
  }
  for r in diff.removed {
    let id = r.get_int("订单号").unwrap_or(0L)
    let name = r.get_text("客户").unwrap_or("?")
    println("      - REMOVED #\{id} (\{name})")
  }
  for ch in diff.changed {
    println("      ~ CHANGED \{ch}")
  }
  for d in diff.diagnostics {
    println("      ! DIAG    \{d}")
  }
  println("")

  // 3. Typed Filter & Column Projection on the Same Model
  println(
    "[3] Typed Filter & Select (已支付 == true AND 金额 > 250.0, select [订单号, 客户, 金额])",
  )
  let expr = @moonbit-csv.Expr::eq("已支付", BoolVal(true)).and_with(
    @moonbit-csv.Expr::gt("金额", FloatVal(250.0)),
  )
  let projected = v1.query(
    predicate=Some(expr),
    columns=Some(["订单号", "客户", "金额"]),
  )
  println("    Matched \{projected.row_count()} rows:")
  println(projected.to_csv())
  println("")

  // 4. UTF-16LE BOM + Emoji Surrogate Pair Zero-Config Check
  let u16_bytes = build_utf16le_sample()
  let u16_res = @moonbit-csv.parse_any(u16_bytes)
  println("[4] UTF-16LE BOM + Surrogate-Pair Zero-Config Parse")
  println("    \{u16_res.summary()}")
  for r in u16_res.rows {
    println(
      "      #\{r.get_int("id").unwrap_or(0L)} | \{r.get_text("城市").unwrap_or("?")} | \{r.get_text("标签").unwrap_or("?")}",
    )
  }
}
