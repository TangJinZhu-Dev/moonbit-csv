# moonbit-csv

> **给一个任意 CSV（原始字节 `Bytes`），零配置自动识别编码与分隔符 → 清理脏表头并推断类型（免写 Schema） → 流式校验给出 `line`/`col`/`field` 级诊断 → 在同一强类型表模型上做主键 Diff 与 `filter`/`select`。**

A zero-config MoonBit CSV toolkit built for real-world messy enterprise exports: automatic encoding detection (`UTF-8` / `UTF-8-BOM` / `GBK/GB18030` / `UTF-16LE` / `UTF-16BE`) and dialect sniffing, dirty-header cleanup and schema-free type inference, streaming `line`/`col`/`field` diagnostics, primary-key diffing, and typed `filter`/`select` on a single unified table model.

---

## 为什么做 `moonbit-csv`？（核心缺口与唯一边界）

国内业务系统（ERP、财务、OA、Excel、旧版导出工具）产出的 CSV 往往同时踩中多个坑：
- **编码杂乱**：GBK/GB18030 无 BOM、Windows Excel UTF-8 BOM、UTF-16LE/BE BOM；
- **方言不统一**：分号 `;`、制表符 `\t`、竖线 `|`、单双引号混用、引号内多行换行；
- **表头与结构脏**：空表头（`,,`）、重复列名（`金额,金额`）、首尾空白、混排整列空白（占位空列）；
- **脏数据难定位**：几千行里混进非法日期（`2026-02-30`）、非数字金额（`NOT_NUM`）或未闭合引号，还需要跨版本按主键比对增删改、按数值条件筛选导出。

### 生态对比与唯一边界

MoonBit 生态中已有多个优秀的 CSV / 编码 / 表格包，各自专注不同切面。`moonbit-csv` 的**唯一边界**在于把「**自动编码/分隔符嗅探 + 免描述符（无需预写 datapackage / Schema）脏表头清理与类型推断校验 + 同模型主键 Diff 与最小查询**」打通为一条零配置链路：

| 库 / 方案 | 编码识别与转码 | 分隔符/方言嗅探 | 免写 Schema 类型推断与单元格校验 | 主键 Diff / 最小查询 | 定位差异说明 |
| --- | --- | --- | --- | --- | --- |
| **`moonbit-csv`（本项目）** | **自动嗅探 UTF-8/BOM/GBK/UTF-16 + 转码** | **自动（`, ; \t \|`、引号、表头）** | **免写描述符：脏表头清理 + 类型推断 + `line`/`col`/`field` 诊断** | **同模型主键 Diff（含重复/缺失主键诊断）+ `filter`/`select`** | **唯一聚焦零配置脏 CSV 端到端链路**；流式仅作底层基础不主打，不做 SQL 引擎 |
| `NyaCSV` | 仅 UTF-8 | 否 | 否 | 否 | 专注 UTF-8 RFC 4180 解析与序列化 |
| `justjavac/csv` | 仅 UTF-8 | 否 | 否 | 否 | 专注 SIMD 高性能 UTF-8 RFC 4180 解析 |
| `mooncsv` | 仅 UTF-8 | 否 | 否 | 否 | 专注 UTF-8 流式解析与内存保护 |
| `frictionless` | 仅 UTF-8（不做 GBK 转码） | 需先声明方言 | 有 Table Schema 推断与校验，但须先声明 `datapackage`/Table Schema | 否 | 面向标准数据契约声明式校验，非零配置脏字节入口 |
| `exportdrift` | 仅 BOM 判定 | 否 | 仅表头契约与版本漂移，不做单元格类型校验 | 表头级漂移 | 面向导出表头契约监控，不校验单元格类型 |
| `moonrow` | 仅 UTF-8 | 否 | 否 | 按主键比对快照（仅 UTF-8） | 专注 UTF-8 快照主键比对，不做编码/方言嗅探与类型诊断 |
| `moon_encoding` (`LL728/moon_encoding`) | WHATWG 40 种编码码表与 BOM | 不懂 CSV | 不懂 CSV | 不懂 CSV | 专注底层字符集编解码，被本项目复用为码表底座 |

> **刻意不做的边界**：不做 SQL 解析器、不做列存分析引擎（避免与 `moondata`/`moonlake` 重叠）；流式逐行读取（`CsvReader`）与坏行恢复作为底层基础能力提供，不作为主打定位。

