# Module 03 — Spark SQL

## What you'll be able to do

- Explain the unified `SparkSession` model and how it replaced `SQLContext`/`HiveContext`, and how the Catalyst pipeline turns SQL text into executed plans.
- Write production-grade SQL and DataFrame code using built-in functions, window functions, aggregates (including `GROUPING SETS`/`ROLLUP`/`CUBE`), subqueries and CTEs.
- Choose among Python UDFs, pandas/Arrow UDFs, Scala UDFs and native expressions, with a clear view of the performance and governance trade-offs; implement typed UDAFs.
- Navigate catalogs, metastores, managed vs external tables, partitioned tables and Unity Catalog's three-level namespace.
- Read `EXPLAIN` output in all its forms (simple, extended, formatted, cost, codegen) and drive join strategy with hints.

**Prerequisites:** Modules 01 and 02.

**Version scope:** Spark 3.5 / 4.x, DBR 14+ with Unity Catalog. Spark 4.0 specifics (ANSI default, SQL scripting, pipe syntax, `SQL UDFs`, Python UDTFs) are called out.

---

## Table of contents

1. [Spark SQL overview](#1-spark-sql-overview)
2. [Writing SQL on DataFrames](#2-writing-sql-queries-on-dataframes)
3. [Built-in functions](#3-built-in-functions)
4. [Window functions](#4-window-functions)
5. [Aggregate functions](#5-aggregate-functions)
6. [User-defined functions](#6-user-defined-functions-udfs)
7. [User-defined aggregate functions](#7-user-defined-aggregate-functions-udafs)
8. [Subqueries](#8-subqueries)
9. [CTEs](#9-ctes-common-table-expressions)
10. [Catalog and metastore](#10-catalog-and-metastore)
11. [Managed vs external tables](#11-managed-vs-external-tables)
12. [Partitioned tables in SQL](#12-partitioned-tables-in-sql)
13. [Query execution plans](#13-sql-query-execution-plan)
14. [Broadcast joins in SQL](#14-broadcast-joins-in-sql)
15. [Deep-dive Q&A](#deep-dive-qa)
16. [Worked examples](#worked-examples)
17. [Cheat sheet](#cheat-sheet)
18. [Quiz](#quiz)
19. [Scenario-based problems](#scenario-based-problems)
20. [References](#references)

---

# Core concepts

## 1. Spark SQL overview

Spark SQL is the module that provides the DataFrame/Dataset API, the SQL dialect, the Catalyst optimizer, the Tungsten execution engine, and data source/catalog integration. SQL and DataFrame code compile to the same logical plan.

### Evolution of entry points

| Version | Entry point | Notes |
|---------|-------------|-------|
| 1.0 | `SQLContext` | Basic SQL over SchemaRDDs |
| 1.x | `HiveContext` | Superset: HiveQL parser, Hive UDFs, persistent Hive metastore, window functions (SQLContext lacked them in 1.x) |
| 2.0+ | `SparkSession` | Unifies both: `.sql()`, `.read`, `.catalog`, `.udf`, `.conf`. `enableHiveSupport()` replaces HiveContext. |
| 3.4+ | Spark Connect session | Thin client; same API surface minus RDD/JVM access |

`SQLContext`/`HiveContext` remain only for backwards compatibility (deprecated since 2.0; removed from PySpark in 4.0; verify before use). `SparkSession.builder.enableHiveSupport()` requires Hive classes and sets `spark.sql.catalogImplementation=hive` (static); without it the default is `in-memory` (catalog lost at end of session, though `spark.sql.warehouse.dir` is still used for managed table data). On Databricks, the catalog is Unity Catalog (or the legacy `hive_metastore` catalog) and Hive support is built in.

### Catalyst pipeline

```
SQL text
  | ParserInterface (ANTLR4, SqlBaseParser.g4)       -> Unresolved LogicalPlan
  | Analyzer (resolves relations, columns, functions, types via Catalog; type coercion; ANSI checks)
  |                                                   -> Analyzed LogicalPlan
  | Optimizer (batches of rules run to fixed point):
  |    - PushDownPredicate, ColumnPruning, ConstantFolding, BooleanSimplification
  |    - CollapseProject, CombineFilters, InferFiltersFromConstraints
  |    - ReorderJoin / CostBasedJoinReorder (CBO, needs table stats)
  |    - RewritePredicateSubquery (IN/EXISTS -> semi/anti joins), DecorrelateInnerQuery
  |    - Dynamic partition pruning, subquery reuse, rewrite of distinct/except/intersect
  |                                                   -> Optimized LogicalPlan
  | SparkPlanner (strategies: FileSourceStrategy, JoinSelection, Aggregation, ...)
  |                                                   -> SparkPlan (physical)
  | QueryExecution.preparations: EnsureRequirements (Exchange/Sort), AQE wrapper,
  |    CollapseCodegenStages (whole-stage codegen), ReuseExchangeAndSubquery
  v                                                   -> executedPlan -> RDD[InternalRow]
```

### Unity Catalog / Databricks specifics

- Three-level namespace `catalog.schema.table`; `USE CATALOG c; USE SCHEMA s;` set defaults. Legacy workspace Hive metastore is addressed as `hive_metastore.schema.table`.
- Photon replaces much of the physical execution (scan, filter, project, aggregate, join, sort, window) with a vectorised C++ engine; Catalyst planning is unchanged. Unsupported operators (e.g. Python UDFs) run in the JVM engine with row/columnar transitions.
- Databricks SQL warehouses run with ANSI mode on; standard clusters follow the runtime defaults (`spark.sql.ansi.enabled`: false before Spark 4.0 / DBR 17 line, true after; check your runtime).

---

## 2. Writing SQL queries on DataFrames

```python
orders = spark.read.table("main.sales.orders")
orders.createOrReplaceTempView("orders")                       # make DataFrame addressable from SQL

res = spark.sql("""
    SELECT customer_id,
           date_trunc('month', order_ts) AS month,
           SUM(amount)                  AS revenue
    FROM   orders
    WHERE  order_ts >= '2025-01-01'
    GROUP  BY customer_id, date_trunc('month', order_ts)
    HAVING SUM(amount) > 1000
    ORDER  BY revenue DESC
    LIMIT  100
""")                                                           # returns a DataFrame; lazy
res.show()
```

### Interchangeability

```python
# DataFrame
(orders.where("order_ts >= '2025-01-01'")
       .groupBy("customer_id", F.date_trunc("month", "order_ts").alias("month"))
       .agg(F.sum("amount").alias("revenue"))
       .where("revenue > 1000")
       .orderBy(F.desc("revenue")).limit(100))
```

Both produce the same optimised plan; mix them freely: build parts in SQL, post-process in Python and vice versa. You can also reference a DataFrame directly in the statement text (3.3+/3.4+): `spark.sql("SELECT * FROM {t}", t=df)`.

### Safe parameterisation (avoid f-string SQL injection)

```python
# Named parameter markers: Spark 3.4+
spark.sql("SELECT * FROM orders WHERE customer_id = :cid AND amount > :min_amt",
          args={"cid": 42, "min_amt": 100.0})
# Positional markers (3.5+)
spark.sql("SELECT * FROM orders WHERE customer_id = ? AND amount > ?", args=[42, 100.0])
# DataFrame / identifier substitution (3.4+ / uses {} placeholders)
spark.sql("SELECT * FROM {src} WHERE amount > :a", src=orders, args={"a": 5})
# Identifiers: IDENTIFIER clause
spark.sql("SELECT * FROM IDENTIFIER(:tbl)", args={"tbl": "main.sales.orders"})
```

Parameter markers are bound at the *parser* level as literals/expressions, so they cannot alter the structure of the statement. Never build SQL with f-strings from user input.

### DDL/DML and other statements via `spark.sql`

```python
spark.sql("USE CATALOG main"); spark.sql("USE SCHEMA sales")
spark.sql("CREATE OR REPLACE TEMP VIEW recent AS SELECT * FROM orders WHERE order_ts > current_date() - INTERVAL 7 DAYS")
spark.sql("SET spark.sql.shuffle.partitions=400")             # runtime conf
spark.sql("SET spark.sql.shuffle.partitions").show()          # read conf
spark.sql("SHOW TABLES IN main.sales")
spark.sql("DESCRIBE EXTENDED main.sales.orders")
```

`spark.sql` executes DDL/commands **eagerly** (the command runs when `spark.sql()` is called) while `SELECT` is lazy. A frequent surprise: `spark.sql("INSERT INTO ...")` runs immediately, no action required.

### Spark 4.0 additions worth knowing

- **SQL scripting** (`BEGIN ... END` blocks with variables, IF/WHILE/FOR, handlers).
- **Pipe syntax**: `FROM orders |> WHERE amount > 0 |> AGGREGATE SUM(amount) GROUP BY customer_id`.
- **SQL UDFs** (`CREATE FUNCTION f(x INT) RETURNS INT RETURN x + 1`) and **session variables** (`DECLARE VARIABLE`, 3.5+/DBR).
- **String collations**, `VARIANT` type, `try_*` functions; ANSI mode default.

---

## 3. Built-in functions

Hundreds of native functions are available; they are evaluated in the JVM/Photon with codegen, always preferred over UDFs. The authoritative list: the "Built-in Functions" page of the SQL reference (`SHOW FUNCTIONS`, `DESCRIBE FUNCTION EXTENDED name`).

### String

```python
df.select(
    F.upper("s"), F.lower("s"), F.initcap("s"), F.length("s"), F.trim("s"), F.ltrim("s"), F.rtrim("s"),
    F.lpad("s", 10, "0"), F.rpad("s", 10, "."),
    F.substring("s", 2, 3),                       # 1-based start, length
    F.substring_index("email", "@", -1),          # domain
    F.split("s", r"\s+"),                         # regex; 2nd arg is a Java regex; optional limit
    F.concat("a", "b"), F.concat_ws("-", "a", "b", "c"),   # concat -> NULL if any arg NULL; concat_ws skips NULLs
    F.regexp_extract("s", r"(\d+)-(\d+)", 2),     # group idx; '' if no match
    F.regexp_replace("s", r"\s+", " "),
    F.regexp_extract_all("s", F.lit(r"(\d+)"), 1),# 3.1+
    F.translate("s", "abc", "xyz"), F.replace("s", F.lit("a"), F.lit("b")),
    F.instr("s", "x"), F.locate("x", "s"),        # 1-based; 0 if absent
    F.format_string("%05d-%s", "n", "s"), F.format_number("x", 2),
    F.levenshtein("a", "b"), F.soundex("s"), F.sha2("s", 256), F.md5("s"), F.xxhash64("a", "b"), F.hash("a"),
    F.base64("b"), F.encode("s", "UTF-8"), F.decode("b", "UTF-8"),
    F.col("s").like("a%"), F.col("s").rlike("^a.*z$"), F.col("s").ilike("a%"),   # ilike 3.3+
)
```

Gotchas: regexes use Java syntax and need escaping (`\\d` in Python normal strings, use raw strings); SQL string literals treat backslash as escape unless `spark.sql.parser.escapedStringLiterals=true`, so in SQL `'\\d+'` is needed (or prefix `r'\d+'` in 3.x raw literals). `concat` NULL propagation vs `concat_ws` is a classic. `split` returns an array; `split(s, '|')` treats `|` as regex alternation, so escape as `'\\|'`.

### Numeric and math

```python
F.abs, F.ceil, F.floor, F.round("x", 2) /* HALF_UP */, F.bround("x", 2) /* HALF_EVEN */,
F.sqrt, F.pow("x", 2), F.exp, F.log("x"), F.log10, F.log2, F.signum, F.greatest("a","b"), F.least("a","b"),
F.pmod("a", F.lit(7)),     # positive modulo; % keeps the sign of the dividend
F.rand(seed=1), F.randn(seed=1), F.conv("ff", 16, 10), F.bin("n"), F.hex("n"),
F.try_divide("a", "b")    # NULL on divide-by-zero in ANSI mode (3.5+/4.0 python wrappers; else F.expr)
```

Note: integer division uses `div` in SQL (`7 div 2 = 3`), `/` returns double (or decimal for decimals). `round` on decimals preserves scale rules; `floor`/`ceil` return `bigint` (or decimal for decimal input).

### Date / time

```python
F.current_date(), F.current_timestamp(), F.now()
F.to_date("s", "yyyy-MM-dd"), F.to_timestamp("s", "yyyy-MM-dd HH:mm:ss"), F.make_date("y", "m", "d"),
F.date_format("ts", "yyyy-MM"), F.date_trunc("week", "ts"), F.trunc("d", "month"),
F.date_add("d", 7), F.date_sub("d", 7), F.add_months("d", 1), F.datediff("end", "start"),
F.months_between("a", "b"), F.last_day("d"), F.next_day("d", "Mon"),
F.year("d"), F.month("d"), F.dayofmonth("d"), F.dayofweek("d") /* 1=Sunday */, F.weekofyear("d"), F.quarter("d"),
F.hour("ts"), F.minute("ts"), F.unix_timestamp("ts"), F.from_unixtime("sec", "yyyy-MM-dd HH:mm:ss"),
F.from_utc_timestamp("ts", "America/New_York"), F.to_utc_timestamp("ts", "America/New_York"),
F.window("ts", "10 minutes", "5 minutes")      # time-bucketing struct (start, end); sliding windows
F.expr("timestampdiff(HOUR, a, b)")           # SQL function (3.3+); Python wrapper availability varies by version
```

```sql
SELECT date_trunc('hour', ts), ts + INTERVAL 1 DAY, ts - INTERVAL '2' HOUR,
       extract(YEAR FROM ts), date_part('dow', ts),
       timestampadd(MINUTE, 15, ts), timestampdiff(DAY, a, b)
```

Pitfalls: `dayofweek` is 1=Sunday (use `weekday` for Monday=0); `weekofyear` follows ISO-8601; `datediff(end, start)` argument order; `unix_timestamp()` with a bad pattern returns NULL (non-ANSI) while `to_timestamp` in ANSI errors; always pin `spark.sql.session.timeZone` (preferably `UTC`); `current_timestamp()` is evaluated once per query (stable within the query), and `now()` is an alias.

### Conditional, collection, misc

```python
F.when(...).otherwise(...), F.coalesce, F.nvl, F.nullif, F.ifnull, F.greatest, F.least, F.expr("CASE ... END"),
F.array, F.struct, F.create_map, F.explode, F.element_at, F.transform, F.filter, F.aggregate,
F.monotonically_increasing_id(),         # unique, NOT consecutive, partition-dependent, non-deterministic across recompute
F.spark_partition_id(), F.input_file_name() /* deprecated; use _metadata */, F.uuid()/F.expr("uuid()"),
F.typeof("c"), F.assert_true(cond), F.raise_error("msg"),
F.from_json, F.to_json, F.schema_of_json, F.get_json_object, F.json_tuple, F.from_csv, F.parse_url
```

### Discovering functions

```sql
SHOW FUNCTIONS LIKE 'array*';
DESCRIBE FUNCTION EXTENDED transform;
```

### Function behaviour that depends on ANSI mode

| Function | Non-ANSI | ANSI |
|----------|----------|------|
| `arr[idx]` / `element_at` out of bounds | NULL | error (use `try_element_at`) |
| `x / 0` | NULL | error (use `try_divide`) |
| `cast` invalid | NULL | error (use `try_cast`) |
| `date_add` / date parsing invalid | NULL | error |
| `sum` overflow on ints | wraps / widens | error (`try_sum`) |

---

## 4. Window functions

A window function computes a value per row over a *frame* of related rows without collapsing them (unlike `GROUP BY`).

```
<function> OVER (
   [PARTITION BY expr, ...]        -- defines independent groups (shuffle key)
   [ORDER BY expr [ASC|DESC] [NULLS FIRST|LAST], ...]   -- ordering within a partition
   [ROWS | RANGE BETWEEN <start> AND <end>]            -- frame (physical rows vs value range)
)
```

### Function families

| Family | Functions | Frame-sensitive? |
|--------|-----------|------------------|
| Ranking | `row_number`, `rank`, `dense_rank`, `percent_rank`, `cume_dist`, `ntile(n)` | No (ignore frame; require ORDER BY) |
| Offset | `lag(col, n, default)`, `lead(col, n, default)` | No |
| Value | `first_value`, `last_value`, `nth_value(col, n)` | **Yes** |
| Aggregate | `sum`, `avg`, `min`, `max`, `count`, `collect_list`, ... | **Yes** |

```python
from pyspark.sql import Window
from pyspark.sql import functions as F

emp = spark.createDataFrame(
    [("eng", "a", 100), ("eng", "b", 100), ("eng", "c", 90), ("ops", "d", 70), ("ops", "e", 80)],
    "dept STRING, name STRING, sal INT")

w = Window.partitionBy("dept").orderBy(F.desc("sal"))

emp.select("*",
   F.row_number().over(w).alias("rn"),        # 1,2,3 unique, tie-break arbitrary unless fully ordered
   F.rank().over(w).alias("rank"),            # ties share rank, gaps follow: 1,1,3
   F.dense_rank().over(w).alias("dense"),     # ties share rank, no gaps: 1,1,2
   F.ntile(2).over(w).alias("half"),          # bucket 1..n; sizes differ by at most 1
   F.percent_rank().over(w).alias("pr"),      # (rank-1)/(n-1)
   F.cume_dist().over(w).alias("cd"),         # rows <= current / n
   F.lag("sal", 1).over(w).alias("prev_sal"), # previous row in order (NULL for first)
   F.lead("sal", 1, 0).over(w).alias("next_sal"),
).show()
```

```
dept name sal rn rank dense half pr  cd        prev next
eng  a    100 1  1    1     1    0.0 0.667     null 100
eng  b    100 2  1    1     1    0.0 0.667     100  90
eng  c    90  3  3    2     2    1.0 1.0       100  0
```

### Frames: ROWS vs RANGE

```
ROWS  BETWEEN 2 PRECEDING AND CURRENT ROW      -- physical offset: this row and 2 before it
RANGE BETWEEN INTERVAL 7 DAYS PRECEDING AND CURRENT ROW  -- logical value range on the ORDER BY key
ROWS  BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW         -- running total
```

**Defaults (critical):**
- With `ORDER BY` and no frame: `RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW`. **Peers (ties on the order key) share the same running value.**
- Without `ORDER BY`: the frame is the entire partition.
- `last_value` with the default frame returns the *current peer group's* last value, not the partition's last. Use `ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING`.

```python
w_run  = Window.partitionBy("dept").orderBy("sal").rowsBetween(Window.unboundedPreceding, Window.currentRow)
w_all  = Window.partitionBy("dept").orderBy("sal").rowsBetween(Window.unboundedPreceding, Window.unboundedFollowing)
w_roll = Window.partitionBy("user").orderBy("ts").rowsBetween(-6, 0)                       # last 7 rows
w_time = Window.partitionBy("user").orderBy(F.col("ts").cast("long")).rangeBetween(-7*86400, 0)  # last 7 days by value

df.select("*",
    F.sum("amt").over(w_run).alias("running"),
    F.last("amt").over(w_all).alias("last_in_dept"),
    F.avg("amt").over(w_time).alias("avg_7d"))
```

`RANGE` with offsets requires a single numeric/date/timestamp ORDER BY expression. SQL supports `RANGE BETWEEN INTERVAL 7 DAYS PRECEDING AND CURRENT ROW` on timestamp/date order keys.

### Window internals and cost

- Physical operator: `Window` preceded by `Exchange hashpartitioning(partitionKeys)` and `Sort (partitionKeys, orderKeys)`. Each distinct (partition, order) specification triggers its own Exchange+Sort; multiple window expressions with the same spec are evaluated in a single `Window` operator. **Minimise the number of distinct window specs.**
- No `PARTITION BY` = all data in **one partition** (`Exchange SinglePartition`); a warning is logged ("No Partition Defined for Window operation"). Avoid on big data.
- Skew: a hot partition key means one giant task; the whole partition is buffered (spills to disk above thresholds: `spark.sql.windowExec.buffer.in.memory.threshold` (4096 rows), `spark.sql.windowExec.buffer.spill.threshold`).
- Frames with `UNBOUNDED PRECEDING` run as running aggregates (O(n)); sliding frames use per-row recompute or specialised sliding aggregators (cost ~ frame size for non-invertible aggregates such as `max`).
- Photon accelerates `Window` for common functions.
- **Top-N per group** pattern: `row_number()` + filter. Catalyst has `WindowGroupLimit` (3.5+, `spark.sql.optimizer.windowGroupLimitThreshold` default 1000) that pushes a per-group limit before the shuffle for `rn <= k`, `rank`, `dense_rank` filters.

```python
top3 = (emp.withColumn("rn", F.row_number().over(w)).filter("rn <= 3"))
```

```sql
SELECT * FROM (
  SELECT *, row_number() OVER (PARTITION BY dept ORDER BY sal DESC, name) AS rn FROM emp
) WHERE rn <= 3;

-- Databricks / Spark 3.5+: QUALIFY clause (Databricks Runtime 14.x+; not in OSS 3.5; check version)
SELECT * FROM emp QUALIFY row_number() OVER (PARTITION BY dept ORDER BY sal DESC) <= 3;
```

### Common patterns

```sql
-- Dedupe keep latest per key (deterministic: add a total-order tiebreaker)
SELECT * EXCEPT (rn) FROM (
  SELECT *, row_number() OVER (PARTITION BY id ORDER BY updated_at DESC, ingest_id DESC) AS rn FROM src)
WHERE rn = 1;

-- Sessionisation: gap-based session ids
WITH x AS (
  SELECT *, LAG(ts) OVER (PARTITION BY user ORDER BY ts) AS prev_ts FROM events),
y AS (
  SELECT *, SUM(CASE WHEN prev_ts IS NULL OR ts - prev_ts > INTERVAL 30 MINUTES THEN 1 ELSE 0 END)
            OVER (PARTITION BY user ORDER BY ts ROWS UNBOUNDED PRECEDING) AS session_id FROM x)
SELECT * FROM y;

-- Gaps and islands, running totals, period-over-period
SELECT dt, rev, rev - LAG(rev, 1) OVER (ORDER BY dt) AS delta,
       SUM(rev) OVER (ORDER BY dt ROWS UNBOUNDED PRECEDING) AS cum
FROM daily;
```

### Gotchas

- `row_number` over non-unique order keys is non-deterministic; add tiebreakers.
- `lag/lead` use the partition order, not time adjacency: missing days produce "previous available row".
- `first(col, ignorenulls=True)` / `last(col, ignorenulls=True)` over a frame implement forward-fill:

```python
ff = Window.partitionBy("sensor").orderBy("ts").rowsBetween(Window.unboundedPreceding, Window.currentRow)
df.withColumn("val_ff", F.last("val", ignorenulls=True).over(ff))
```
- Window functions cannot appear in `WHERE`/`GROUP BY`/`HAVING`: wrap in a subquery/CTE or use `QUALIFY` where available.
- `NULLS` ordering: Spark default ASC = NULLS FIRST, DESC = NULLS LAST.

---

## 5. Aggregate functions

```python
orders.groupBy("customer_id").agg(
    F.count("*").alias("n"),                          # counts rows
    F.count("coupon").alias("n_coupon"),              # counts non-null
    F.countDistinct("sku").alias("skus"),             # exact; heavy
    F.approx_count_distinct("sku", rsd=0.02),         # HyperLogLog++; default rsd 0.05
    F.sum("amount"), F.avg("amount"), F.min("ts"), F.max("ts"),
    F.stddev("amount"), F.variance("amount"), F.skewness("amount"), F.kurtosis("amount"),
    F.corr("a", "b"), F.covar_pop("a", "b"),
    F.first("status", ignorenulls=True), F.last("status"),         # order-dependent: non-deterministic without ordering
    F.collect_list("sku"), F.collect_set("sku"),                   # driver/executor memory risk for big groups
    F.max_by("sku", "amount"), F.min_by("sku", "amount"),          # value at argmax/argmin (3.0+; Python wrapper 3.3+)
    F.percentile_approx("amount", [0.5, 0.9, 0.99], 10000),       # accuracy param, default 10000
    F.percentile("amount", 0.5),                                   # exact (sorts)
    F.mode("status"),                                              # 3.4+
    F.sum(F.when(F.col("status") == "ok", 1).otherwise(0)),        # conditional aggregate
    F.expr("count(*) FILTER (WHERE status = 'ok')"),               # SQL FILTER clause
    F.bool_and("flag"), F.bool_or("flag"), F.bit_and("m"),
    F.any_value("name"),                                           # 3.4+
)
```

### Execution: partial/final aggregation

```
HashAggregate(keys=[k], functions=[sum(v)])                 <- final (merge)
+- Exchange hashpartitioning(k, 200)
   +- HashAggregate(keys=[k], functions=[partial_sum(v)])   <- map-side partial aggregation
```

Physical operators: `HashAggregate` (fast, unsafe row hash map; spills by falling back to sort when the map is too large), `ObjectHashAggregate` (for non-primitive aggregates such as `collect_list`, `percentile_approx`; falls back to sort-based after `spark.sql.objectHashAggregate.sortBased.fallbackThreshold` (128 keys)), `SortAggregate` (when the aggregation buffer is not mutable fixed-width or hash path unavailable). Partial aggregation reduces shuffle volume; aggregates with `DISTINCT` rewrite into a two-level aggregation (`Expand` + aggregate) and can blow up (n distinct aggregates = n x row multiplication).

```sql
-- distinct aggregates over different columns -> Expand node: rows x (#distinct + 1)
SELECT k, COUNT(DISTINCT a), COUNT(DISTINCT b), SUM(v) FROM t GROUP BY k;
```

### GROUPING SETS, ROLLUP, CUBE

```sql
SELECT region, product, SUM(amt) AS rev, GROUPING(region) g_r, GROUPING_ID(region, product) gid
FROM sales
GROUP BY ROLLUP (region, product);                 -- (region,product), (region), ()

GROUP BY CUBE (region, product)                    -- all 4 combos
GROUP BY GROUPING SETS ((region, product), (region), (product), ())
```

```python
sales.rollup("region", "product").agg(F.sum("amt"), F.grouping_id())
sales.cube("region", "product").agg(F.sum("amt"))
```

Implemented via `Expand` (replicates each row once per grouping set, tagging `spark_grouping_id`), then one aggregation: cost = rows x sets. NULLs in subtotal rows are indistinguishable from real NULLs, hence `grouping()`/`grouping_id()`.

### Gotchas and tuning

- `count(distinct)` vs `approx_count_distinct`: exact distinct requires full shuffle of distinct values per group; approx uses constant memory (+/- rsd).
- `collect_list` on skewed keys (millions of values) builds huge arrays: OOM. Prefer window/analytic alternatives or aggregate before collecting.
- `first`/`last` without ordering are non-deterministic. Use `max_by`/`min_by` or window functions with explicit ordering.
- `avg` of ints returns double; `sum` of ints returns bigint; `sum` of decimal widens precision by 10 digits (capped at 38).
- Global aggregation (no `GROUP BY`) produces one row even on empty input (`count=0`, `sum=NULL`), whereas grouped aggregation on empty input produces zero rows.
- `GROUP BY` positional/aliases: `GROUP BY 1` works (`spark.sql.groupByOrdinal` true); alias references are allowed (`spark.sql.groupByAliases` true). Spark 3.4+ supports `GROUP BY ALL`.
- Skewed keys in `groupBy`: salt two-stage aggregation (partial by `(k, salt)` then final by `k`), valid for decomposable aggregates (sum, count, min, max; for avg carry sum and count).
- Pandas-based aggregation: grouped-agg pandas UDFs (Section 6) and `applyInPandas` bypass the optimised HashAggregate and require Arrow transfer; use for non-decomposable custom logic only.
- `spark.sql.shuffle.partitions` and AQE determine the reducer count for final aggregation.

### Statistical and approximate helpers

```sql
SELECT approx_percentile(amt, array(0.5, 0.95), 10000), percentile(amt, 0.5) FROM t;
SELECT histogram_numeric(amt, 10) FROM t;       -- array of (x, y) bins
SELECT count_min_sketch(id, 0.01, 0.99, 42) FROM t;
```

---

## 6. User-defined functions (UDFs)

### The performance ladder

```
fastest   Built-in / native expression (Catalyst-visible, codegen, Photon)
   |      SQL UDF (CREATE FUNCTION ... RETURN <expr>)  -> inlined, optimised like an expression
   |      Scala/Java UDF (JVM, opaque to optimizer, no pickling; Photon falls back)
   |      Pandas (Arrow) UDF  -> columnar batches JVM <-> Python via Arrow; vectorised
   v      Python UDF (row-at-a-time, pickle serialisation JVM <-> Python)
slowest   RDD lambdas / plain Python loops on collected data
```

### Python UDF (row-at-a-time)

```python
from pyspark.sql.functions import udf
from pyspark.sql.types import StringType

@udf(returnType=StringType())
def mask_email(e):
    if e is None:                    # always handle NULL: UDFs receive None
        return None
    user, _, domain = e.partition("@")
    return user[:1] + "***@" + domain

df.withColumn("email_m", mask_email("email"))
spark.udf.register("mask_email", mask_email)     # use from SQL; or spark.udf.register("f", lambda x: x, "int")
```

Costs: each row serialised to Python via pickle, evaluated, serialised back; the Python worker process lives beside each task; the plan shows `BatchEvalPython` (classic) or `ArrowEvalPython`. UDFs are black boxes: **no predicate pushdown through them, no constant folding, no Photon**; Catalyst may evaluate a UDF more than once if the column is referenced multiple times (non-deterministic or expensive UDFs; mark `.asNondeterministic()` when appropriate), and it cannot reorder filters beyond them safely. Spark 3.5 / 4.0 adds optional **Arrow-optimised Python UDFs** (`useArrow=True`, or `spark.sql.execution.pythonUDF.arrow.enabled`), which keep the row-at-a-time function API but use Arrow transfer for speed.

### Pandas UDFs (vectorised, Arrow)

```python
import pandas as pd
from pyspark.sql.functions import pandas_udf

# Series -> Series (scalar)
@pandas_udf("double")
def zscore(s: pd.Series) -> pd.Series:
    return (s - s.mean()) / s.std()          # NOTE: mean/std over the *batch* (<= maxRecordsPerBatch), not the group!

# Iterator of Series -> Iterator of Series: one-time init (e.g. load model once per task)
from typing import Iterator
@pandas_udf("double")
def predict(batches: Iterator[pd.Series]) -> Iterator[pd.Series]:
    model = load_model()                      # expensive, once per task
    for s in batches:
        yield pd.Series(model.predict(s.to_frame()))

# Grouped aggregate: Series -> scalar, usable in groupBy().agg() and as window function
@pandas_udf("double")
def median_udf(s: pd.Series) -> float:
    return s.median()
df.groupBy("k").agg(median_udf("v"))

# Grouped map: whole group as pandas DataFrame (applyInPandas)
def normalise(pdf: pd.DataFrame) -> pd.DataFrame:
    pdf["v"] = (pdf["v"] - pdf["v"].mean()) / pdf["v"].std()
    return pdf
df.groupBy("k").applyInPandas(normalise, schema=df.schema)

# Co-grouped
df1.groupBy("k").cogroup(df2.groupBy("k")).applyInPandas(fn, schema)

# Map in pandas / Arrow: iterator of DataFrames -> iterator of DataFrames (no group)
def filt(it: Iterator[pd.DataFrame]) -> Iterator[pd.DataFrame]:
    for pdf in it:
        yield pdf[pdf.v > 0]
df.mapInPandas(filt, schema=df.schema)
df.mapInArrow(arrow_fn, schema=df.schema)       # 3.3+: pyarrow RecordBatches, no pandas conversion
```

Key facts:
- Batch size: `spark.sql.execution.arrow.maxRecordsPerBatch` (default 10000). **Scalar pandas UDFs see batches, not groups**: group-level statistics need `applyInPandas`/grouped agg.
- `applyInPandas` loads each **entire group** into worker memory: skewed groups OOM Python (memory overhead). Use `spark.executor.pyspark.memory` and `memoryOverhead` to size.
- Arrow-related configs: `spark.sql.execution.arrow.pyspark.enabled` (controls `toPandas/createDataFrame`; default false in OSS 3.5, enabled by default in 4.0 / on Databricks), `spark.sql.execution.arrow.pyspark.fallback.enabled` (true).
- Type hints define the pandas UDF kind in 3.x (`pd.Series -> pd.Series`, `Iterator[...]`, scalar for agg). The old `PandasUDFType` enum style is deprecated.
- Python UDTFs (`@udtf`, 3.5+) return multiple rows per input and can be registered for SQL (`SELECT * FROM my_udtf(1, 2)`); Python Data Source API in 4.0.
- Isolation: UDF code runs in a separate Python process; library dependencies must exist on every executor (`--py-files`, `%pip`, `spark.archives`, or Databricks cluster libraries). On UC shared clusters, Python UDFs run in a sandbox (limited syscalls/network).

### Scala / Java UDFs

```scala
import org.apache.spark.sql.functions.udf
val addTax = udf((x: Double) => x * 1.2)               // opaque to Catalyst, but no serialisation to Python
spark.udf.register("add_tax", addTax)
df.withColumn("g", addTax($"x"))
```

Prefer typed Catalyst expressions or `Column`-composition when possible; Scala UDF requires a non-nullable primitive caution (`(x: Double)` receives `null` as 0.0 for primitives in some paths: use `java.lang.Double` / `Option` to detect NULL). Registering from a JAR: `CREATE FUNCTION f AS 'com.acme.MyUDF' USING JAR '...'` (Hive UDF API; on Databricks UC prefer Python/SQL UDFs registered in the catalog).

### SQL and Unity Catalog functions

```sql
CREATE OR REPLACE FUNCTION main.utils.net(amount DOUBLE, rate DOUBLE DEFAULT 0.2)
RETURNS DOUBLE
RETURN amount * (1 - rate);

CREATE OR REPLACE FUNCTION main.utils.mask(e STRING)
RETURNS STRING
LANGUAGE PYTHON
AS $$
  return None if e is None else e[:1] + "***"
$$;
```

UC functions are governed objects (GRANT EXECUTE), versionable and reusable across workloads; SQL UDFs are inlined (fast); Python UC functions run in an isolated sandbox. Temporary SQL functions: `CREATE TEMPORARY FUNCTION` (session scope).

### Governance and correctness

| Topic | Guidance |
|-------|----------|
| NULLs | Handle `None`; define explicit return types (wrong return type => silently NULL) |
| Determinism | Mark non-deterministic (`.asNondeterministic()`) or Spark may duplicate/eliminate calls |
| Exceptions | An exception in a UDF fails the task (4 retries then job); catch and return NULL/struct with error field for bad rows |
| State | Do not mutate globals; tasks may be retried or run speculatively |
| Closure size | Large captured objects are pickled with each task; use `spark.sparkContext.broadcast` (classic) or load lazily within an iterator pandas UDF |
| Return type | Complex returns: `StructType`/`ArrayType`; for pandas UDF return `pd.DataFrame` for struct |
| Testing | Unit-test the Python function separately from Spark |

### How to avoid UDFs

```python
# UDF: parse a "k=v;k=v" string
@udf("map<string,string>")
def parse(s): return dict(p.split("=") for p in s.split(";")) if s else None

# Native: str_to_map + higher-order functions
df.withColumn("m", F.expr("str_to_map(s, ';', '=')"))
# UDF: sum of squares of an array -> aggregate(arr, 0D, (acc, x) -> acc + x * x)
# UDF: conditional logic -> CASE WHEN ; UDF: regex -> regexp_extract; UDF: JSON path -> get_json_object / from_json / variant
```

---

## 7. User-defined aggregate functions (UDAFs)

A UDAF is a custom aggregation with a buffer, `update` (per row), `merge` (combine partial buffers across partitions) and `finish`. It must be associative/commutative for partial aggregation to be correct.

### Scala typed `Aggregator` (current API, Spark 3.0+)

```scala
import org.apache.spark.sql.{Encoder, Encoders, functions}
import org.apache.spark.sql.expressions.Aggregator

case class AvgBuf(sum: Double, count: Long)

object MyAvg extends Aggregator[Double, AvgBuf, Double] {
  def zero: AvgBuf = AvgBuf(0.0, 0L)                                  // identity buffer
  def reduce(b: AvgBuf, a: Double): AvgBuf = AvgBuf(b.sum + a, b.count + 1)   // fold a row
  def merge(b1: AvgBuf, b2: AvgBuf): AvgBuf = AvgBuf(b1.sum + b2.sum, b1.count + b2.count)
  def finish(r: AvgBuf): Double = if (r.count == 0) Double.NaN else r.sum / r.count
  def bufferEncoder: Encoder[AvgBuf] = Encoders.product
  def outputEncoder: Encoder[Double] = Encoders.scalaDouble
}

spark.udf.register("my_avg", functions.udaf(MyAvg))                  // untyped use from SQL / DataFrame
spark.sql("SELECT dept, my_avg(sal) FROM emp GROUP BY dept")
ds.select(MyAvg.toColumn)                                            // typed Dataset use
```

- The old `UserDefinedAggregateFunction` (untyped, Spark 1.5-2.x style) is **deprecated since 3.0**; use `Aggregator` + `functions.udaf`.
- Aggregators run as `ObjectHashAggregate`/`SortAggregate` (buffer serialised via encoder): slower than built-ins but pure JVM.

### Python: no direct UDAF class: use these instead

| Need | Python tool |
|------|-------------|
| Per-group scalar from a Series | Grouped-agg pandas UDF (`Series -> scalar`), also works as a window function with bounded/unbounded frames |
| Arbitrary per-group transformation | `groupBy().applyInPandas(func, schema)` |
| Composition of built-ins | `F.aggregate(F.collect_list(...), zero, merge, finish)` (memory risk) or `F.expr` with `aggregate`/`reduce` |
| Hot-path custom aggregation | Write Scala `Aggregator` and call from PySpark via a registered JAR UDF |

```python
@pandas_udf("double")
def weighted_avg(v: pd.Series, w: pd.Series) -> float:
    return float((v * w).sum() / w.sum())

df.groupBy("k").agg(weighted_avg("v", "w"))
```

Grouped-agg pandas UDFs do **not** support partial aggregation: the full group's data is shipped to Python (no map-side combine), so cost is proportional to total rows (shuffle all rows by key). Therefore they are far costlier than native `sum/avg`; reserve for statistics with no native equivalent.

### Design rules for any UDAF

1. Buffer must be small and serialisable.
2. `merge` must be associative and commutative (partition and merge order are not deterministic).
3. `zero` is an identity: `merge(zero, x) == x`.
4. Avoid unbounded buffers (collecting all values) except via sketches (HLL, t-digest, KLL) which Spark exposes natively in newer versions (`approx_count_distinct`, `percentile_approx`, `count_min_sketch`, and DBR/4.0 sketch functions `hll_sketch_agg`, `theta_sketch_agg`).
5. Test on skewed/empty groups and with `repartition(1)` vs `repartition(200)` to confirm identical results.

---

## 8. Subqueries

### Taxonomy

| Kind | Location | Example |
|------|----------|---------|
| Scalar subquery | SELECT/WHERE expr (must return <= 1 row, 1 column) | `amount > (SELECT avg(amount) FROM orders)` |
| `IN` / `NOT IN` | WHERE/HAVING | `id IN (SELECT id FROM vip)` |
| `EXISTS` / `NOT EXISTS` | WHERE | `EXISTS (SELECT 1 FROM returns r WHERE r.oid = o.id)` |
| Derived table (inline view) | FROM | `FROM (SELECT ...) t` |
| `LATERAL` subquery | FROM (3.2+; references earlier FROM items) | `FROM t, LATERAL (SELECT ... WHERE x = t.x)` |
| Quantified | `ANY/SOME/ALL` | Limited support; rewrite as joins/aggregates |

**Non-correlated**: does not reference outer columns; evaluated once (scalar subquery: executed first as its own job, result broadcast as a literal) or rewritten to a join. **Correlated**: references outer query columns; logically per-row, but Spark rewrites to joins.

```sql
-- Non-correlated scalar: runs once; shows as ScalarSubquery in plan
SELECT * FROM orders WHERE amount > (SELECT avg(amount) FROM orders);

-- Correlated EXISTS -> LeftSemi join
SELECT * FROM orders o
WHERE EXISTS (SELECT 1 FROM refunds r WHERE r.order_id = o.id);

-- Correlated NOT EXISTS -> LeftAnti join
SELECT * FROM customers c
WHERE NOT EXISTS (SELECT 1 FROM orders o WHERE o.customer_id = c.id);

-- Correlated scalar subquery -> left outer join + aggregate (with count-bug handling)
SELECT c.id,
       (SELECT max(o.amount) FROM orders o WHERE o.customer_id = c.id) AS max_amt
FROM customers c;

-- IN subquery -> LeftSemi; NOT IN -> null-aware LeftAnti
SELECT * FROM orders WHERE customer_id IN (SELECT id FROM vip);
SELECT * FROM orders WHERE customer_id NOT IN (SELECT id FROM blocked);   -- watch NULLs

-- Subquery in FROM
SELECT dept, avg_sal FROM (SELECT dept, avg(sal) avg_sal FROM emp GROUP BY dept) WHERE avg_sal > 100;
```

### How Catalyst processes them

- `RewritePredicateSubquery`: `IN`/`EXISTS` -> `LeftSemi`; `NOT IN`/`NOT EXISTS` -> `LeftAnti` (`NOT IN` is *null-aware*).
- `RewriteCorrelatedScalarSubquery`/`DecorrelateInnerQuery` (3.4 expanded): correlated scalar subqueries become `LeftOuter` joins on correlation keys, with extra handling so COUNT subqueries return 0 (not NULL) for non-matching rows.
- Scalar subqueries that return more than one row raise `SCALAR_SUBQUERY_TOO_MANY_ROWS` at runtime.
- Subqueries in unsupported positions (e.g. correlated subquery within certain `OR` branches or in `JOIN ON` conditions) can raise errors; rewrite as explicit joins.
- Repeated identical subqueries are deduplicated (`ReuseSubquery`).
- Dynamic partition pruning also uses subquery-like plans (`dynamicpruning#...`) injected into scans.

### Performance guidance

| Pattern | Guidance |
|---------|----------|
| `col IN (big list literal)` | Large literal lists bloat the plan; load into a table/view and join (`LeftSemi`) |
| `NOT IN (subquery)` | Null-aware anti join; single-column OK (broadcast-able), multi-column falls back to nested loop. Prefer `NOT EXISTS`/anti-join unless NULL semantics are required |
| Correlated scalar subquery per row | Fine in Spark (rewritten to a join), but prefer explicit join + window/aggregate for clarity and CBO |
| Scalar subquery with filter on big table | Executes a separate job before main query; watch for long-running pre-jobs |
| `DISTINCT` in IN subquery | Unnecessary: semi join dedups logically |

### Examples: top-per-group three ways

```sql
-- 1) window (preferred)
SELECT * FROM (SELECT *, rank() OVER (PARTITION BY dept ORDER BY sal DESC) r FROM emp) WHERE r = 1;
-- 2) correlated subquery
SELECT * FROM emp e WHERE sal = (SELECT max(sal) FROM emp WHERE dept = e.dept);
-- 3) join to aggregate
SELECT e.* FROM emp e JOIN (SELECT dept, max(sal) m FROM emp GROUP BY dept) x
  ON e.dept = x.dept AND e.sal = x.m;
```

All three yield the same results (ties kept); the window plan is typically one shuffle, the subquery/join variants two scans.

---

## 9. CTEs (Common Table Expressions)

```sql
WITH recent AS (
    SELECT * FROM orders WHERE order_ts >= current_date() - INTERVAL 30 DAYS
),
by_cust AS (
    SELECT customer_id, SUM(amount) AS rev, COUNT(*) AS n FROM recent GROUP BY customer_id
),
ranked AS (
    SELECT *, ntile(10) OVER (ORDER BY rev DESC) AS decile FROM by_cust
)
SELECT decile, COUNT(*) AS customers, SUM(rev) AS rev FROM ranked GROUP BY decile ORDER BY decile;
```

### Semantics

- A CTE is a **named query fragment, not a materialised temp table**. By default it is **inlined** at every reference. If referenced twice, the work (scan, joins, aggregations) may execute twice, unless Spark detects identical subplans and reuses an exchange/subquery (`ReusedExchange`) or you cache.
- Spark decides via the `InlineCTE` optimizer rule: a CTE referenced once is inlined; one referenced multiple times is kept as `CTERelationDef`/`CTERelationRef` and may still be inlined, notably when the definition is cheap or contains no non-deterministic expressions (exact behaviour has changed across versions, and Spark 4.0 reworked CTE handling). In practice: **do not assume materialisation**. Use `CACHE TABLE`/temp table/`df.cache()` for guaranteed reuse (with the cost of materialising).
- Non-deterministic expressions (`rand()`) or `spark.sql.legacy.ctePrecedencePolicy` impact result semantics when a CTE is referenced multiple times; with inlining, `rand()` may evaluate separately per reference.
- Chained CTEs may reference earlier ones; nested `WITH` inside subqueries is allowed. Name resolution precedence for CTE vs table: governed by `spark.sql.legacy.ctePrecedencePolicy` (`EXCEPTION` default in 3.x raises when ambiguous nesting, `CORRECTED`, `LEGACY`).
- **Recursive CTEs**: `WITH RECURSIVE` support is in newer Spark/Databricks releases (Spark 4.1 and DBR 17.x). In Spark 3.5/4.0 they are not supported; use iterative DataFrame loops or `GraphFrames`. Verify for your runtime.
- CTEs can wrap DML: `WITH x AS (...) INSERT INTO t SELECT * FROM x` (the `WITH` clause precedes the `INSERT`), and `MERGE`/`CREATE TABLE AS` on Databricks/Delta.

```python
# DataFrame equivalent: variables are the CTEs; reuse requires cache for multi-use
recent = orders.where("order_ts >= current_date() - INTERVAL 30 DAYS").cache()
by_cust = recent.groupBy("customer_id").agg(F.sum("amount").alias("rev"))
```

### When to materialise

| Situation | Choice |
|-----------|--------|
| Referenced once | Plain CTE (inlined, best optimisation) |
| Referenced multiple times, expensive | `CREATE TEMP VIEW` + `CACHE TABLE`, or write an intermediate Delta table, or a checkpoint |
| Non-deterministic logic referenced multiple times | Materialise (otherwise results may differ per reference) |
| Needs to survive across notebooks/tasks | Table (Delta) |
| Readability only | CTE |

`CACHE TABLE name AS SELECT ...` is **eager** by default (materialises immediately); `CACHE LAZY TABLE` defers. `UNCACHE TABLE`, `CLEAR CACHE`. On Databricks, the disk cache (formerly Delta cache) is separate and automatic for Parquet/Delta reads on supported instance types.

---

## 10. Catalog and metastore

### Layers

```
Catalog API (spark.catalog / SQL)   <- name resolution: [catalog.][schema.]object
        |
CatalogManager -> CatalogPlugin (DataSourceV2 Catalog API) ----+--> session catalog (spark_catalog)
        |                                                       +--> Unity Catalog (Databricks)
        |                                                       +--> Iceberg / other V2 catalogs
SessionCatalog -> ExternalCatalog (in-memory | Hive metastore)
        |
Metadata: databases/schemas, tables, views, functions, partitions, statistics
Data: files in warehouse dir / external locations
```

| Concept | Open-source Spark | Databricks |
|---------|-------------------|------------|
| Catalog implementation | `spark.sql.catalogImplementation` = `in-memory` (default) or `hive` | Unity Catalog (metastore per region, account-level) or legacy workspace `hive_metastore` |
| Namespace | `database.table` (2 levels) in session catalog; extra V2 catalogs add a level | `catalog.schema.table` (3 levels) |
| Default warehouse dir | `spark.sql.warehouse.dir` (default `spark-warehouse` under CWD) | UC managed storage (metastore/catalog/schema level) |
| Hive metastore | Remote Thrift service `hive.metastore.uris`, or embedded Derby (single user; not for production) | External HMS or Glue possible for legacy; UC recommended |
| Permissions | None (or Ranger/Sentry externally) | UC privileges (`USE CATALOG`, `USE SCHEMA`, `SELECT`, `MODIFY`, `CREATE TABLE` ...) |

### Object model

- **Catalog**: top-level container (UC). **Database = schema**: `CREATE DATABASE` and `CREATE SCHEMA` are synonyms in Spark.
- **Table**: metadata + data location + format + schema (+ partitioning, properties). Either managed or external; Delta, Parquet, ORC, CSV, JSON, Avro, Hive SerDe formats, Iceberg etc.
- **View**: a stored query (`CREATE VIEW`), persistent; **temporary view** is session-scoped; **global temp view** in `global_temp`.
- **Function**: built-in, temporary (session), or persistent (Hive/UC).
- Unity Catalog adds **volumes** (non-tabular files), **models**, **connections/foreign catalogs** (federation), **shares**, **materialized views**/**streaming tables** (Databricks SQL).

### SQL commands

```sql
CREATE CATALOG IF NOT EXISTS dev;
CREATE SCHEMA IF NOT EXISTS dev.sales COMMENT 'sales data' ;
USE CATALOG dev; USE SCHEMA sales;                -- or USE dev.sales
SHOW CATALOGS; SHOW SCHEMAS IN dev; SHOW TABLES IN dev.sales; SHOW VIEWS;
DESCRIBE TABLE EXTENDED dev.sales.orders;          -- schema + Location, Provider, Type (MANAGED/EXTERNAL), Table Properties
DESCRIBE DETAIL dev.sales.orders;                  -- Delta: format, location, numFiles, sizeInBytes, partitionColumns
SHOW CREATE TABLE dev.sales.orders;
SHOW PARTITIONS dev.sales.orders;                  -- Hive-style; (Delta: derived from files)
ALTER TABLE dev.sales.orders ADD COLUMNS (channel STRING);
ALTER TABLE dev.sales.orders SET TBLPROPERTIES ('quality' = 'silver');
ANALYZE TABLE dev.sales.orders COMPUTE STATISTICS;                    -- table-level
ANALYZE TABLE dev.sales.orders COMPUTE STATISTICS FOR COLUMNS a, b;   -- column stats (CBO)
REFRESH TABLE dev.sales.orders;                                       -- invalidate cached file listing/metadata
MSCK REPAIR TABLE dev.sales.raw_events;                               -- discover partitions on external Hive-style tables
CREATE VIEW dev.sales.v_recent AS SELECT * FROM dev.sales.orders WHERE order_ts > current_date() - 7;
DROP TABLE IF EXISTS dev.sales.tmp;   COMMENT ON TABLE dev.sales.orders IS 'Order facts';
```

### Python catalog API

```python
spark.catalog.currentCatalog(); spark.catalog.currentDatabase()      # 3.4+: catalog-aware
spark.catalog.listCatalogs(); spark.catalog.listDatabases(); spark.catalog.listTables("sales")
spark.catalog.listColumns("orders", "sales")
spark.catalog.tableExists("dev.sales.orders")            # 3.3+
spark.catalog.refreshTable("dev.sales.orders")
spark.catalog.cacheTable("dev.sales.orders"); spark.catalog.isCached("dev.sales.orders"); spark.catalog.clearCache()
spark.catalog.setCurrentCatalog("dev")
```

### Statistics and the CBO

Cost-based optimisation (`spark.sql.cbo.enabled`, default false in OSS; **Databricks enables CBO behaviour and auto-collects stats** for Delta tables with predictive optimisation / file-level stats) uses `ANALYZE TABLE` stats (row count, size, column NDV, min/max, null count, histograms with `spark.sql.statistics.histogram.enabled`). Without stats, join strategy relies on file sizes (`sizeInBytes`), which is why a filtered large table is often *not* broadcast statically (AQE fixes this at runtime). Predictive Optimization on UC managed tables runs `OPTIMIZE`, `VACUUM`, and `ANALYZE` automatically.

### Hive metastore compatibility notes

- Setting `spark.sql.hive.metastore.version` and `spark.sql.hive.metastore.jars` selects the client; keep in sync with the metastore service.
- Partition metadata in HMS scales poorly beyond hundreds of thousands of partitions (listing, `MSCK`); `spark.sql.hive.manageFilesourcePartitions` (true) stores partition info in the metastore for datasource tables for pruning; Delta/Iceberg avoid this by tracking files in their own logs/manifests.
- Table caching (`CACHE TABLE`) and metadata caching (`spark.sql.filesourceTableRelationCacheSize` 1000) mean external writers' changes may not be visible until `REFRESH TABLE`.
- Case: Hive metastore stores identifiers lower-case; `spark.sql.caseSensitive` affects resolution not storage.

---

## 11. Managed vs external tables

| Aspect | Managed | External |
|--------|---------|----------|
| Data location | Chosen by the catalog (warehouse dir / UC managed storage) | User-specified `LOCATION` |
| `DROP TABLE` | Deletes metadata **and data** (UC managed: data retained for a recovery window, 7 days `UNDROP`; then purged) | Deletes metadata only; data untouched |
| Lifecycle ownership | Catalog owns files; do not write into them directly | Data lives independently; shared with other systems |
| Typical use | Curated lakehouse tables (Databricks recommends UC managed tables; get predictive optimisation, auto-maintenance) | Raw landing zones, data shared with other engines, legacy paths |
| UC requirements | Managed storage location on metastore/catalog/schema | An **external location** (credential + path) and `CREATE EXTERNAL TABLE` privilege; path must not overlap another table's/volume's |
| Access control | UC privileges on table; storage access hidden from users | UC privileges on table; storage credential governs the path |

```sql
-- Managed (Delta by default on Databricks; USING DELTA is explicit elsewhere)
CREATE TABLE main.sales.orders (id BIGINT, customer_id BIGINT, amount DECIMAL(18,2), dt DATE) USING DELTA;

-- External
CREATE TABLE main.sales.orders_ext (id BIGINT, dt DATE)
USING DELTA LOCATION 'abfss://lake@acct.dfs.core.windows.net/sales/orders';

-- Register existing files without copying
CREATE TABLE main.raw.events USING PARQUET LOCATION 's3://bucket/events/';          -- external because LOCATION given
-- CTAS and DataFrame writes
CREATE TABLE main.gold.daily AS SELECT dt, SUM(amount) rev FROM main.sales.orders GROUP BY dt;
```

```python
df.write.saveAsTable("main.sales.orders")                                  # managed
df.write.option("path", "s3://b/orders").saveAsTable("main.sales.orders_x")   # external (path option)
```

### Rules of thumb and gotchas

- **Providing `LOCATION` (or `path`) is what makes a table external** in Spark/Hive semantics, regardless of whether you typed `EXTERNAL`.
- `DROP TABLE` on an external table leaves orphan files; on managed it removes data: in non-UC Hive metastore this is immediate and irreversible (Delta time travel dies with the files).
- `ALTER TABLE ... RENAME` on managed tables renames the directory in some HMS setups (not for UC managed tables on cloud storage: location stays stable by table id).
- Converting: UC allows `ALTER TABLE ... SET MANAGED`/`CONVERT TO EXTERNAL` on newer releases; otherwise recreate via CTAS or `DEEP CLONE`. Verify support for your runtime.
- **Do not point two table definitions at the same path** (UC forbids overlap); concurrent writers through different catalogs break transaction guarantees.
- Legacy DBFS root/`/mnt` mounts are deprecated for UC; use external locations and volumes.
- Managed table location in the legacy metastore: `spark.sql.warehouse.dir`/`<db>.db/<table>`; with a default CWD-relative warehouse dir on local runs you may create `spark-warehouse` and `metastore_db` folders in the working directory unexpectedly.
- `CREATE TABLE ... LIKE`, `CLONE` (Delta): shallow clone shares data files (metadata-only), deep clone copies.

---

## 12. Partitioned tables in SQL

Partitioning splits table data into directories by column values (`dt=2025-01-31/`), so queries filtering on partition columns skip whole directories (**partition pruning**).

```sql
CREATE TABLE main.sales.events (
  id BIGINT, user_id BIGINT, payload STRING, event_ts TIMESTAMP, dt DATE
) USING DELTA
PARTITIONED BY (dt);

-- Hive-format (non-Delta) alternative
CREATE TABLE events_parquet (id BIGINT, payload STRING) PARTITIONED BY (dt DATE) STORED AS PARQUET;

-- Writes
INSERT INTO main.sales.events PARTITION (dt = '2025-01-31') SELECT id, user_id, payload, event_ts FROM staging;   -- static partition
INSERT INTO main.sales.events SELECT id, user_id, payload, event_ts, dt FROM staging;                           -- dynamic: last cols = partition cols
INSERT OVERWRITE TABLE events_parquet PARTITION (dt) SELECT * FROM staging;    -- overwrite semantic: see below
-- Delta: atomic selective overwrite
INSERT INTO main.sales.events REPLACE WHERE dt = '2025-01-31' SELECT ... ;
-- Partition maintenance (Hive-style tables)
ALTER TABLE events_parquet ADD IF NOT EXISTS PARTITION (dt = '2025-02-01') LOCATION 's3://b/events/dt=2025-02-01';
ALTER TABLE events_parquet DROP IF EXISTS PARTITION (dt < '2024-01-01');
MSCK REPAIR TABLE events_parquet;                  -- or ALTER TABLE ... RECOVER PARTITIONS
SHOW PARTITIONS events_parquet;
```

### Pruning and verification

```sql
EXPLAIN FORMATTED SELECT count(*) FROM main.sales.events WHERE dt = '2025-01-31';
-- FileScan ... PartitionFilters: [isnotnull(dt#5), (dt#5 = 2025-01-31)]    <- pruned at planning
```

- Pruning works only when the predicate is on the **partition column itself** with a pushdown-friendly expression. Wrapping it in a function (`WHERE date_format(dt, 'yyyy-MM') = '2025-01'`, `WHERE year(dt) = 2025`) generally prevents pruning on non-Delta tables (Delta/Databricks can derive some via generated columns). Cast mismatches (`dt` string vs date literal) may disable pruning.
- Join-based pruning uses **dynamic partition pruning** (DPP; `spark.sql.optimizer.dynamicPartitionPruning.enabled` true): a selective dimension filter prunes fact table partitions at runtime (Module 05).
- Static vs dynamic insert: dynamic partition insert into Hive-format tables requires `hive.exec.dynamic.partition.mode=nonstrict` only in the Hive-compat path; Spark datasource tables allow it by default. `INSERT OVERWRITE` on a partitioned datasource table overwrites **all** partitions unless `spark.sql.sources.partitionOverwriteMode=dynamic` (or a static partition spec).

### Choosing partition columns

| Guideline | Why |
|-----------|-----|
| Low-to-moderate cardinality (hundreds to low thousands of values) | Each partition = directory + at least one file; high cardinality creates small files and listing/metastore pressure |
| Partitions should hold >= ~1 GB of data (Databricks guidance for Delta) | Avoid small files |
| Filter columns used by most queries, typically a date | Pruning benefits |
| Avoid partitioning on `user_id`, timestamps with seconds, etc. | Millions of tiny partitions |
| Prefer Liquid Clustering (Delta, Module 06) or Z-ORDER for medium/high-cardinality filter columns, or for tables < 1 TB | Flexible layout, no directory explosion |

Partition columns are stored in the directory path (and **are not in the data files** for Hive-style Parquet tables). They are always the *last* columns in a table's schema when created via CTAS/hive-style DDL, which matters for positional inserts.

### Bucketing (Hive-style; non-Delta)

```sql
CREATE TABLE b (id BIGINT, v STRING) USING PARQUET CLUSTERED BY (id) INTO 64 BUCKETS;
```

Bucketed tables can skip the shuffle for joins/aggregations when both sides share bucket spec (`spark.sql.sources.bucketing.enabled` true). Delta does not support Hive-style bucketing; use clustering/partitioning/AQE instead.

### Partition discovery on file-based tables

- A path-based read (`spark.read.parquet("/data/events")`) auto-discovers `key=value` directories and infers types (`spark.sql.sources.partitionColumnTypeInference.enabled` true; set false to keep strings, preserving values like `007`).
- Metastore-backed external tables need partitions registered (`MSCK REPAIR`/`ADD PARTITION`) unless partition metadata management is off. Delta tables don't need this: partition values are in the log.
- Partition value type changes (e.g. `dt` inferred as date in one run, string in another) produce schema conflicts.

---

## 13. SQL query execution plan

### The EXPLAIN family

```sql
EXPLAIN SELECT ...;                      -- physical plan only
EXPLAIN EXTENDED SELECT ...;             -- parsed, analyzed, optimized logical + physical
EXPLAIN FORMATTED SELECT ...;            -- physical plan outline + per-node details (readable; best default)
EXPLAIN COST SELECT ...;                 -- logical plan with statistics (sizeInBytes, rowCount) -- needs stats for accuracy
EXPLAIN CODEGEN SELECT ...;              -- generated Java for whole-stage codegen subtrees
```

```python
df.explain()                        # physical
df.explain(True)                    # extended (== mode="extended")
df.explain("formatted")             # also "cost", "codegen", "simple"
# Scala: df.queryExecution.debug.codegen()   (PySpark: df.explain("codegen"))
```

### Reading a plan

```sql
EXPLAIN FORMATTED
SELECT c.segment, SUM(o.amount) AS rev
FROM orders o JOIN customers c ON o.customer_id = c.id
WHERE o.dt >= '2025-01-01' AND c.country = 'US'
GROUP BY c.segment;
```

```
== Physical Plan ==
AdaptiveSparkPlan (14)
+- HashAggregate (13)
   +- Exchange (12)                                         shuffle for GROUP BY
      +- HashAggregate (11)                                 partial aggregation
         +- Project (10)
            +- BroadcastHashJoin Inner BuildRight (9)       join strategy
               :- Filter (3)
               :  +- Scan parquet main.sales.orders (2)     <- fact scan
               +- BroadcastExchange (8)                     <- build side broadcast
                  +- Filter (7)
                     +- Scan parquet main.sales.customers (6)

(2) Scan parquet main.sales.orders
Output [3]: [customer_id, amount, dt]                       <- ReadSchema pruning (3 of N columns)
Batched: true                                               <- vectorised reader
Location: PreparedDeltaFileIndex [... 12 paths]
PartitionFilters: [isnotnull(dt), (dt >= 2025-01-01)]       <- partition pruning
PushedFilters: [IsNotNull(customer_id)]                     <- data-source level
```

Read order: bottom-up (leaves are scans). Key things to check:

| Node/attribute | Meaning / what to look for |
|----------------|----------------------------|
| `Scan ...` `PartitionFilters` | Partition pruning applied? (empty = full scan) |
| `PushedFilters` | Predicates handed to the Parquet/ORC/JDBC reader (row-group skipping) |
| `ReadSchema` / `Output` | Column pruning; nested field pruning shows struct subfields |
| `DataFilters` | Filters evaluated on the scanned data (some pushed, some residual) |
| `Exchange hashpartitioning/rangepartitioning/SinglePartition/RoundRobin` | Shuffle boundaries (cost!) |
| `BroadcastExchange` | Broadcast join build side |
| `SortMergeJoin` / `ShuffledHashJoin` / `BroadcastHashJoin` / `BroadcastNestedLoopJoin` / `CartesianProduct` | Join strategy; the last two are red flags on large inputs |
| `HashAggregate` / `ObjectHashAggregate` / `SortAggregate` | Aggregation kind; `partial_` prefix for map-side |
| `Sort` (+ `Exchange`) before `Window`/SMJ | Cost of ordering |
| `*(n)` prefix in non-formatted `explain()` | Whole-stage codegen stage id; operators without `*` are not fused (e.g. after Python UDF, `Generate` in some cases, Exchange boundaries) |
| `isFinalPlan=false` | AQE plan before runtime re-optimisation: `explain` before execution shows the initial plan only; the final plan is visible in the SQL tab after the query runs or via `explain` post-execution (`isFinalPlan=true`) |
| `Photon*` nodes | Photon-executed operators (Databricks); gaps indicate fallbacks |
| `CustomShuffleReader`/`AQEShuffleRead` | AQE coalesced/skew-split/local reads |
| `DynamicPruningExpression` / `SubqueryBroadcast` | DPP in action |
| `ReusedExchange` | Subplan sharing |

### EXPLAIN COST

```
== Optimized Logical Plan ==
Aggregate [segment], [segment, sum(amount) AS rev], Statistics(sizeInBytes=1.2 KiB, rowCount=40)
+- Join Inner, (customer_id = id), Statistics(sizeInBytes=3.1 GiB, rowCount=9.6E+7)
   :- Filter ..., Statistics(sizeInBytes=12.4 GiB, rowCount=3.2E+8)
```

Without `ANALYZE TABLE`, only `sizeInBytes` (from file listing) exists; `rowCount` absent means CBO cannot reorder joins well. Compare estimated vs actual rows in the SQL tab to spot bad estimates.

### EXPLAIN CODEGEN

```
Found 2 WholeStageCodegen subtrees.
== Subtree 1 / 2 (maxMethodCodeSize:223; maxConstantPoolSize:...) ==
*(1) HashAggregate(keys=[k#1], functions=[partial_sum(v#2)])
+- *(1) Project ...
Generated code:
/* 001 */ public Object generate(Object[] references) { return new GeneratedIteratorForCodegenStage1(references); }
...
```

Use it to confirm fusion and look for `maxMethodCodeSize` > 8000 bytes: HotSpot will not JIT-compile methods larger than 8000 bytecodes (`-XX:-DontCompileHugeMethods`), and Spark falls back to non-codegen if the generated method exceeds `spark.sql.codegen.hugeMethodLimit` (65535). Wide projections (hundreds of columns) cause this; `spark.sql.codegen.maxFields` (100) disables codegen for wider schemas.

### Practical diagnostics loop

1. `EXPLAIN FORMATTED`: confirm pruning, pushdown, join type, number of Exchanges.
2. Run; open **SQL tab**, check final AQE plan and metrics (rows, spill, time).
3. If estimates wrong: `ANALYZE TABLE ... COMPUTE STATISTICS FOR COLUMNS`, hints, or rewrite.
4. Compare plans before/after changes: store `explain("formatted")` text in tests for critical queries (plan regression tests).

```python
plan = df._jdf.queryExecution().executedPlan().toString()    # classic compute only; fragile
assert "BroadcastHashJoin" in plan
```

---

## 14. Broadcast joins in SQL

### Automatic

```
spark.sql.autoBroadcastJoinThreshold   default 10485760 (10 MB); -1 disables
spark.sql.broadcastTimeout             default 300 (seconds)
spark.sql.adaptive.autoBroadcastJoinThreshold   (AQE runtime threshold; defaults to the static one when unset)
```

Automatic broadcasting depends on **estimated size**: from file sizes (after column pruning and partition pruning, but filter selectivity is not reflected without CBO stats) or from exact runtime statistics when AQE has materialised the query stage (so a join with a heavily filtered 5 GB table can be converted to a broadcast join *at runtime* if the filtered output is under the threshold).

### Hints

```sql
SELECT /*+ BROADCAST(c) */ o.*, c.segment FROM orders o JOIN customers c ON o.customer_id = c.id;
-- aliases: BROADCASTJOIN(c), MAPJOIN(c)
SELECT /*+ MERGE(a, b) */ ...            -- sort-merge (aliases SHUFFLE_MERGE, MERGEJOIN)
SELECT /*+ SHUFFLE_HASH(b) */ ...        -- shuffled hash join, build side b
SELECT /*+ SHUFFLE_REPLICATE_NL(b) */ ...-- cartesian-ish nested loop
SELECT /*+ COALESCE(3) */, /*+ REPARTITION(200) */, /*+ REPARTITION_BY_RANGE(8, c) */, /*+ REBALANCE */   -- partitioning hints
```

```python
orders.join(F.broadcast(customers), orders.customer_id == customers.id)
orders.join(customers.hint("broadcast"), ...)
orders.hint("merge").join(customers, ...)
```

- Hint priority: `BROADCAST` > `MERGE` > `SHUFFLE_HASH` > `SHUFFLE_REPLICATE_NL`. Conflicting hints on both sides: the higher priority wins, with a log warning; for the same priority on both sides Spark chooses the build side by size.
- A `BROADCAST` hint is **honoured regardless of the size threshold** (but cannot broadcast the preserved side of an outer join: for `LEFT JOIN` only the right side is broadcastable; a hint on the left is ignored) and subject to hard limits.
- Hints on a table inside a view/CTE refer to the alias visible at that query block; hints on a subquery alias apply to the subquery result.

### Eligibility matrix

| Join type | Broadcast left (build left)? | Broadcast right? |
|-----------|-----------------------------|------------------|
| Inner | yes | yes |
| Left outer / left semi / left anti | no | yes |
| Right outer | yes | no |
| Full outer | no | no (needs SMJ/SHJ; BNLJ for non-equi) |
| Non-equi (inequality) inner | BroadcastNestedLoopJoin possible | same |

### Limits and failure modes

- Hard limit: broadcast relation must be < **8 GB** and < ~512 million rows (`spark.sql.autoBroadcastJoinThreshold` is a planning heuristic; the actual hard cap triggers `Cannot broadcast the table that is larger than 8GB`).
- **Driver memory**: the build side is collected to the driver, built into a `HashedRelation`, then broadcast; size in memory can be several times the on-disk size (Parquet compressed 10 MB may be 100+ MB in memory). Large broadcasts cause driver OOM and executor memory pressure (each executor holds a copy; `TorrentBroadcast` chunks it, `spark.broadcast.blockSize` 4m, compress `spark.broadcast.compress` true).
- `spark.sql.broadcastTimeout` (300 s) triggers `SparkTimeoutException: Could not execute broadcast in 300 secs` when the build-side query is slow (e.g. complex subplan, driver GC, slow source). Increase timeout or reduce build side or materialise it first.
- Broadcasting the wrong side: if stats are missing the optimizer may broadcast a side that is "small" per file size but explodes after decompression (highly compressed Parquet). Use column pruning (`select` needed columns first).
- **Static size misestimation**: a small file-size estimate on a table that is large after decompression leads to unexpected broadcast OOM; inversely, a large raw table filtered to a few rows is not statically broadcast: AQE/hints fix it.
- Re-use: broadcast exchanges are reused within a query (`ReusedExchange`) if the same subplan appears multiple times.
- Streaming: stream-static joins can broadcast the static side; the static side is re-read per micro-batch unless it is a Delta table with changing versions (check semantics).
- Photon/Databricks: same planning rules; Photon implements `PhotonBroadcastHashJoin`.

### Verifying

```sql
EXPLAIN FORMATTED SELECT /*+ BROADCAST(c) */ ...;
-- look for: BroadcastHashJoin ... BuildRight + BroadcastExchange HashedRelationBroadcastMode
```

SQL tab: `BroadcastExchange` node metrics `data size`, `time to build`, `time to broadcast`, `time to collect`; failures typically appear there.

### Broadcast variables vs broadcast joins

Broadcast **variables** (`sc.broadcast`) are RDD-level read-only shared data used inside Python/Scala closures. Broadcast **joins** are an operator-level strategy using the same transport. For UDF lookups, prefer a broadcast join; use a broadcast variable only inside `mapPartitions`/pandas UDFs where a join cannot express the logic.

---

# Deep-dive Q&A

**Q1 (Intermediate). What is the difference between `SQLContext`, `HiveContext` and `SparkSession`, and does `enableHiveSupport()` still matter?**

`SQLContext` was the Spark 1.x SQL entry point; `HiveContext` extended it with HiveQL, Hive UDFs, and a persistent metastore. Since 2.0 `SparkSession` wraps both. `enableHiveSupport()` switches `spark.sql.catalogImplementation` to `hive` (static: must be set before the session starts), enabling the persistent Hive metastore, Hive SerDes and `CREATE TABLE ... STORED AS`. Without it, tables you create live in an in-memory catalog and vanish at session end. On Databricks the session is Hive/UC-capable out of the box.

**Q2 (Intermediate). `row_number` vs `rank` vs `dense_rank` for salaries [100,100,90]. And what changes if there is no tie-breaker in `ORDER BY`?**

`row_number`: 1,2,3; `rank`: 1,1,3; `dense_rank`: 1,1,2. With ties and `row_number`, which tied row gets 1 vs 2 is non-deterministic (depends on sort stability and partition ordering) and can vary between runs and after re-partitioning, which makes dedup pipelines non-reproducible. Add a unique tiebreaker (`ORDER BY sal DESC, id`).

**Q3 (Advanced). A running total with `SUM(x) OVER (PARTITION BY k ORDER BY ts)` produces identical totals for some consecutive rows. Why?**

Default frame with ORDER BY is `RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW`, i.e. value-based: rows with the same `ts` are peers and each sees the sum including *all* peers. For per-row cumulative sums specify `ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW` and add a unique order key.

**Q4 (Advanced). `last_value(x) OVER (PARTITION BY k ORDER BY ts)` returns the current row's x, not the last in the partition. Fix?**

Same default frame issue: frame ends at CURRENT ROW (and peers). Use `ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING`, or compute `first_value` with the opposite sort order, or `max_by`/`last` aggregates in a group-by plus join.

**Q5 (Intermediate). Why is a Python UDF slow, and how do pandas UDFs help? When are they *not* faster?**

Python UDFs: JVM serialises every row (pickle), sends to the Python worker, runs the function per row, serialises the result back; per-row overhead dominates and no codegen/Photon can be used. Pandas UDFs: columnar Arrow batches (default 10000 rows) are transferred with near-zero-copy and the function operates on vectors (NumPy/pandas), amortising overhead and using vectorised kernels. They are not faster when the logic cannot be vectorised (row loops inside the UDF), batches are tiny, or a native Spark function exists (native always wins: no Python at all). Grouped-map/agg variants additionally load entire groups into memory.

**Q6 (Advanced). A scalar pandas UDF computing `(s - s.mean())/s.std()` gives different results when you change `maxRecordsPerBatch`. Why?**

The UDF sees *batches*, not groups or the whole column; statistics are computed per batch of <= 10000 rows (and batch boundaries depend on partitioning). For group-wise z-scores use `groupBy("k").applyInPandas(...)` or compute `avg`/`stddev` with window functions natively, which is both correct and faster.

**Q7 (Advanced). Explain how Spark executes `WHERE x NOT IN (SELECT y FROM t)` and the performance cliff.**

It rewrites to a null-aware left anti join: if `t.y` contains any NULL, the result is empty (for any x not matched) and NULL `x` rows are filtered. For a single-column case Spark can use `BroadcastHashJoin (LeftAnti, null-aware)` when the subquery is small enough. If it is large, or multi-column, null-awareness needs a `BroadcastNestedLoopJoin` (since you must check for existence of nulls and non-matches), i.e. O(n*m) and potentially OOM. Mitigate: `NOT EXISTS` with explicit `IS NOT NULL` filters (different semantics but linear), or a left-anti join after `WHERE y IS NOT NULL` when you accept ignoring nulls.

**Q8 (Intermediate). Is a CTE referenced twice executed twice?**

By default Spark inlines CTEs, so the work in the CTE appears in both places in the logical plan. Optimizer reuse (e.g. `ReusedExchange` for identical shuffles or subqueries) can avoid duplicated shuffles but scans and projections may still run twice, and the behaviour is not a guarantee. If a CTE is expensive or non-deterministic and used multiple times, materialise: `CREATE TEMP VIEW` + `CACHE TABLE`, write to a Delta table, or `df.cache()`/`checkpoint()`.

**Q9 (Intermediate). Managed vs external: what happens at `DROP TABLE`, and how can you accidentally make a table external?**

Managed: metadata and data are deleted (UC: recoverable via `UNDROP` for a retention window). External: only metadata removed. A table becomes external by specifying `LOCATION` (SQL) or the `path` option (DataFrame writer) even if you didn't write the keyword `EXTERNAL`. In Databricks UC the external path must fall within an external location you are authorised for.

**Q10 (Advanced). The query `WHERE year(dt) = 2025` on a partitioned table scans every partition while `WHERE dt >= '2025-01-01' AND dt < '2026-01-01'` prunes. Explain and fix.**

Partition pruning needs predicates the planner can evaluate against partition values directly; for datasource tables Spark can evaluate deterministic expressions over partition columns for pruning, but function wrapping combined with type conversions or non-Hive metastore listing paths often prevents it. The range predicate on the raw column is sargable. Make predicates sargable (compare the column to constants) or add a generated/derived partition column (`year`) that the query filters directly. On Delta with generated columns (`GENERATED ALWAYS AS (year(dt))`), filters on the source column also prune.

**Q11 (Advanced). `EXPLAIN FORMATTED` shows `isFinalPlan=false`. Is that the plan that will run?**

It is the *initial* plan before AQE re-optimisation; AQE re-plans after each shuffle stage materialises using runtime statistics (may convert SMJ to BHJ, coalesce partitions, split skewed partitions, drop empty relations). The actual final plan is visible in the SQL tab (or by calling `explain` after the action, which shows `isFinalPlan=true`). Don't conclude a query is doing sort-merge joins from pre-execution `explain` alone when AQE is on.

**Q12 (Advanced). When does Spark refuse to broadcast despite a `BROADCAST` hint, and what failure appears if it does broadcast something too big?**

It ignores the hint for the preserved side of outer joins (e.g. left side of LEFT JOIN) and for full outer joins; sides that can't be a build side fall back to another strategy. If a broadcast proceeds but the relation exceeds 8 GB / 512M rows you get `SparkException: Cannot broadcast the table that is larger than 8GB`; if collecting takes longer than `spark.sql.broadcastTimeout` you get a timeout; if the driver lacks memory you get driver OOM (`java.lang.OutOfMemoryError` in `BroadcastExchangeExec`). Fix by pruning columns, filtering earlier, raising driver memory, or removing the hint to let AQE choose.

**Q13 (Intermediate). Difference between `GROUPING SETS`, `ROLLUP`, `CUBE`; how to tell a subtotal NULL from a data NULL?**

`GROUPING SETS` enumerates exact groupings; `ROLLUP(a,b)` = (a,b),(a),() (hierarchical); `CUBE(a,b)` = all subsets (a,b),(a),(b),(). Use `grouping(col)` (1 if col is aggregated away in that row) or `grouping_id(...)` bitmask to distinguish real NULLs from subtotal NULLs. Cost: input is replicated once per grouping set via `Expand`.

**Q14 (Advanced). How do you implement a custom aggregation in PySpark if you need partial aggregation (map-side combine)?**

Pure-Python UDAFs don't exist; grouped-agg pandas UDFs ship all rows of a group (no partial aggregation). Options: express the aggregate as a composition of decomposable native aggregates (e.g. weighted average = sum(v*w)/sum(w); variance via sum, sum of squares, count), use sketches (`approx_count_distinct`, `percentile_approx`), implement a Scala `Aggregator` packaged as a JAR and register it (`functions.udaf`), or use `aggregate()` higher-order function over arrays where group sizes are bounded.

**Q15 (Intermediate). What does `spark.sql("DROP TABLE x")` vs `spark.sql("SELECT ...")` do with respect to laziness?**

Commands (DDL, DML such as INSERT, SET, USE, CACHE TABLE) execute eagerly at the `spark.sql()` call (`Command` logical nodes run immediately), returning a (usually empty) DataFrame. `SELECT` returns a lazy DataFrame; computation happens on an action. Therefore `spark.sql("INSERT ...")` does not need `.collect()`, and wrapping it in a lazily-executed function does not defer it.

**Q16 (Advanced). Why can `spark.sql("... WHERE id = " + user_input)` be dangerous and what's the correct approach?**

SQL injection: crafted input modifies the query (`1 OR 1=1`, `; DROP TABLE`) especially in notebooks/apps exposing parameters. Use parameter markers (`:name` with `args={}` in Spark 3.4+, positional `?` in 3.5+) which bind values as literals, and `IDENTIFIER(:tbl)` for object names, plus allow-listing identifiers. Parameterised queries also let Spark cache query plans better.

**Q17 (Advanced). An aggregate query with `COUNT(DISTINCT a)`, `COUNT(DISTINCT b)`, `SUM(c)` OOMs/spills badly though the data is modest. Why?**

Multiple distinct aggregates over different columns trigger the `RewriteDistinctAggregates` rule, using an `Expand` node that replicates each row once per distinct group (here 3 copies) and a two-phase aggregation: a large shuffle with 3x rows and a wide intermediate row. Options: `approx_count_distinct`, compute each distinct count in separate aggregations and join, or pre-deduplicate `(key, a)` pairs before counting.

**Q18 (Intermediate). Does `CREATE OR REPLACE TEMP VIEW v AS SELECT ...` execute the query? What if the underlying table changes after?**

No: only the query plan is stored. Every query on `v` re-runs against the *current* state of underlying tables (subject to metadata caching: file-based tables may need `REFRESH TABLE`). For a snapshot, create a table, `CACHE TABLE`, or use Delta time travel in the view definition.

**Q19 (Advanced). Describe what `ANALYZE TABLE ... COMPUTE STATISTICS FOR COLUMNS` buys you if AQE is already on.**

AQE fixes join strategy and partition counts at runtime but only after an Exchange materialises; it can't reorder joins or choose whether to push down a join *before* shuffles. Column stats (NDV, min/max, null counts, histograms) feed CBO: `CostBasedJoinReorder`, better selectivity estimates, build-side choice, and `EXPLAIN COST` accuracy. CBO needs `spark.sql.cbo.enabled=true` (and `spark.sql.cbo.joinReorder.enabled`) in OSS; Databricks collects Delta file-level stats and runs Predictive Optimization stats where enabled.

# Worked examples

## Example 1: Sessionisation + top-N + rolling metrics in one pass

Goal: from clickstream `events(user_id, ts, url, revenue)` compute sessions with a 30-minute inactivity gap, session revenue, and each user's top 3 sessions by revenue, with the user's 7-day rolling revenue.

```sql
WITH flagged AS (
  SELECT user_id, ts, url, revenue,
         CASE WHEN LAG(ts) OVER w IS NULL
                OR ts - LAG(ts) OVER w > INTERVAL 30 MINUTES THEN 1 ELSE 0 END AS new_session
  FROM events
  WINDOW w AS (PARTITION BY user_id ORDER BY ts)
),
sessioned AS (
  SELECT *, SUM(new_session) OVER (PARTITION BY user_id ORDER BY ts
                                   ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS session_id
  FROM flagged
),
sess AS (
  SELECT user_id, session_id, MIN(ts) AS start_ts, MAX(ts) AS end_ts,
         COUNT(*) AS hits, SUM(revenue) AS rev
  FROM sessioned GROUP BY user_id, session_id
),
ranked AS (
  SELECT *, row_number() OVER (PARTITION BY user_id ORDER BY rev DESC, start_ts) AS rn,
         SUM(rev) OVER (PARTITION BY user_id ORDER BY CAST(start_ts AS TIMESTAMP)
                        RANGE BETWEEN INTERVAL 7 DAYS PRECEDING AND CURRENT ROW) AS rev_7d
  FROM sess
)
SELECT * FROM ranked WHERE rn <= 3;
```

Under the hood: `flagged` and `sessioned` share the same (partition, order) spec, so Catalyst plans one `Exchange hashpartitioning(user_id)` + `Sort(user_id, ts)` for both window layers (the named window `w` documents intent; nested windows over different frames on the same spec are combined in `Window` operators). Then `GROUP BY` triggers a second shuffle on `(user_id, session_id)` (partial aggregation first, so the shuffle is small). The `ranked` CTE has two windows with different order keys (`rev DESC` vs `start_ts`), thus two separate Exchange/Sort pairs; and although both partition by `user_id`, the previous shuffle was on `(user_id, session_id)`, which does not satisfy the clustering required by `user_id` alone, so another Exchange is inserted. Optimisation: aggregate with `user_id` as the leading partition key by repartitioning once (`DISTRIBUTE BY user_id`/`repartition("user_id")`), or restructure to avoid two window specs. The `rn <= 3` filter benefits from `WindowGroupLimit` in 3.5+. Skew risk: a bot user with millions of events puts one user in one task; filter bots upstream or cap with a pre-aggregation.

## Example 2: Replacing a Python UDF with native SQL, then with a pandas UDF where needed

Task: normalise product codes `"  ab-12_X "` -> `"AB12X"`, extract category and compute a "fuzzy" score.

```python
# v1: row-at-a-time Python UDF (slow)
@udf("string")
def norm(s): return None if s is None else re.sub(r"[^A-Za-z0-9]", "", s).upper()

# v2: native (fast, Photon-compatible, pushdown-friendly where applicable)
df2 = df.withColumn("code", F.upper(F.regexp_replace(F.trim("raw"), r"[^A-Za-z0-9]", "")))

# v3: logic that has no native equivalent -> iterator pandas UDF (load heavy resource once per task)
from typing import Iterator
import pandas as pd

@pandas_udf("double")
def fuzzy(batches: Iterator[pd.Series]) -> Iterator[pd.Series]:
    from rapidfuzz import fuzz                           # imported on executor
    ref = "ACME WIDGET"
    for s in batches:
        yield s.map(lambda x: fuzz.ratio(x, ref) / 100.0 if x else None)

df3 = df2.withColumn("score", fuzzy("code"))
df3.explain()
```

Plan differences: v1 shows `BatchEvalPython [norm(raw)]` with `Exchange`-free but Python-bounded stage and no whole-stage codegen across the UDF; v2 collapses into the surrounding `WholeStageCodegen`/Photon stage; v3 shows `ArrowEvalPython [fuzzy(code)]`: columnar batches, one worker per task, the module imported once. Typical throughput on a 100M-row column: native >> pandas UDF (5-20x slower) > Python UDF (another 2-10x slower), though real ratios depend on logic; benchmark on your data. Memory: the Python worker is outside the JVM heap, so raise `spark.executor.memoryOverhead` (or `spark.executor.pyspark.memory`) if you see container kills.

## Example 3: Partitioned external-to-managed migration with verification

```sql
-- 1. Existing external Hive-style Parquet, partitioned by dt; register partitions
CREATE TABLE legacy.events (id BIGINT, user_id BIGINT, payload STRING, dt DATE)
USING PARQUET PARTITIONED BY (dt) LOCATION 's3://lake/events/';
MSCK REPAIR TABLE legacy.events;

-- 2. Create managed Delta target (clustered instead of high-file-count partitions)
CREATE TABLE main.sales.events
USING DELTA CLUSTER BY (dt, user_id)                      -- liquid clustering (DBR 13.3+/15.2+ GA; Module 06)
AS SELECT * FROM legacy.events;

-- 3. Verify counts and sums per partition; sample diff
SELECT dt, count(*) c, sum(id) s FROM legacy.events GROUP BY dt
EXCEPT ALL
SELECT dt, count(*), sum(id) FROM main.sales.events GROUP BY dt;       -- must be empty
-- 4. Plan check that pruning works on the target
EXPLAIN FORMATTED SELECT count(*) FROM main.sales.events WHERE dt = '2025-01-31' AND user_id = 7;
-- expect: file skipping via data skipping stats (Delta scan shows PushedFilters / "files pruned")
```

Under the hood: `MSCK REPAIR` lists the directory tree and registers each partition in the metastore (O(partitions) metastore calls; slow at 100k+ partitions). The CTAS reads with partition pruning disabled (full scan), writes Delta Parquet files and a transaction log; liquid clustering co-locates rows by `(dt, user_id)` for file skipping instead of directory pruning. `EXCEPT ALL` uses a multiset anti-join to validate. Cut over consumers, then retire the external table (`DROP TABLE` on external leaves the data for rollback).

# Cheat sheet

| Topic | Syntax / Config | Notes |
|-------|-----------------|-------|
| Run SQL | `spark.sql("...", args={...})` | Parameter markers 3.4+ (`:name`), positional `?` 3.5+ |
| Temp view | `df.createOrReplaceTempView("v")` | Session scope |
| Ranking | `row_number() / rank() / dense_rank() / ntile(n) OVER (...)` | Add tiebreakers |
| Offset | `lag(c, n, default) / lead(...)` | |
| Frames | `ROWS` physical, `RANGE` value-based | Default w/ ORDER BY = RANGE UNBOUNDED PRECEDING..CURRENT ROW |
| Top-N | `row_number() <= n` (WindowGroupLimit 3.5+), `QUALIFY` (Databricks) | |
| Agg | `approx_count_distinct`, `percentile_approx`, `max_by`, `collect_list` | `FILTER (WHERE ...)` clause |
| Subtotals | `GROUPING SETS`, `ROLLUP`, `CUBE`, `grouping_id` | Expand cost |
| Python UDF | `@udf("type")` | Slowest; no Photon |
| Pandas UDF | `@pandas_udf("type")`, `applyInPandas`, `mapInPandas` | `spark.sql.execution.arrow.maxRecordsPerBatch`=10000 |
| Scala UDAF | `Aggregator[IN, BUF, OUT]` + `functions.udaf` | `UserDefinedAggregateFunction` deprecated |
| SQL UDF | `CREATE FUNCTION f(...) RETURNS t RETURN expr` | Inlined |
| Subquery rewrite | IN/EXISTS -> semi; NOT EXISTS -> anti; NOT IN -> null-aware anti | |
| CTE | `WITH x AS (...)` | Inlined by default; not materialised |
| Cache | `CACHE [LAZY] TABLE t`, `UNCACHE TABLE`, `CLEAR CACHE` | Eager by default |
| Catalog | `USE CATALOG`, `SHOW`, `DESCRIBE EXTENDED`, `REFRESH TABLE`, `ANALYZE TABLE` | UC 3-level names |
| Table type | `LOCATION` => external | `DROP` external keeps data |
| Partition | `PARTITIONED BY`, `INSERT ... PARTITION`, `MSCK REPAIR TABLE` | `partitionOverwriteMode=dynamic` |
| Explain | `EXPLAIN [EXTENDED|FORMATTED|COST|CODEGEN]` | `df.explain("formatted")` |
| Broadcast | `/*+ BROADCAST(t) */`, `F.broadcast(df)` | `spark.sql.autoBroadcastJoinThreshold`=10MB, `spark.sql.broadcastTimeout`=300s |
| Join hints | `MERGE`, `SHUFFLE_HASH`, `SHUFFLE_REPLICATE_NL` | Priority: BROADCAST > MERGE > SHUFFLE_HASH > SHUFFLE_REPLICATE_NL |
| AQE | `spark.sql.adaptive.enabled` (true), `.coalescePartitions.enabled`, `.skewJoin.enabled` | |
| CBO | `spark.sql.cbo.enabled`, `ANALYZE TABLE ... FOR COLUMNS` | Off by default in OSS |
| ANSI | `spark.sql.ansi.enabled` | Default true in 4.0; use `try_*` |
| Catalog impl | `spark.sql.catalogImplementation` | static: `in-memory` / `hive` |
| Window buffer | `spark.sql.windowExec.buffer.in.memory.threshold` | 4096 rows |

# Quiz

**1.** Salaries are 100, 100, 90 ordered descending. `dense_rank()` yields:
A. 1,2,3  B. 1,1,3  C. 1,1,2  D. 1,2,2

**2.** `SUM(x) OVER (PARTITION BY k ORDER BY ts)` has which default frame?
A. ROWS UNBOUNDED PRECEDING..CURRENT ROW  B. RANGE UNBOUNDED PRECEDING..CURRENT ROW  C. Entire partition  D. ROWS 1 PRECEDING..1 FOLLOWING

**3.** Which UDF type generally performs best when no native function exists and the logic is vectorisable?
A. Python row UDF  B. Pandas (Arrow) UDF  C. RDD map  D. collect() then loop

**4.** A table created with `CREATE TABLE t (...) USING DELTA LOCATION 's3://b/t'` is:
A. Managed  B. External  C. A temp view  D. Invalid

**5.** A CTE referenced twice in a query is, by default:
A. Always materialised once  B. Inlined at each reference  C. Cached automatically  D. A syntax error

**6.** `NOT IN (SELECT y FROM t)` returns no rows when:
A. `t` is empty  B. `y` contains a NULL  C. `y` has duplicates  D. `t` is partitioned

**7.** Which hint has the highest priority?
A. MERGE  B. SHUFFLE_HASH  C. BROADCAST  D. SHUFFLE_REPLICATE_NL

**8.** `EXPLAIN FORMATTED` before running shows `isFinalPlan=false`. This means:
A. The query is invalid  B. AQE may still re-optimise at runtime  C. Codegen is off  D. Photon is off

**9.** Which is the current (non-deprecated) way to write a typed custom aggregate in Scala?
A. `UserDefinedAggregateFunction`  B. `Aggregator` + `functions.udaf`  C. RDD `reduce`  D. `Dataset.map`

**10.** Why can `WHERE year(dt) = 2025` fail to prune partitions while `dt >= '2025-01-01' AND dt < '2026-01-01'` prunes?
A. Functions are not allowed in WHERE  B. The range predicate is directly comparable with the partition column  C. year() is non-deterministic  D. Pruning only works for strings

## Answers

<details>
<summary>Show answers</summary>

1. **C**. dense_rank gives tied rows the same rank with no gaps: 1,1,2.
2. **B**. With ORDER BY and no frame the default is RANGE UNBOUNDED PRECEDING to CURRENT ROW (peers included).
3. **B**. Arrow batches amortise serialisation; others are row-wise or driver-bound.
4. **B**. Providing LOCATION makes it external.
5. **B**. CTEs are inlined; reuse is not guaranteed unless materialised.
6. **B**. Any NULL in the subquery makes NOT IN unknown for non-matching rows.
7. **C**. Priority is BROADCAST > MERGE > SHUFFLE_HASH > SHUFFLE_REPLICATE_NL.
8. **B**. The AQE plan can change after shuffle stages materialise.
9. **B**. The old UDAF class is deprecated since 3.0.
10. **B**. A direct column comparison against constants is sargable for pruning; wrapping the column in a function often is not (on non-Delta tables).

</details>

# Scenario-based problems

## Scenario 1 (coding): Top-3 products per category on 4 billion rows is slow and skewed

**Situation.** `sales(product_id, category, ts, amount)` has 4B rows (1.5 TB Delta). Query: top 3 products by revenue per category per month. The job runs 90 minutes; one task in the final window stage runs 70 minutes and spills 200 GB. Category `Other` holds 40 % of rows.

Starter code:

```sql
SELECT * FROM (
  SELECT category, date_trunc('month', ts) AS month, product_id, SUM(amount) AS rev,
         row_number() OVER (PARTITION BY category ORDER BY SUM(amount) DESC) AS rn
  FROM sales
  GROUP BY category, date_trunc('month', ts), product_id
) WHERE rn <= 3;
```

**Task.** Find the bug and the skew problem; rewrite so the window runs on pre-aggregated data partitioned correctly.

<details>
<summary>Solution</summary>

**Bugs/issues.**
1. The window is `PARTITION BY category` only: ranks across *all months* mixed together, so it is logically wrong for "per category per month". It must partition by `(category, month)`.
2. Partitioning by `category` alone concentrates 40 % of aggregated rows into one task for `Other`, and a window buffers the whole partition (spill).
3. The window runs after `GROUP BY`, so it sees the aggregated rows (~products x categories x months), not 4B rows: the heavy part is actually the aggregation shuffle, which is skew-prone on `category` keys only if grouped solely by it. Here keys include `product_id`, so the aggregation is fine.

**Rewrite.**

```sql
WITH monthly AS (
  SELECT category, date_trunc('month', ts) AS month, product_id, SUM(amount) AS rev
  FROM sales
  WHERE ts >= '2024-01-01'
  GROUP BY category, date_trunc('month', ts), product_id
)
SELECT category, month, product_id, rev
FROM (
  SELECT *, row_number() OVER (PARTITION BY category, month ORDER BY rev DESC, product_id) AS rn
  FROM monthly
)
WHERE rn <= 3;
```

```python
from pyspark.sql import Window, functions as F
monthly = (spark.table("sales")
           .groupBy("category", F.date_trunc("month", "ts").alias("month"), "product_id")
           .agg(F.sum("amount").alias("rev")))
w = Window.partitionBy("category", "month").orderBy(F.desc("rev"), "product_id")
top3 = monthly.withColumn("rn", F.row_number().over(w)).filter("rn <= 3").drop("rn")
```

Why it works: the aggregated `monthly` set is small (products x categories x months, e.g. tens of millions); partition by `(category, month)` multiplies partition keys by the number of months (many small independent tasks, no 70-minute straggler); the `rn <= 3` filter lets 3.5+ apply `WindowGroupLimit` to cut data before the sort. Add `product_id` to the order for determinism. Verify with `EXPLAIN FORMATTED`: `Window [row_number()...]` with `WindowGroupLimit` below it, and a single Exchange on `(category, month)`.

</details>

## Scenario 2 (coding): Replace a slow Python UDF pipeline

**Situation.** A nightly job on 2 billion log lines uses three Python UDFs: parse `"key=value;key2=value2"` into a map, extract the IPv4 address with a regex, and bucket HTTP latency. It takes 3 hours; CPU on workers is dominated by Python; Photon shows fallbacks. Constraints: no new libraries; same output.

Starter code:

```python
import re
from pyspark.sql.functions import udf

@udf("map<string,string>")
def parse_kv(s):
    return dict(p.split("=", 1) for p in s.split(";") if "=" in p) if s else None

@udf("string")
def first_ip(s):
    m = re.search(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", s or "")
    return m.group(0) if m else None

@udf("string")
def bucket(ms):
    if ms is None: return None
    return "fast" if ms < 100 else "ok" if ms < 500 else "slow"

out = (logs.withColumn("kv", parse_kv("line"))
           .withColumn("ip", first_ip("line"))
           .withColumn("lat_bucket", bucket(F.col("latency_ms"))))
```

**Task.** Rewrite using native functions only.

<details>
<summary>Solution</summary>

```python
from pyspark.sql import functions as F

out = (logs
  .withColumn("kv", F.expr("str_to_map(line, ';', '=')"))                 # NULL line -> NULL map
  .withColumn("ip", F.regexp_extract("line", r"\b(?:\d{1,3}\.){3}\d{1,3}\b", 0))   # '' if none
  .withColumn("ip", F.when(F.col("ip") == "", None).otherwise(F.col("ip")))
  .withColumn("lat_bucket",
      F.when(F.col("latency_ms").isNull(), None)
       .when(F.col("latency_ms") < 100, "fast")
       .when(F.col("latency_ms") < 500, "ok")
       .otherwise("slow")))
```

Notes on equivalence:
- `str_to_map(text, pairDelim, keyValueDelim)` differences: a pair without `=` produces key with NULL value (the Python version dropped such pairs); fix with `map_filter(kv, (k, v) -> v IS NOT NULL)` if exact parity is required. Duplicate keys: `spark.sql.mapKeyDedupPolicy` EXCEPTION by default (the Python dict silently keeps the last), so set `LAST_WIN` for parity.
- `regexp_extract` returns an empty string when there is no match, hence the `when` normalising to NULL.
- Everything is now a Catalyst expression: whole-stage codegen / Photon, no Python worker, no pickling, predicate pushdown can see through computed columns where applicable.
- Expect an order-of-magnitude improvement; validate parity with an `exceptAll` comparison on a sample before cutover.

If any piece truly needed Python (e.g. a library), use an iterator pandas UDF to load resources once and operate on batches.

</details>

## Scenario 3: A `NOT IN` filter brings a cluster to its knees

**Situation.** A compliance query removes opted-out users: `SELECT * FROM events WHERE user_id NOT IN (SELECT user_id FROM optouts)`. `events` is 3B rows, `optouts` is 80M rows with some NULL `user_id`s from a bad ingestion. The query runs for hours then fails with driver OOM in a `BroadcastNestedLoopJoin`; sometimes it returns zero rows.

**Task.** Explain both symptoms and fix.

<details>
<summary>Solution</summary>

- Zero rows: `NOT IN` is null-aware; with any NULL in the subquery the predicate is never TRUE for non-matching users, so everything is filtered out.
- Nested loop/OOM: null-aware anti join across a large subquery cannot use hash lookup for the null check in all forms; Spark plans `BroadcastNestedLoopJoin` and tries to broadcast 80M rows.

Fix: decide semantics. Business intent is "exclude users that are opted out" (no special NULL rule), so use `NOT EXISTS` or anti join, and clean NULLs at source.

```sql
SELECT e.*
FROM events e
WHERE NOT EXISTS (SELECT 1 FROM optouts o WHERE o.user_id = e.user_id);
-- or
SELECT e.* FROM events e LEFT ANTI JOIN optouts o ON e.user_id = o.user_id;
```

Plan: `SortMergeJoin LeftAnti` (or shuffled hash join with `/*+ SHUFFLE_HASH(o) */` if `optouts` fits per-partition memory); with 80M ids x 8 bytes it may even broadcast (~1-2 GB in memory) if the cluster allows; otherwise rely on SMJ + AQE. Rows where `e.user_id IS NULL` are kept by the anti join: decide explicitly whether to exclude them (`WHERE e.user_id IS NOT NULL`). Add a data-quality constraint (`NOT NULL`) on `optouts.user_id` and dedupe it (`SELECT DISTINCT`) to cut shuffle volume.

</details>

## Scenario 4: Metadata drift and stale reads on an external table

**Situation.** A vendor drops Parquet files into `s3://vendor/feed/dt=YYYY-MM-DD/` several times daily. Analysts query `legacy.vendor_feed` (external, Hive-style partitioned) and complain that today's data is missing and that yesterday's counts differ between clusters. The partition list is 6 years of daily partitions.

**Task.** Diagnose and propose a robust architecture.

<details>
<summary>Solution</summary>

**Diagnosis.**
1. New partitions aren't registered in the metastore: external partitioned tables need `MSCK REPAIR TABLE` / `ALTER TABLE ADD PARTITION`. No registration, no data.
2. Files added into *existing* partitions are invisible to clusters that cached the file listing (`spark.sql.filesourceTableRelationCacheSize`, cached relation, `CACHE TABLE`, disk cache): different clusters = different cache ages. `REFRESH TABLE legacy.vendor_feed` invalidates.
3. Late-arriving partial files may be read mid-upload (no atomic commit on object storage).

**Robust design.**
- Ingest with **Auto Loader** (`cloudFiles`) or `COPY INTO` into a managed Delta bronze table: file-level exactly-once ingestion, schema evolution/rescue column, no partition registration, no stale listings.

```python
(spark.readStream.format("cloudFiles")
   .option("cloudFiles.format", "parquet")
   .option("cloudFiles.schemaLocation", "/Volumes/main/chk/vendor_schema")
   .load("s3://vendor/feed/")
   .writeStream.option("checkpointLocation", "/Volumes/main/chk/vendor")
   .trigger(availableNow=True).toTable("main.bronze.vendor_feed"))
```
- Have the vendor write to a staging prefix and move/rename a completion marker, or ingest only files older than N minutes (`modifiedBefore`).
- If the external table must stay: schedule `MSCK REPAIR TABLE` (cost grows with partitions; prefer `ALTER TABLE ADD PARTITION` for just today) and `REFRESH TABLE`.

</details>

## Scenario 5 (coding): Fix a broadcast join that intermittently times out

**Situation.** A job joins `fact` (5 TB) with `dim_product` (1.2 GB Parquet, 40M rows, 60 columns) using `/*+ BROADCAST(p) */` because a dev saw it was faster in a test with a filtered sample. In production it fails sporadically with `SparkTimeoutException: Could not execute broadcast in 300 secs` and sometimes driver OOM. Driver: 16 GB.

Starter code:

```sql
SELECT /*+ BROADCAST(p) */ f.order_id, f.amount, p.category
FROM fact f JOIN dim_product p ON f.product_id = p.product_id;
```

**Task.** Make it reliable and fast.

<details>
<summary>Solution</summary>

**Why it fails.** The hint forces the broadcast of the whole `dim_product` as scanned (Parquet column pruning still applies but the build side includes whatever the hinted subplan outputs); even 2 columns of 40M rows are ~0.6-1 GB serialised and several GB as a hash relation in driver memory. Collecting through the driver and broadcasting to hundreds of executors takes minutes and is bandwidth/GC bound; production variability causes timeouts.

**Fix options.**
1. **Prune first, then decide**: only `product_id, category` are needed.

```sql
WITH p AS (SELECT product_id, category FROM dim_product)
SELECT f.order_id, f.amount, p.category
FROM fact f JOIN p ON f.product_id = p.product_id;      -- no hint: AQE broadcasts at runtime only if the pruned build side is under threshold
```
2. If it is still ~600 MB: remove the hint and use a shuffle hash join on the dimension (`SHUFFLE_HASH(p)`) or default SMJ. With a 5 TB fact table, shuffling the fact is the dominant cost; consider whether the fact is already clustered/bucketed on `product_id` (Delta liquid clustering) to cut it.
3. If broadcast is desirable: raise `spark.driver.memory`, `spark.sql.broadcastTimeout` to 1200, and the threshold only for this session, after confirming `BroadcastExchange` metrics (`data size`) in a test on production-scale data. Rule of thumb: broadcast sides below a few hundred MB.
4. Semi-join reduction: if only a subset of products appears in the filtered fact, compute `SELECT DISTINCT product_id FROM fact WHERE <filters>` (small), join it to the dimension first, then broadcast the reduced dimension.

```python
used = fact.where("dt = '2025-01-31'").select("product_id").distinct()
dim_small = dim.select("product_id", "category").join(used, "product_id", "left_semi")
res = fact.where("dt = '2025-01-31'").join(F.broadcast(dim_small), "product_id")
```

Check the plan (`BroadcastExchange` data size, `time to broadcast`) and keep the hint only if build side stays well under the threshold with headroom.

</details>

# References

- Spark SQL, DataFrames and Datasets Guide: https://spark.apache.org/docs/latest/sql-programming-guide.html
- Spark SQL Reference (syntax, functions, window functions, hints, EXPLAIN): https://spark.apache.org/docs/latest/sql-ref.html
- SQL built-in functions: https://spark.apache.org/docs/latest/api/sql/index.html
- Performance tuning (AQE, joins, hints, caching): https://spark.apache.org/docs/latest/sql-performance-tuning.html
- PySpark pandas UDFs / Arrow guide: https://spark.apache.org/docs/latest/api/python/user_guide/sql/arrow_pandas.html
- ANSI compliance: https://spark.apache.org/docs/latest/sql-ref-ansi-compliance.html
- Hive tables / metastore configuration: https://spark.apache.org/docs/latest/sql-data-sources-hive-tables.html
- Databricks SQL language reference: https://docs.databricks.com/
- Databricks Unity Catalog documentation: https://docs.databricks.com/
- Delta Lake documentation: https://docs.delta.io/
- Papers: Armbrust et al., "Spark SQL: Relational Data Processing in Spark" (SIGMOD 2015); Zaharia et al., "Resilient Distributed Datasets" (NSDI 2012).
- Books: Chambers & Zaharia, *Spark: The Definitive Guide*; Damji et al., *Learning Spark, 2nd ed.*; Karau & Warren, *High Performance Spark*; Jules Damji et al. / O'Reilly material on Delta Lake: *Delta Lake: The Definitive Guide* (Denny Lee et al.).