---

## 依赖与复用边界声明

- **外部依赖**：仅依赖 [`LL728/moon_encoding@0.3.0`](https://mooncakes.io/docs/LL728/moon_encoding@0.3.0/cmd/main)（**Apache-2.0** 许可，WHATWG Encoding Standard 官方数据表；包页见链接，许可证为 Apache-2.0）与标准库 `moonbitlang/core`。
- **复用部分**：底层字符集码表解码/编码（GBK/GB18030、UTF-8、UTF-16LE/BE）与 BOM 前缀识别由 `LL728/moon_encoding` 提供。
- **自研部分**：无 BOM 编码嗅探决策（严格 RFC 3629 UTF-8 校验 + UTF-16 NUL 字节分布启发式 + GBK 回退）、CSV 方言自动嗅探、脏表头规范化（`col_N` / 重名后缀）与混排空列识别、免描述符列类型推断（含多数表决脏值检出）、流式 `line`/`col`/`field` 诊断、主键 Diff 语义与类型感知最小查询（`Expr` / `filter` / `select`）。

### GBK 与编码覆盖范围说明

| 编码 | 自动识别方式 | 解码覆盖范围 |
| --- | --- | --- |
| `Utf8` | 无 BOM 且通过严格 RFC 3629 UTF-8 校验（拒绝过长编码、代理区、截断与 `> U+10FFFF`） | 全部 Unicode 标量值（含纯 ASCII） |
| `Utf8Bom` | 前 3 字节 `EF BB BF`（自动剥离） | 全部 Unicode 标量值 |
| `Gbk` | 非法 UTF-8 自动回退（亦可通过 `decode_bytes_with` 显式指定） | 依托 `LL728/moon_encoding` 的 WHATWG `gbk`/`gb18030` 完整解码器：**覆盖全部 GB2312 / GBK 21,003 个双字节字符及 GB18030 四字节扩展区（完整 Unicode 标量空间）**；非法/截断字节按 WHATWG replacement 策略输出 `U+FFFD` |
| `Utf16Le` | `FF FE` BOM（或无 BOM 时的 NUL 字节分布启发式，兼容奇数字节截断） | ASCII + 全部 BMP 常用汉字 + 代理对（如 Emoji `🚀`） |
| `Utf16Be` | `FE FF` BOM（或无 BOM 时的 NUL 字节分布启发式，兼容奇数字节截断） | ASCII + 全部 BMP 常用汉字 + 代理对（如 Emoji `🚀`） |

> **边界提示**：无 BOM 时，非 UTF-8 字节默认回退为 `Gbk`（面向中文业务导出场景）。如果原始文件是 Latin-1 / Shift_JIS / Big5 等其他传统编码，请显式指定编码或先使用 `moon_encoding` 转码。

---

## 核心能力与 API 速览

### 1. 零配置一条龙入口：`parse_any` / `diagnose_any`

传入任意原始 `Bytes`，自动走完 **编码嗅探 → 解码 → 方言嗅探 → 脏表头清理 → 类型推断 → 流式校验诊断**，返回包含 `encoding`、`dialect`、`schema`、`rows`、`errors`、`warnings`、`empty_columns` 的 `ParseAnyResult`：

```moonbit
// 真实 GBK 字节（分号分隔、含空表头、重复表头、空列、多行引号与脏值）
let res = @moonbit-csv.diagnose_any(raw_gbk_bytes)

println(res.summary())
// encoding=GBK, dialect=Dialect(delimiter=';', quote='"', has_header=true),
// cols=8, valid_rows=5/7, errors=3, warnings=3, empty_columns=[col_2]

for e in res.errors {
  // 每条诊断包含 1-based line、col、field 与诊断分类（SyntaxError / TypeError / MissingValue）
  println(e)
}
for w in res.warnings {
  // 表头/结构告警：EmptyHeader / DuplicateHeader / EmptyColumn
  println(w)
}
```

- `parse_any(bytes, sample_size=100, strict_columns=false, has_header=None)`：宽容列宽，字段级诊断缺失必填值与类型错误；
- `diagnose_any(bytes, sample_size=100, has_header=None)`：开启 `strict_columns=true`，额外报告行列数错位。

### 2. 编码嗅探与解码（`encoding.mbt`）

```moonbit
let enc = @moonbit-csv.detect_encoding(raw_bytes)   // Utf8 | Utf8Bom | Gbk | Utf16Le | Utf16Be
let (text, detected) = @moonbit-csv.decode_bytes(raw_bytes)
let forced = @moonbit-csv.decode_bytes_with(raw_bytes, Gbk)
let gbk_out = @moonbit-csv.encode_bytes("订单号;金额\n1;99.5", Gbk) // Bytes?
```

### 3. 免写 Schema 推断与脏表头清理（`infer.mbt`）

- 逐列推断 `Int` / `Float` / `Bool` / `Date` / `Text`（`Int`+`Float` 自动拓宽为 `Float`；有空值自动标 `optional=true`）；
- 默认采用**多数表决（>=75%，样本数>=4）**：列内出现少量脏值（如 `NOT_NUM`、`2026-02-30`）不会把整列静默降级为 `Text`，而是在全表校验阶段给出精确的 `TypeError` 定位（传 `strict=true` 可要求 100% 一致）；
- 脏表头自动规范化：空表头命名为 `col_N`（防冲突）、重复表头追加 `_2`/`_3` 后缀、自动识别全空占位列（`empty_columns`）。

```moonbit
let (clean_table, hdr_report) = @moonbit-csv.normalize_table(raw_table)
let schema = @moonbit-csv.infer_schema(clean_table)
let (inferred_schema, decoded, report) = @moonbit-csv.infer_and_decode(raw_table)
```

### 4. 同模型主键 Diff（`diff.mbt`）

直接对两个 `TypedTable` 或 `ParseAnyResult`（甚至一个来自 GBK 分号导出、另一个来自 UTF-8-BOM 制表符导出）按主键做快照比对：
- 输出 `added`（新增行）、`removed`（删除行）、`changed`（含字段级 `FieldChange { field, old_value, new_value }`）、`unchanged_count`；
- 自动诊断主键异常：`DuplicateKey`（重复主键，保留首次出现并报错行号）、`MissingKey`（主键列缺失或主键单元格为空）。

```moonbit
let old_snap = @moonbit-csv.parse_any(gbk_v1_bytes)
let new_snap = @moonbit-csv.parse_any(utf8_bom_v2_bytes)

let diff = old_snap.diff_by_key(new_snap, "订单号")
println(diff.summary())
// key='订单号': +1 added, -1 removed, ~1 changed, =3 unchanged, 1 diagnostics
for row_diff in diff.changed {
  println(row_diff) // key=1002 [金额: 520 -> 599, 备注: ...]
}
for diag in diff.diagnostics {
  println(diag)     // [DuplicateKey] line 7, col 1, field '订单号': ...
}
```

### 5. 最小类型查询：`filter` / `select`（`query.mbt`）

极简 `Expr` AST 与谓词构建器（**不引入 SQL 解析器**），直接基于推断出的类型比较——数字按数值比（`100 > 20`，避免字符串字典序 `"100" < "20"` 陷阱）、日期按日历先后比、支持 `Int`/`Float` 混合比较与 `Null` 安全：

- 运算符：`Eq` / `Ne` / `Gt` / `Lt` / `Gte` / `Lte` / `In` / `IsNull` / `And` / `Or` / `Not`；
- 投影：`select(table, columns)` 按指定顺序裁剪列，自动去重与忽略不存在列名，结果可 `to_csv()` 直接导出。

```moonbit
let pred = @moonbit-csv.Expr::eq("已支付", BoolVal(true)).and_with(
  @moonbit-csv.Expr::gt("金额", FloatVal(250.0)),
)
let result = parsed.query(
  predicate=Some(pred),
  columns=Some(["订单号", "客户", "金额"]),
)
println(result.to_csv())
```

### 6. 基础解析与显式 Schema 能力（底层保留）

仍完整保留低层接口：`parse_csv`、`parse_csv_with_header`、`stringify_csv`、`sniff_dialect`、`CsvReader`（流式逐行读取）、`parse_recovering`（坏行跳过恢复）、`decode_with_schema`（显式手写 `Schema` 解码）与 `strip_bom`。

---

## 环境要求

- MoonBit 工具链，**moonc 版本不低于 1.0.0-rc3**（用 `moon version --all` 查看，输出含 `moonc v1.0.0-rc3+...` 或更高版本）；
- 首次使用前运行 `moon update` 初始化本地注册表索引，否则解析依赖 `LL728/moon_encoding` 会失败；
- 本包已发布到 mooncakes.io：`TangJinZhu-Dev/moonbit-csv@0.1.0`。

## 安装

使用 `moon add` 添加依赖，并在 `moon.pkg` 中引入：

```bash
moon update
moon add TangJinZhu-Dev/moonbit-csv
```

```text
// moon.pkg
import {
  "TangJinZhu-Dev/moonbit-csv",
}
```

### 最小完整示例（可直接复制运行）

在已引入本包的 `main` 包中：

```moonbit
fn main {
  // 构造原始字节：空表头 + 一行脏值，零配置自动识别
  let bytes = @moonbit-csv.encode_bytes(
    "id,,val\n1,,10\n2,,20\n3,,30\n4,,BAD\n",
    Utf8,
  ).unwrap()
  let res = @moonbit-csv.parse_any(bytes)
  println(res.summary())
  for e in res.errors {
    println(e)
  }
}
```

预期输出：摘要行包含 `encoding=UTF-8` 与 `empty_columns=[col_1]`（空表头被命名为 `col_1` 并识别为空列），随后诊断行给出 `val` 列脏值 `BAD` 的行/列/字段定位。

---

## 性能基准（Performance Benchmark）

实测（2026-12-25，云电脑 4 vCPU，`moon run cmd/bench`，Wasm 目标）：内存生成 1,000,000 行日志 CSV（50,788,842 字符，约 50.8 MB）并用 `CsvReader::next_row()` 流式逐行解析（含表头共 1,000,001 行，不建全表），生成+解析端到端墙钟约 **2.05 秒**（两次热运行 2.05s / 2.06s，优化前为 3.20s），约 **48.7 万行/秒**端到端吞吐。

| 测试场景 | 数据规模 | 耗时 | 吞吐量 | 备注 |
| --- | --- | --- | --- | --- |
| 生成 + `CsvReader::next_row()` 流式遍历 | 1,000,000 行 / 50.8 MB | ~2.05 s | ~48.7 万行/s | `cmd/bench` 实测，含数据生成（热路径优化前 ~3.20 s） |

---

## 真实脏样与命令行演示

[`examples/`](examples/) 目录提供真实脏样数据：
- [`examples/dirty_gbk.csv`](examples/dirty_gbk.csv)：真实 GBK 字节编码中文分号 CSV（含空表头、重复表头、混排空列、引号多行、非法数字与非法闰日）
- [`examples/bom_tab_multiline.tsv`](examples/bom_tab_multiline.tsv)：UTF-8 BOM + 制表符分隔 + 多行引号与双引号转义
- [`examples/dirty_headers_empty_cols.csv`](examples/dirty_headers_empty_cols.csv)：首尾空白表头 + 空表头 + 重复表头 + 多个混排空列 + 坏单元格
- [`examples/access_log.csv`](examples/access_log.csv) / [`examples/sample.csv`](examples/sample.csv)：日志与基础样例

运行检查、测试与零配置 CLI 演示：

```bash
# 代码格式化与静态检查
moon fmt
moon check --deny-warn

# 运行完整测试套件（148 个单元测试，覆盖编码嗅探/GBK解码/推断/脏表头/流式诊断/Diff/查询/基础解析与边界情况）
moon test

# 构建
moon build

# 运行零配置链路演示（内嵌真实 GBK 字节 -> detect + decode + infer + diagnose + 跨编码 diff + filter/select + UTF-16LE）
moon run cmd/main
```

`moon run cmd/main` 预期输出依次包含四段：

```text
=== moonbit-csv Zero-Config Pipeline Demo ===
[1] Zero-Config Parse & Diagnose on Raw GBK Export (...)
    Summary : encoding=GBK, ...
[2] Cross-Encoding Primary-Key Diff (v1: GBK/';' vs v2: UTF-8-BOM/'\t')
[3] Typed Filter & Select (已支付 == true AND 金额 > 250.0, ...)
[4] UTF-16LE BOM + Surrogate-Pair Zero-Config Parse
```

## License

- 本项目代码基于 [MIT License](LICENSE) 开源（Copyright (c) 2026 Tang Jinzhu）。
- 依赖 [`LL728/moon_encoding@0.3.0`](https://mooncakes.io/docs/LL728/moon_encoding@0.3.0/cmd/main) 基于 Apache-2.0 许可提供 WHATWG 字符集编解码表。
