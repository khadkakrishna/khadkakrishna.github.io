# Module 02 — DataFrames and Datasets

## What you'll be able to do

- Build DataFrames from files, collections, RDDs and tables with explicit schemas, and choose between `inferSchema`, DDL strings and `StructType`.
- Use the Column/Row/expression model fluently, and explain how DataFrame code becomes Catalyst expressions.
- Read and write CSV, JSON, Parquet, ORC, Avro and Delta correctly, including parse modes, save modes, partitioned output and atomicity caveats.
- Pick the right join type and strategy, avoid ambiguous-column and duplicate-row traps, and reason about null semantics (three-valued logic, null-safe equality, `NOT IN` vs `NOT EXISTS`).
- Manipulate arrays, maps and structs, and use explode, flatten, pivot, and higher-order functions without falling into cardinality or performance traps.
- Cast safely under ANSI mode (default in Spark 4.0), using `try_cast` and friends.

**Prerequisites:** Module 01 (architecture, lazy evaluation, plans). Basic SQL.

**Version scope:** Spark 3.5 / 4.x, DBR 14+ with Unity Catalog. Behaviour changes in 4.0 (ANSI mode on by default) are flagged.

---

## Table of contents

1. [DataFrame API](#1-dataframe-api)
2. [Dataset API](#2-dataset-api)
3. [Schema definition](#3-schema-definition)
4. [Column operations](#4-column-operations)
5. [Row and Column objects](#5-row-and-column-objects)
6. [Reading data](#6-reading-data)
7. [Writing data](#7-writing-data)
8. [Temporary and global views](#8-temporary-views-and-global-views)
9. [DataFrame joins](#9-dataframe-joins)
10. [Union, intersect, except](#10-union-intersect-except)
11. [Handling null values](#11-handling-null-values)
12. [Type casting and conversions](#12-type-casting-and-data-type-conversions)
13. [Complex types](#13-working-with-complex-types)
14. [Explode, flatten, pivot](#14-explode-flatten-and-pivot)
15. [Deep-dive Q&A](#deep-dive-qa)
16. [Worked examples](#worked-examples)
17. [Cheat sheet](#cheat-sheet)
18. [Quiz](#quiz)
19. [Scenario-based problems](#scenario-based-problems)
20. [References](#references)

---

# Core concepts

## 1. DataFrame API

A `DataFrame` is a `Dataset[Row]`: an immutable, distributed, **schema-carrying** collection whose operations build a Catalyst logical plan. Unlike an RDD, Spark knows column names and types, so it can optimise (pushdown, pruning, codegen) and store data in compact binary `UnsafeRow`/columnar form (Tungsten).

```
Python DataFrame  --(py4j / Spark Connect gRPC)-->  JVM Dataset[Row]  -->  LogicalPlan
Operations are expression trees evaluated in the JVM (or Photon); no Python per-row cost
unless you use Python UDFs / RDD lambdas.
```

### Creating DataFrames

```python
from pyspark.sql import SparkSession, Row, functions as F
from pyspark.sql.types import *

spark = SparkSession.builder.appName("df-basics").getOrCreate()

# 1. From local data with DDL schema string
df = spark.createDataFrame(
    [(1, "alice", 34.5), (2, "bob", None)],
    schema="id INT, name STRING, score DOUBLE")

# 2. From Row objects (schema inferred from first rows; costs a driver-side pass)
df = spark.createDataFrame([Row(id=1, name="alice"), Row(id=2, name="bob")])

# 3. From pandas (Arrow-accelerated when enabled)
import pandas as pd
spark.conf.set("spark.sql.execution.arrow.pyspark.enabled", "true")
df = spark.createDataFrame(pd.DataFrame({"a": [1, 2], "b": ["x", "y"]}))

# 4. From an RDD
df = spark.sparkContext.parallelize([(1, "a")]).toDF(["id", "val"])  # classic compute only

# 5. From range / SQL / tables / files
spark.range(0, 10, 2)                       # single column "id" LongType
spark.sql("SELECT 1 AS x")
spark.table("main.sales.orders")            # Unity Catalog three-level name
spark.read.format("delta").load("/mnt/x")
```

### Core inspection API

```python
df.printSchema()      # tree view
df.schema             # StructType object
df.dtypes             # [('id','int'), ...]
df.columns
df.describe("score").show()          # count, mean, stddev, min, max
df.summary("count", "min", "50%", "max").show()
df.explain("formatted")
df.rdd.getNumPartitions()
df.isEmpty()                          # 3.3+; cheaper than count()==0
df.show(5, truncate=False, vertical=True)
df.limit(5).toPandas()                # never toPandas an unbounded frame
```

### Immutability and transformations

Every method returns a **new** DataFrame; the original is unchanged. Methods are lazy except those that need analysis (schema errors surface immediately). `df.alias`, `df.withColumnRenamed`, `df.select` are all projections in the plan.

### DataFrame vs Spark SQL vs RDD: same engine

All three DataFrame/SQL paths compile to identical optimised plans; a SQL string and the DataFrame API produce the same `explain()`. Choose by readability and testability. RDD code bypasses Catalyst.

### DataFrame in Spark Connect (3.4+, default on serverless/shared compute)

The Python client builds an *unresolved* plan proto; analysis happens lazily on the server on the first action or schema request (`df.columns`/`df.schema` RPCs). Consequences: errors for bad column names can appear later than in classic mode; `df.rdd`, `sparkContext`, `_jvm`, and some `Row`-level serialisation tricks are unavailable; each `df.columns` call may round trip. Cache schema locally when looping.

---

## 2. Dataset API

`Dataset[T]` is the **typed** API (Scala/Java only). PySpark has no Dataset; `DataFrame = Dataset[Row]`.

```scala
case class Order(id: Long, customer: String, amount: Double)

import spark.implicits._
val ds: Dataset[Order] = spark.read.parquet("/data/orders").as[Order]   // typed view, schema checked at analysis

// Typed (compile-time checked) lambdas: opaque to Catalyst
val big = ds.filter(o => o.amount > 100.0)         // deserialises to JVM objects, no pushdown
// Untyped column expressions: optimisable
val big2 = ds.filter($"amount" > 100.0)            // pushdown + codegen friendly
// Typed aggregation
val total = ds.groupByKey(_.customer).mapGroups((k, it) => (k, it.map(_.amount).sum))
```

### Typed vs untyped

| | Untyped (`DataFrame`/Column expressions) | Typed (`Dataset[T]` lambdas) |
|-|---|---|
| Compile-time type safety | No: column errors at analysis (runtime) | Yes for field access in lambdas |
| Catalyst visibility | Full expression tree | Lambdas are black boxes; `DeserializeToObject`/`SerializeFromObject` nodes inserted |
| Predicate pushdown / pruning | Yes | `filter(_ => ...)` lambda defeats pushdown; column pruning also weakened |
| Codegen | Whole-stage | Breaks fusion around object boundaries |
| Speed | Fastest | 1.2-several x slower for lambda-heavy pipelines |
| Languages | All | Scala/Java |

### Encoders

An `Encoder[T]` maps JVM objects to Tungsten's internal binary format (`UnsafeRow`) and back. Built-in for primitives, case classes, tuples, `Seq`/`Map`/`Option`. `Encoders.kryo[T]`/`javaSerialization` fall back to opaque binary columns (no schema, no column ops).

```scala
implicit val e: Encoder[MyPojo] = Encoders.bean(classOf[MyPojo])   // Java beans
```

### When to use each

- **DataFrame / untyped Column API**: default for ETL and analytics, any language, best performance.
- **Dataset typed API (Scala)**: complex domain logic where compile-time safety matters, `mapGroups`/`flatMapGroupsWithState` (streaming), custom per-record functions that don't map to SQL. Keep the hot path in Column expressions and use typed ops at the edges.
- **Pitfall:** `ds.map(...)` after a `read.parquet` forces deserialisation of *every* column unless you `select` first; prune before going typed.
- **Pitfall:** `.as[Case]` fails at analysis if names/types don't match (case-insensitive by default via `spark.sql.caseSensitive=false`); extra columns in the source are fine, missing non-Option fields are not; nullable columns need `Option[T]` or a nullable boxed type.

In PySpark the nearest equivalents of typed Dataset ergonomics are: explicit schemas, `df.mapInPandas`, `applyInPandas`, `Row`/namedtuple conversions, and pydantic/dataclass validation at the edges.

---

## 3. Schema definition

### Three ways to define

```python
from pyspark.sql.types import (StructType, StructField, StringType, IntegerType,
                               LongType, DoubleType, DecimalType, TimestampType,
                               DateType, ArrayType, MapType, BooleanType, BinaryType)

# A. Programmatic StructType (explicit, versionable, supports metadata)
schema = StructType([
    StructField("order_id",   LongType(),         nullable=False),
    StructField("customer",   StringType(),       nullable=True),
    StructField("amount",     DecimalType(18, 2), nullable=True),
    StructField("ts",         TimestampType(),    nullable=True),
    StructField("tags",       ArrayType(StringType()), True),
    StructField("attrs",      MapType(StringType(), StringType()), True),
    StructField("addr", StructType([
        StructField("city", StringType()),
        StructField("zip",  StringType())]), True),
])

# B. DDL string (compact; same parser as SQL CREATE TABLE columns)
ddl = ("order_id BIGINT NOT NULL, customer STRING, amount DECIMAL(18,2), ts TIMESTAMP, "
       "tags ARRAY<STRING>, attrs MAP<STRING,STRING>, addr STRUCT<city:STRING, zip:STRING>")

# C. Inferred (sample or full scan)
inferred = spark.read.option("inferSchema", True).option("header", True).csv("/data/o.csv")

df = spark.read.schema(ddl).option("header", True).csv("/data/o.csv")

schema.json()                      # JSON for storage in a registry
StructType.fromJson(__import__("json").loads(schema.json()))
spark.read.schema(schema).json(...)
```

### `inferSchema` internals and trade-offs

| Source | Inference behaviour |
|--------|---------------------|
| CSV (`inferSchema=true`) | Extra full pass over data (or `samplingRatio` where supported for JSON). Without it every column is `string`. Infers int -> long -> decimal -> double -> timestamp/date -> string; one dirty value flips column to string. Timestamp inference governed by `timestampFormat`; `spark.sql.legacy.timeParserPolicy` (default `EXCEPTION`). |
| JSON | Reads (or samples via `samplingRatio`) all records to merge struct types; conflicting types promoted to string; schema inferred from a *sample* may miss rare fields. `primitivesAsString`, `prefersDecimal` options. |
| Parquet/ORC/Avro/Delta | Schema from file footers / log: no inference cost (Parquet merges schemas only with `mergeSchema=true` or `spark.sql.parquet.mergeSchema`; otherwise reads one representative footer, possibly an arbitrary file's). |

**Production rule:** never rely on `inferSchema` for CSV/JSON in production pipelines. It costs an extra job, is non-deterministic across batches (a column that is all-null in a batch infers as string), and silently changes types (leading zeros lost: `"00123"` -> 123). Define schemas explicitly and capture rejected rows (`_corrupt_record`, `badRecordsPath` on Databricks, or Auto Loader `rescuedDataColumn`).

### Nullability

`nullable` in `StructField` is an *optimiser hint*, not an enforcement. For file sources Spark forces `nullable=true` when reading (`spark.sql.sources.fileCompressionFactor` unrelated); a `nullable=False` schema passed to a file reader is relaxed to nullable. For `createDataFrame` from local data it **is** validated (`[FIELD_NOT_NULLABLE]`). Delta enforces `NOT NULL` constraints on write.

### Schema evolution of the *DataFrame* (not tables)

```python
# Adding / dropping nested fields
df = df.withColumn("addr", F.col("addr").withField("country", F.lit("US")))   # 3.1+
df = df.withColumn("addr", F.col("addr").dropFields("zip"))                    # 3.1+

# Compare / enforce schema
assert df.schema == expected_schema            # StructType equality includes nullability (and metadata)
df.schema.simpleString()
```

Equality of `StructType` compares field names, types, nullability **and metadata**: when asserting schemas in tests compare `df.dtypes` or `schema.simpleString()` unless nullability matters.

### Case sensitivity

`spark.sql.caseSensitive` = `false` by default: `Name` and `name` are the same column for resolution, but duplicates differing only in case in a source (JSON with `Id` and `id`) give an `AMBIGUOUS_REFERENCE`-type error / "duplicate column(s) found".

### Parquet-specific gotchas

- Column names with spaces/special chars (`{}()\n\t=,;`) are rejected by Parquet writer in plain Spark; Delta supports them only with column mapping mode (`delta.columnMapping.mode = name`).
- `spark.sql.parquet.mergeSchema` default false; merging is expensive (reads all footers).
- `spark.sql.parquet.outputTimestampType` controls the physical timestamp encoding (`INT96`, `TIMESTAMP_MICROS`, `TIMESTAMP_MILLIS`); INT96 is the long-standing Spark default but is deprecated in the Parquet format, so prefer `TIMESTAMP_MICROS` for cross-engine reads. Check the default for your version.

---

## 4. Column operations

```python
from pyspark.sql import functions as F

df = spark.createDataFrame(
    [(1, " Alice ", 120.0, "2025-01-05"), (2, "bob", None, "2025-01-06")],
    "id INT, name STRING, amount DOUBLE, dt STRING")

out = (df
   .select("id", F.trim("name").alias("name"), "amount", "dt")      # projection / rename via alias
   .filter((F.col("id") > 0) & F.col("amount").isNotNull())         # & | ~ (not and/or/not!)
   .withColumn("dt", F.to_date("dt"))                               # add or replace
   .withColumn("amount_eur", F.round(F.col("amount") * 0.92, 2))
   .withColumnRenamed("amount", "amount_usd")
   .drop("id")                                                      # silently ignores missing columns
)

# Multiple columns at once (3.3+): single projection, avoids plan bloat
out = out.withColumns({"a": F.lit(1), "b": F.lit("x")})
out = out.withColumnsRenamed({"a": "col_a", "b": "col_b"})          # 3.4+

# selectExpr: SQL fragments
df.selectExpr("id", "upper(name) AS name_uc", "amount * 2 AS dbl")

# Conditional logic
df.withColumn("tier",
    F.when(F.col("amount") >= 100, "high")
     .when(F.col("amount") >= 10, "mid")
     .otherwise("low"))                                              # without otherwise -> NULL

# Column wildcards and dynamic selects
cols = [c for c in df.columns if c.startswith("amount")]
df.select(*cols)
df.select(df.colRegex("`^amount.*`"))
df.select("*", F.lit(1).alias("one"))
```

### filter vs where; operator traps

- `filter` and `where` are aliases.
- Use `&`, `|`, `~` with parentheses: `(a > 1) & (b < 2)`. Python `and/or/not` raise `ValueError: Cannot convert column into bool`.
- `df.col == None` yields NULL (filters everything). Use `isNull()` / `eqNullSafe`.
- `isin(*values)`: with a Python list pass the list directly (`isin([1,2])` works) ; a huge list becomes a giant `In` expression (thousands is okay; hundreds of thousands blows plan size) -> use a join.

### Column resolution and ambiguity

```python
a = spark.range(3).withColumnRenamed("id", "k")
b = spark.range(3).withColumnRenamed("id", "k")
j = a.join(b, a.k == b.k)
j.select("k")                      # AMBIGUOUS_REFERENCE
j.select(a.k, b.k)                 # DataFrame-attribute references disambiguate
j2 = a.alias("a").join(b.alias("b"), F.col("a.k") == F.col("b.k")).select("a.k", "b.k")
a.join(b, "k")                     # USING join merges the key: single column k
```

Self-join pitfall: `df.join(df, df.k == df.k)` yields a trivially-true condition in older versions (Spark resolves both sides to the same attribute id). Alias both sides or use `df.alias("l")`/`df.alias("r")`. Spark 3.x raises a warning/handles via dedup rule for some cases but alias is always safe.

### Dropping, renaming nested

```python
df.drop("a", "b")                              # multiple
# drop() removes top-level columns only; for nested fields use F.col("addr").dropFields("zip")
df.toDF("c1", "c2", "c3")                      # rename all positionally
df.select([F.col(c).alias(c.lower().replace(" ", "_")) for c in df.columns])
```

### Column naming with dots

A column named `a.b` must be quoted with backticks: ``F.col("`a.b`")``; otherwise it is interpreted as struct field `b` of column `a`.

---

## 5. Row and Column objects

### Row

```python
from pyspark.sql import Row

r = Row(id=1, name="alice")        # kwargs order is preserved (Spark 3.0+)
r.id, r["name"], r[0]
r.asDict(recursive=True)
Person = Row("id", "name")         # row factory
p = Person(2, "bob")

rows = df.collect()                # list[Row]  (driver memory!)
first = df.first()                 # Row or None
for r in df.toLocalIterator():     # streams one partition at a time; slower, driver-safe
    ...
```

`Row` is a tuple subclass: it is a driver-side/Python-worker-side object. DataFrames never store `Row` objects internally; they use `UnsafeRow`/columnar batches. Converting large results to `Row` objects is the main cost of `collect()`.

### Column

A `Column` is **an expression tree plus no data**: `F.col("a") + 1` is `Add(UnresolvedAttribute(a), Literal(1))`. Resolution against a plan happens when it is used inside `select/filter/...`.

```python
c = (F.col("amount") * 1.1).alias("with_tax")
c._jc                                   # JVM Column (classic only)
print(c)                                # Column<'(amount * 1.1) AS with_tax'>

# Ways to reference a column
F.col("amount"); df.amount; df["amount"]; F.expr("amount"); F.col("t.amount")
# df.col_name binds to that specific DataFrame (good for disambiguating joins)

# Typical Column methods
c.alias("x"); c.cast("long"); c.isNull(); c.isin(1, 2); c.between(1, 5)
c.like("a%"); c.rlike("^a"); c.contains("x"); c.startswith("a"); c.substr(1, 3)
c.asc_nulls_last(); c.desc(); c.eqNullSafe(other)
c.getItem(0); c.getField("city"); c["key"]; c.withField("x", F.lit(1))
c.over(window)                          # window expressions
```

### Expressions beyond the API: `expr()` and SQL strings

```python
df.withColumn("bucket", F.expr("CASE WHEN amount > 100 THEN 'H' ELSE 'L' END"))
df.filter("amount > 100 AND name LIKE 'a%'")        # string predicates are parsed as SQL
```

Use `F.expr`/`selectExpr` for functions lacking a Python wrapper in your version (SQL function coverage generally runs ahead of `pyspark.sql.functions`).

### Python-side column "gotchas"

- Operations on Python literals auto-wrap with `F.lit`; use `F.lit` explicitly for strings in `when`/`otherwise` (strings as the first arg of `F.col`-expecting functions are treated as column names).
- `F.when(cond, "x")` : `"x"` is a literal here; but `F.upper("x")` treats `"x"` as a column name.
- Comparisons between Column and `None`: use `isNull`.

---

## 6. Reading data

### The DataFrameReader pattern

```python
(spark.read
   .format("csv")                     # csv, json, parquet, orc, avro, delta, text, binaryFile, jdbc...
   .schema(schema)                    # or .option("inferSchema", True)
   .option("header", True)
   .option("mode", "PERMISSIVE")
   .load(paths))                      # str | list[str] | glob
# shorthand: spark.read.csv(...), .json(...), .parquet(...), .orc(...), .table(...)
```

### CSV

```python
df = (spark.read
      .option("header", True)
      .option("sep", ",")
      .option("quote", '"').option("escape", '"')        # RFC-4180: escape quotes by doubling
      .option("multiLine", True)                         # embedded newlines (makes file non-splittable)
      .option("mode", "PERMISSIVE")                      # PERMISSIVE | DROPMALFORMED | FAILFAST
      .option("columnNameOfCorruptRecord", "_corrupt")   # requires the column in the schema
      .option("nullValue", "NA")
      .option("dateFormat", "yyyy-MM-dd")
      .option("timestampFormat", "yyyy-MM-dd'T'HH:mm:ss[.SSS]XXX")
      .option("encoding", "UTF-8")
      .option("enforceSchema", True)                     # default true: header ignored vs schema
      .schema("id INT, name STRING, amt DOUBLE, _corrupt STRING")
      .csv("/data/in/*.csv"))
```

- **PERMISSIVE** (default): malformed rows keep what parsed, bad fields become null, raw line goes into the corrupt column if present. **DROPMALFORMED** silently drops. **FAILFAST** throws on first bad record.
- Corrupt-record column gotcha: Spark disallows queries that reference *only* the `_corrupt_record` column on raw CSV/JSON files (`AnalysisException: Since Spark 2.3, the queries from raw JSON/CSV files are disallowed when the referenced columns only include the internal corrupt record column`). Cache or write the frame first.
- Compression: gzip CSV is **not splittable** -> one task per file. Prefer many moderate files or convert to Parquet/Delta early. `bzip2` is splittable but slow.
- Header handling with multiple files: Spark treats each file's first line as header only when `header=true` (applied per file).

### JSON

```python
df = (spark.read
      .schema(schema)
      .option("multiLine", False)               # JSON Lines default: one object per line
      .option("mode", "PERMISSIVE")
      .option("allowUnquotedFieldNames", False)
      .option("primitivesAsString", False)
      .option("timestampFormat", "yyyy-MM-dd'T'HH:mm:ss.SSSXXX")
      .json("/data/in/events/"))
```

`multiLine=true` is needed for pretty-printed arrays/objects spanning lines, and again makes files non-splittable (the whole file is parsed on one task). For nested JSON in a string column use `F.from_json(col, schema)`, `F.get_json_object`, `F.json_tuple`, and in 4.0 the `VARIANT` type with `parse_json`.

### Parquet

```python
df = spark.read.parquet("/data/p/")                        # directory; partition discovery
df = spark.read.option("mergeSchema", True).parquet(...)   # union of footers (expensive)
df = spark.read.option("basePath", "/data/p/").parquet("/data/p/dt=2025-01-01")  # keep partition cols
```

Pushdown: filters on columns with min/max stats (row-group level) via `spark.sql.parquet.filterPushdown` (true); vectorised reader `spark.sql.parquet.enableVectorizedReader` (true); nested-column pruning `spark.sql.optimizer.nestedSchemaPruning.enabled` (true). Date/timestamp rebase for legacy files: `spark.sql.parquet.datetimeRebaseModeInRead` (`EXCEPTION` default) -> files written by Spark 2.x/Hive with ancient dates may fail with `SparkUpgradeException`; set to `CORRECTED` or `LEGACY` deliberately.

### ORC, Avro

```python
spark.read.orc("/data/orc/")                                  # built-in; vectorised, stripe stats pushdown (spark.sql.orc.filterPushdown=true)
spark.read.format("avro").load("/data/avro/")                 # built-in module spark-avro (external package "org.apache.spark:spark-avro_2.12:<ver>" for OSS spark-submit; bundled on Databricks)
spark.read.format("avro").option("avroSchema", avsc_json).load(...)   # reader schema evolution
# Avro bytes in a column (Kafka): from pyspark.sql.avro.functions import from_avro, to_avro
```

Avro is row-oriented (no column pruning at the I/O level), splittable, great for Kafka/landing zones; Parquet/ORC are columnar for analytics. Logical types: Avro `timestamp-millis` -> Spark TimestampType; decimals fixed/bytes with logical type.

### Delta

```python
df = spark.read.format("delta").load("/mnt/lake/orders")             # path-based
df = spark.read.table("main.sales.orders")                           # UC table
df = spark.read.format("delta").option("versionAsOf", 12).load(path) # time travel
df = spark.read.format("delta").option("timestampAsOf", "2025-01-01").load(path)
```

Delta needs no partition-listing or `inferSchema`: schema and file stats come from the `_delta_log`. Details in Module 06.

### Other readers worth knowing

```python
spark.read.text("/data/logs")                      # one column "value"
spark.read.format("binaryFile").option("pathGlobFilter", "*.png").load("/data/img")  # path, modificationTime, length, content
spark.read.jdbc(url, "schema.table", column="id", lowerBound=1, upperBound=10_000_000,
                numPartitions=16, properties={"user": u, "password": p, "fetchsize": "10000"})
```

JDBC without `partitionColumn/numPartitions` reads through a **single connection/task**. Predicate pushdown applies, and `query` or `dbtable` subquery pushes joins to the DB. Databricks supports Lakehouse Federation as a UC-governed alternative.

### File-discovery and path options

| Option | Purpose |
|--------|---------|
| `pathGlobFilter` | Include only matching file names |
| `recursiveFileLookup` | Read nested dirs (disables partition inference) |
| `modifiedBefore` / `modifiedAfter` | Filter by file mtime (3.1+) |
| `ignoreCorruptFiles` (`spark.sql.files.ignoreCorruptFiles`, false) | Skip unreadable files (data loss risk!) |
| `ignoreMissingFiles` (`spark.sql.files.ignoreMissingFiles`, false) | Skip files deleted between listing and read |
| `_metadata` column | `select("*", "_metadata.file_path", "_metadata.file_modification_time")` (3.2+) |

```python
df = spark.read.parquet("/data/p").select("*", "_metadata.file_path", "_metadata.file_size")
# input_file_name() is deprecated (and unsupported on UC shared/serverless): use _metadata
```

---

## 7. Writing data

```python
(df.write
   .format("parquet")                    # delta / parquet / orc / csv / json / avro
   .mode("overwrite")                    # append | overwrite | ignore | errorifexists (default; alias "error")
   .partitionBy("dt")
   .option("compression", "snappy")      # parquet default snappy (3.x); zstd in newer defaults for some versions: check
   .option("maxRecordsPerFile", 5_000_000)
   .save("/data/out/orders"))

df.write.mode("append").saveAsTable("main.sales.orders")   # catalog table; column matching: see 'Overwrite semantics' below
df.write.insertInto("main.sales.orders")                   # POSITION-based insert (ignores names!)
df.write.bucketBy(16, "customer_id").sortBy("ts").saveAsTable("t_bucketed")   # Hive-style bucketing (not for Delta)
```

### Save modes

| Mode | Behaviour if target exists |
|------|----------------------------|
| `errorifexists` / `error` (default) | Throw `AnalysisException` / `PATH_ALREADY_EXISTS` |
| `append` | Add new files; no dedup |
| `overwrite` | Delete existing data then write (files: whole path; table: replace, subject to `partitionOverwriteMode`) |
| `ignore` | Silently do nothing (no write, no error) |

### Overwrite semantics: the classic trap

- With `mode("overwrite")` and `partitionBy`, the default `spark.sql.sources.partitionOverwriteMode=static` **deletes the entire target path/table** before writing, not just partitions present in the DataFrame. Set `dynamic` (session or per-write `.option("partitionOverwriteMode","dynamic")`) to replace only partitions that appear in the output. In Delta prefer `replaceWhere` (atomic, predicate-checked):

```python
(df.write.format("delta").mode("overwrite")
   .option("replaceWhere", "dt >= '2025-01-01' AND dt < '2025-01-08'")
   .saveAsTable("main.sales.orders"))
```

- Overwriting a path you are also reading in the same query (`spark.read.parquet(p)...write.mode("overwrite").parquet(p)`) can destroy the source before it is read: `FileNotFoundException`/data loss for plain Parquet. Delta is safe because it is snapshot-isolated.
- `saveAsTable` with `append` into an existing table matches columns **by name** for Delta/most V1 sources? Behaviour differs: `saveAsTable` (append) is documented to resolve columns by name for most sources (verify for your source/version), whereas `insertInto` is by **position**. SQL `INSERT INTO t SELECT ...` is positional unless `BY NAME` (Spark 3.5+/DBR). Always select columns in table order or use `INSERT ... BY NAME`.
- `format("csv")/json` with `overwrite` drops directory contents including `_SUCCESS`/other files in that path.

### Atomicity and commit protocol

Plain file sinks use Hadoop `FileOutputCommitter`: tasks write to `_temporary/`, then job commit renames. Algorithm v1 renames in job commit (safe but slow, O(files) renames); v2 (`mapreduce.fileoutputcommitter.algorithm.version=2`) renames at task commit (faster, not atomic: a failed job can leave partial output visible). On S3 (no atomic rename) use S3A magic/staging committers or Delta. **Delta writes are ACID** (commit = one atomic log file put).

Speculative tasks and retried tasks cannot produce duplicate files in the final output because only the committed task attempt's output is promoted.

### Output file control

```python
df.repartition(8).write.parquet(p)                      # exactly 8 files (per partition dir may multiply)
df.coalesce(1).write.csv(p)                             # single file but single task: bottleneck
df.repartition("dt").write.partitionBy("dt").parquet(p) # one file per dt value (skew risk)
df.repartition(50, "dt").write.partitionBy("dt")...     # bounded files per dt
df.sortWithinPartitions("customer_id").write...         # cheaper than orderBy for clustering inside files
```

Number of files = tasks x distinct partition values seen per task (up to `tasks * partitions`), the origin of the "small files explosion". `maxRecordsPerFile` splits large tasks; Databricks `delta.autoOptimize.optimizeWrite` and auto compaction mitigate for Delta.

### Table creation APIs

```python
df.write.format("delta").saveAsTable("main.sales.orders")           # managed table in UC
df.write.format("delta").option("path", "abfss://.../orders").saveAsTable("main.sales.orders_ext")  # external (UC requires external location)
spark.sql("CREATE TABLE IF NOT EXISTS main.sales.orders (id BIGINT, dt DATE) USING DELTA PARTITIONED BY (dt)")
df.writeTo("main.sales.orders").using("delta").partitionedBy("dt").createOrReplace()   # DataFrameWriterV2
df.writeTo("main.sales.orders").append()
df.writeTo("main.sales.orders").overwritePartitions()                 # dynamic overwrite
df.writeTo("main.sales.orders").overwrite(F.col("dt") == "2025-01-01")  # conditional
```

`DataFrameWriterV2` (`writeTo`) is the modern API: explicit `create`, `replace`, `createOrReplace`, `append`, `overwrite(condition)`, `overwritePartitions`; matches columns by name. Prefer it for catalog tables.

### Write options by format (selected)

| Format | Notable options |
|--------|-----------------|
| CSV | `header`, `sep`, `quoteAll`, `nullValue`, `emptyValue`, `compression`, `dateFormat`, `timestampFormat` |
| JSON | `compression`, `ignoreNullFields` (null fields are omitted by default; session default `spark.sql.jsonGenerator.ignoreNullFields`=true) |
| Parquet | `compression` (`snappy`, `gzip`, `zstd`, `lz4`, `none`), `parquet.block.size` |
| Delta | `mergeSchema`, `overwriteSchema`, `replaceWhere`, `maxRecordsPerFile`, `userMetadata`, `txnAppId`/`txnVersion` for idempotent writes |

---

## 8. Temporary views and global views

```python
df.createTempView("orders_v")                  # error if exists
df.createOrReplaceTempView("orders_v")         # session-scoped, not persisted, no data copy
df.createGlobalTempView("orders_g")            # lives in database global_temp, shared across sessions of the app
df.createOrReplaceGlobalTempView("orders_g")

spark.sql("SELECT count(*) FROM orders_v")
spark.sql("SELECT count(*) FROM global_temp.orders_g")     # must qualify with global_temp
spark.catalog.dropTempView("orders_v")
spark.catalog.dropGlobalTempView("orders_g")
spark.catalog.listTables()                     # shows isTemporary
```

| Kind | Scope | Lifetime | Visible in | Qualifier |
|------|-------|----------|------------|-----------|
| Temp view | One `SparkSession` | Session end / drop | Same session only | none |
| Global temp view | Whole Spark application (all sessions) | Application end | Any session in the app | `global_temp.` |
| Persistent view (`CREATE VIEW`) | Metastore / UC | Until dropped | Everyone with access | catalog.schema.name |

Key facts:

- A view stores the **logical plan, not data**. Each query re-executes the underlying plan (unless the DataFrame was cached; `df.cache()` then `createOrReplaceTempView` uses the cached relation on lookup because cache keys on the analyzed plan).
- Views defined from DataFrames capture the plan at registration: later `df` changes (new variable) do not alter the view.
- On Databricks, each notebook has its own session, so temp views do not leak between notebooks attached to the same cluster; global temp views do (use sparingly; not supported on UC shared/serverless compute: use persistent views or tables instead; temp views are supported).
- Persistent views can't reference temp views (`CREATE VIEW ... AS SELECT FROM temp` -> error) because the temp object would not exist elsewhere. Databricks UC supports `CREATE TEMPORARY VIEW` in SQL as well as dynamic views for column/row security (Module 11/14).
- Temp-view name resolution precedence: a temp view shadows a table of the same name in the current database. A frequent source of "wrong data" bugs.
- Spark 3.x+ stores the view's captured SQL configs for persistent views (`spark.sql.legacy.useCurrentConfsForView` false) so ANSI/timezone settings at creation apply.

---

## 9. DataFrame joins

### Join types

```python
a = spark.createDataFrame([(1, "x"), (2, "y"), (3, None), (None, "z")], "k INT, va STRING")
b = spark.createDataFrame([(1, "p"), (2, "q"), (4, "r"), (None, "s")], "k INT, vb STRING")

a.join(b, "k", "inner")            # matching keys only (nulls never match)
a.join(b, "k", "left")             # alias: left_outer
a.join(b, "k", "right")            # right_outer
a.join(b, "k", "full")             # full_outer, outer
a.join(b, "k", "left_semi")        # rows of a with a match in b; only a's columns; no duplication
a.join(b, "k", "left_anti")        # rows of a WITHOUT a match; null keys are kept (no match)
a.crossJoin(b)                     # cartesian; explicit in 3.x
```

| Type | Output columns | Duplicates left rows? | NULL key behaviour |
|------|----------------|-----------------------|--------------------|
| inner | both | yes if multiple matches | null never matches |
| left / right / full | both, nulls fill missing side | yes | null-key rows kept (unmatched) |
| left_semi | left only | **no** (EXISTS) | null key never matches, dropped |
| left_anti | left only | no | null key row is **kept** (NOT EXISTS) |
| cross | both | m x n rows | n/a |

Join-on-expression vs `using`:

```python
a.join(b, a.k == b.k, "inner")                 # both k columns remain (ambiguity later)
a.join(b, ["k"], "inner")                      # USING: one k column
a.join(b, a.k.eqNullSafe(b.k), "inner")        # null-safe equality (<=>): NULL keys match each other; still planned as an equi-join
a.join(b, (a.k == b.k) & (a.va < b.vb), "inner")   # equi + non-equi residual
```

Equi-joins can use hash/sort-merge/broadcast strategies; **non-equi joins** fall back to `BroadcastNestedLoopJoin` or `CartesianProduct` (quadratic) unless one side is small. Range joins on Databricks can use range-join optimisation hints (`/*+ RANGE_JOIN(t, 10) */`, Databricks-specific).

### Strategy selection (Catalyst `JoinSelection`)

Order of preference for equi-joins (no hints): 
1. **Broadcast hash join** if one side's estimated size <= `spark.sql.autoBroadcastJoinThreshold` (10 MB).
2. **Shuffle hash join** if `spark.sql.join.preferSortMergeJoin=false`, or the build side is much smaller (3x) than the other and fits per-partition memory (preferred rarely by default).
3. **Sort-merge join** (default for large-large).
4. Non-equi: broadcast nested loop, then cartesian product.

AQE can switch SMJ to BHJ at runtime when the post-shuffle stats show a side below `spark.sql.adaptive.autoBroadcastJoinThreshold` (falls back to the static threshold if unset), convert to local shuffle reads, and split skewed partitions (`spark.sql.adaptive.skewJoin.enabled` true; partition considered skewed if > `skewedPartitionFactor` (5) x median and > `skewedPartitionThresholdInBytes` (256 MB)).

Hints (priority BROADCAST > MERGE > SHUFFLE_HASH > SHUFFLE_REPLICATE_NL):

```python
a.join(F.broadcast(b), "k")
a.join(b.hint("shuffle_hash"), "k")
a.hint("merge").join(b, "k")
a.join(b.hint("skew"), "k")      # Databricks skew hint (also AQE auto)
```

Joins are expanded in Module 05; here focus on correctness.

### Correctness traps

1. **Duplicated keys multiply rows.** A many-to-many join silently inflates counts. Validate key uniqueness (`df.groupBy("k").count().filter("count > 1")`) before joining dimension tables.
2. **Null keys never match** in `=` joins; for outer joins they surface as unmatched rows. Left-anti with a nullable key behaves unlike SQL `NOT IN` (see below).
3. **Filtering the nullable side of an outer join in WHERE** converts it to an inner join: put the predicate in the ON clause, or filter before.

```python
# Intent: all customers, with only 2025 orders attached
bad  = cust.join(orders, "cid", "left").filter(F.col("order_year") == 2025)          # drops customers with no orders -> effectively inner
good = cust.join(orders.filter("order_year = 2025"), "cid", "left")
```

4. **Ambiguous columns** after join on expression (see section 4). Prefer `USING`/list join or aliases, and select explicit columns.
5. **Implicit cross join**: Spark 3.x allows cartesian only if `spark.sql.crossJoin.enabled` (default true since 3.0) or explicit `crossJoin`; accidental missing conditions produce huge row counts. Check `explain()` for `CartesianProduct`/`BroadcastNestedLoopJoin`.
6. **Type mismatch on keys** (int vs string) injects casts that can disable pushdown and partition pruning and change matching semantics (`'01'` vs `1`). Cast explicitly to the same type on both sides.
7. **Skewed or null-heavy keys**: a huge number of null keys all land in one shuffle partition for outer joins/aggregations; filter or salt them. For equi inner joins nulls are dropped by an automatically-inferred `IsNotNull` filter before the shuffle.

```python
# semi/anti join vs NOT IN
orders.join(blocked, "cid", "left_anti")        # NOT EXISTS semantics
orders.filter(~F.col("cid").isin([1, 2, None])) # NOT IN with a NULL in list -> all rows NULL -> no rows!
```

### Join with a condition referencing both sides and de-dup of key columns

```python
j = (orders.alias("o")
     .join(cust.alias("c"), F.col("o.cid") == F.col("c.cid"), "left")
     .select("o.*", F.col("c.segment")))
```

---

## 10. Union, intersect, except

```python
a = spark.createDataFrame([(1, "x"), (2, "y"), (2, "y")], "id INT, v STRING")
b = spark.createDataFrame([(2, "y"), (3, "z")], "id INT, v STRING")

a.union(b)                  # UNION ALL semantics, POSITIONAL (alias unionAll)
a.unionByName(b)            # match columns by name
a.unionByName(b2, allowMissingColumns=True)   # 3.1+: fill missing columns with null
a.union(b).distinct()       # SQL UNION

a.intersect(b)              # distinct rows in both (INTERSECT DISTINCT)
a.intersectAll(b)           # keeps duplicates by min count (INTERSECT ALL)
a.subtract(b)               # EXCEPT DISTINCT (set semantics)
a.exceptAll(b)              # EXCEPT ALL: multiset difference, preserves duplicate counts
```

| Op | Duplicates | Matching | Null handling |
|----|-----------|----------|---------------|
| `union` | kept | by position (types coerced) | n/a |
| `unionByName` | kept | by name | missing -> error unless `allowMissingColumns` |
| `intersect` / `subtract` | removed (set semantics) | whole row, by position | NULL == NULL treated as equal (null-safe) |
| `intersectAll` / `exceptAll` | multiset | whole row | same |

Gotchas:

- `union` is positional: swapped column order silently corrupts data (types may coerce to string). Default to `unionByName`.
- Nested struct fields: `allowMissingColumns` fills missing top-level columns only; differing nested struct fields generally have to be aligned manually (for example with `withField`/`dropFields`). Support for nested-field evolution in unions varies by version, so verify on yours.
- Type widening: `int UNION double` -> double; `string UNION int` -> string (non-ANSI) or error in ANSI mode.
- `intersect`/`except` are implemented as left-semi/anti joins with null-safe equality and aggregation for distinct (`ReplaceIntersectWithSemiJoin`, `ReplaceExceptWithAntiJoin`) so they shuffle.
- `union` itself is narrow (no shuffle; partitions concatenated). Many unions of many DataFrames in a loop produce a deep plan; use `functools.reduce(DataFrame.unionByName, dfs)` for small counts; for hundreds, write to files/tables or union at the read level (list of paths in a single read).
- Comparing DataFrames in tests: `a.exceptAll(b).isEmpty() and b.exceptAll(a).isEmpty()`.

---

## 11. Handling null values

Spark uses SQL **three-valued logic** (true / false / unknown(null)).

```
NULL = NULL          -> NULL (not true)         NULL <=> NULL -> true
NULL AND false       -> false                   NULL AND true  -> NULL
NULL OR true         -> true                    NULL OR false  -> NULL
WHERE keeps only rows where predicate is TRUE
x NOT IN (1, NULL)   -> never true             x IN (1, NULL) -> true if x=1 else NULL
count(col) ignores nulls; count(*) counts rows; sum/avg ignore nulls (all-null -> NULL)
ORDER BY: ASC NULLS FIRST (default), DESC NULLS LAST (default) in Spark
```

```python
df = spark.createDataFrame([(1, "a", 10.0), (2, None, None), (3, "c", 30.0)], "id INT, s STRING, x DOUBLE")

df.filter(F.col("s").isNull())
df.filter(F.col("s").isNotNull())
df.filter(F.col("s") != "a")                 # null row excluded! add | F.col("s").isNull()
df.filter(~F.col("s").eqNullSafe("a"))       # includes null rows

df.na.fill(0, subset=["x"])                  # DataFrame.fillna alias; type must match column type
df.na.fill({"s": "unknown", "x": 0.0})       # per-column
df.na.drop()                                 # drop rows with ANY null (how="any")
df.na.drop(how="all", subset=["s", "x"])     # all listed are null
df.na.drop(thresh=2)                         # keep rows with >= 2 non-nulls
df.na.replace(["", "NA"], None, subset=["s"])   # sentinel -> null

df.withColumn("s2", F.coalesce("s", F.lit("n/a")))     # first non-null; lazy short-circuit
df.withColumn("s3", F.when(F.col("s") == "", None).otherwise(F.col("s")))
df.withColumn("n",  F.nvl("s", F.lit("x")))            # nvl / ifnull / nullif / nvl2 (SQL fns via expr or functions in 3.5+)
df.withColumn("z",  F.nullif(F.col("s"), F.lit("")))   # NULL if equal (3.5+ in functions; else expr)
df.select(F.count("*"), F.count("s"), F.countDistinct("s"))   # 3, 2, 2
df.select(F.sum(F.col("x").isNull().cast("int")).alias("null_x"))

# Null profile of every column
df.select([F.count(F.when(F.col(c).isNull(), c)).alias(c) for c in df.columns]).show()
# NaN is NOT null for floating types
df.filter(F.isnan("x")); F.nanvl("x", F.lit(0.0))
```

### Important semantics

- `fillna(0)` only affects numeric columns that are castable (type-driven): `fillna("x")` only string columns; mixing types uses the dict form.
- `na.drop`/`na.fill` treat NaN in float/double columns as missing too, but `isNull()` does not match NaN. Use `isnan` explicitly.
- `NOT IN` with subquery returning NULL returns no rows (null-aware anti join: `BroadcastHashJoin LeftAnti (null-aware)` in 3.x, still has quirks and is expensive: it may run as `BroadcastNestedLoopJoin` when not single-column). Prefer `NOT EXISTS` / left_anti if you don't need SQL `NOT IN` semantics.
- Empty string vs null: CSV `nullValue` default is empty string -> null for non-string columns, and (in PERMISSIVE mode) for strings the empty value is `null` by default as well (`emptyValue` option for writes). Check how your writer represents them.
- Aggregations: group by treats NULL as one group; `distinct` treats NULLs as equal; joins do not.
- `Delta` `NOT NULL` constraints and `CHECK` constraints fail the *write*, not later reads.
- `F.when` without `.otherwise` -> NULL; common source of unexpected nulls after `withColumn`.
- Cast failures: non-ANSI mode returns NULL silently; ANSI mode errors. Use `try_cast` to be explicit.

---

## 12. Type casting and data type conversions

```python
df = spark.createDataFrame([("42", "3.14", "2025-01-31", "2025-01-31 12:34:56", "true")],
                           "i STRING, d STRING, dt STRING, ts STRING, b STRING")

df.select(
    F.col("i").cast("int"),                       # also IntegerType()
    F.col("d").cast("decimal(10,2)"),
    F.col("dt").cast("date"),
    F.col("ts").cast("timestamp"),
    F.col("b").cast("boolean"),
    F.to_date("dt", "yyyy-MM-dd"),                # format-aware parsing
    F.to_timestamp("ts", "yyyy-MM-dd HH:mm:ss"),
    F.unix_timestamp("ts"),                       # string -> epoch seconds
    F.col("i").cast("long").cast("string"),
).show()
```

### ANSI mode (`spark.sql.ansi.enabled`)

| | ANSI off (default in 3.x) | ANSI on (**default in Spark 4.0**; opt-in for 3.x; Databricks SQL warehouses have ANSI on) |
|-|---|---|
| `CAST('abc' AS INT)` | NULL | error `CAST_INVALID_INPUT` |
| Integer overflow `INT_MAX + 1` | wraps around | error `ARITHMETIC_OVERFLOW` |
| Divide by zero | NULL | error `DIVIDE_BY_ZERO` |
| `array[10]` out of range | NULL | error (use `try_element_at` / `array[...]` with ANSI false) |
| Invalid date strings | NULL | error |
| Safe alternatives | n/a | `try_cast`, `try_add`, `try_divide`, `try_element_at`, `try_to_timestamp`, etc. |

`try_cast(col AS type)` exists in SQL (`F.expr("try_cast(x AS INT)")`) and `Column.try_cast` in 4.0 PySpark (verify in your version; use `F.expr` otherwise). Migration advice: when moving to 4.0 or serverless, grep for casts on dirty strings and convert to `try_cast`, then handle nulls explicitly. Silent-NULL pipelines become loud failures: treat that as a feature.

### Implicit casts and coercion

- Arithmetic between int and double -> double; int and decimal -> decimal; string + int under ANSI is an error but legacy mode coerces to double.
- Comparison of string with numeric: non-ANSI casts both to double (precision loss for long ids > 2^53, spurious matches!), ANSI casts string to numeric type. Always cast explicitly.
- Join keys with mismatched types: casts on one side can kill predicate pushdown and file skipping.

### Numeric types

| Spark type | Range / notes |
|------------|---------------|
| `ByteType` / `ShortType` / `IntegerType` / `LongType` | 8/16/32/64-bit signed |
| `FloatType` / `DoubleType` | IEEE 754; NaN, +/-Infinity allowed; NaN = NaN true in Spark comparisons (unlike IEEE) |
| `DecimalType(p, s)` | p <= 38; arithmetic result precision/scale follows rules; overflow -> NULL (non-ANSI) / error (ANSI). Use for money. `spark.sql.decimalOperations.allowPrecisionLoss` true by default |
| `StringType` / `VarcharType(n)` / `CharType(n)` | varchar/char only in table DDL; Spark 4.0 adds collations to StringType |

### Date/time

- `DateType` (days since epoch), `TimestampType` (microseconds UTC instant, displayed in session time zone `spark.sql.session.timeZone`, defaults to JVM tz; **set to UTC** in pipelines), `TimestampNTZType` (3.4+, no timezone, wall-clock).
- Parsing patterns use Java `DateTimeFormatter` letters (`yyyy-MM-dd HH:mm:ss.SSS`); legacy SimpleDateFormat behaviour via `spark.sql.legacy.timeParserPolicy=LEGACY`. Default `EXCEPTION` raises `SparkUpgradeException` when old/new parsers disagree.
- `unix_timestamp` returns seconds (long). Millis: `(F.col("ts").cast("double") * 1000).cast("long")` or `F.unix_millis("ts")` (3.1+).
- `to_utc_timestamp(ts, tz)` / `from_utc_timestamp(ts, tz)` shift wall clock; confusing for TimestampType because the display zone is also applied: reason via `TimestampNTZ` or compute in UTC.

```python
spark.conf.set("spark.sql.session.timeZone", "UTC")
df.select(F.date_format("ts", "yyyy-MM-dd'T'HH:mm:ssXXX"),
          F.date_trunc("hour", "ts"),
          F.datediff(F.current_date(), F.to_date("dt")),
          F.add_months("dt", 1))
```

### Casting complex types and JSON

```python
df.select(F.col("arr").cast("array<long>"))               # element cast
df.select(F.col("s").cast("struct<a:int,b:string>"))      # field-wise by position
F.to_json(F.struct("a", "b")); F.from_json("j", "a INT, b STRING"); F.schema_of_json(F.lit('{"a":1}'))
F.col("x").cast(BinaryType()); F.hex("b"); F.unhex("h"); F.base64("b")
```

### Pitfalls

- `cast("int")` on `"3.7"` string -> NULL in non-ANSI (not 3); cast to double first then int (truncates toward zero).
- Casting double to int truncates; `round()` first if needed. `F.round` uses HALF_UP; `F.bround` HALF_EVEN.
- Casting timestamp to long/double gives epoch seconds (with fractional micros for double).
- Booleans from strings accept `t, true, y, yes, 1` / `f, false, n, no, 0` (case-insensitive).
- Large longs in JSON/JavaScript or pandas floats lose precision: transport IDs as strings.

---

## 13. Working with complex types

### Arrays

```python
df = spark.createDataFrame([(1, [3, 1, 2], ["a", "b"]), (2, [], None)], "id INT, nums ARRAY<INT>, tags ARRAY<STRING>")

df.select(
    F.size("nums"),                              # NULL array -> -1 when spark.sql.legacy.sizeOfNull=true and ANSI off; NULL under ANSI
    F.array_contains("nums", 2),
    F.array_sort("nums"), F.sort_array("nums", asc=False),
    F.array_distinct("nums"), F.array_union("nums", F.array(F.lit(9))),
    F.array_intersect("nums", F.array(F.lit(1))), F.array_except("nums", F.array(F.lit(1))),
    F.array_max("nums"), F.array_min("nums"),
    F.slice("nums", 1, 2),                       # 1-based
    F.element_at("nums", -1),                    # 1-based; negative from end
    F.col("nums")[0],                            # 0-based getItem
    F.array_join("tags", ","),
    F.reverse("nums"), F.flatten(F.array("nums", "nums")),   # flatten: array<array<T>> -> array<T> (one level)
    F.array_position("nums", 2),                 # 1-based, 0 if absent
    F.arrays_zip("nums", "tags"),
)

# Higher-order functions (lambdas run in the JVM, no UDF): transform, filter, exists, forall, aggregate, zip_with
df.select(
    F.transform("nums", lambda x: x * 2).alias("dbl"),
    F.filter("nums", lambda x: x > 1).alias("gt1"),
    F.exists("nums", lambda x: x == 3).alias("has3"),
    F.forall("nums", lambda x: x > 0).alias("allpos"),
    F.aggregate("nums", F.lit(0), lambda acc, x: acc + x).alias("sum"),
)
# Spark SQL form
spark.sql("SELECT transform(nums, x -> x + 1), aggregate(nums, 0, (acc, x) -> acc + x) FROM t")
```

### Maps

```python
m = spark.createDataFrame([(1, {"a": 1, "b": 2})], "id INT, m MAP<STRING,INT>")
m.select(
    F.map_keys("m"), F.map_values("m"), F.size("m"),
    F.col("m")["a"],                     # missing key -> NULL (non-ANSI); ANSI: error for [] -> use try_element_at / element_at
    F.element_at("m", "a"),
    F.map_filter("m", lambda k, v: v > 1),
    F.transform_values("m", lambda k, v: v * 10),
    F.transform_keys("m", lambda k, v: F.upper(k)),
    F.map_concat("m", F.create_map(F.lit("c"), F.lit(3))),
    F.map_from_arrays(F.array(F.lit("x")), F.array(F.lit(1))),
    F.explode("m"),                      # -> columns key, value
)
```

Map keys cannot be NULL and **map type cannot be used as a grouping/join/equality key** (`MapType` not orderable; need `map_entries` or `to_json`); duplicate keys: `spark.sql.mapKeyDedupPolicy` = `EXCEPTION` (default) or `LAST_WIN`.

### Structs

```python
s = spark.createDataFrame([(1, ("NYC", "10001"))], "id INT, addr STRUCT<city:STRING, zip:STRING>")
s.select("addr.city", F.col("addr")["zip"], "addr.*")        # field access, star expansion
s.withColumn("addr", F.col("addr").withField("zip", F.lit("00000")))   # 3.1+
s.withColumn("addr", F.col("addr").dropFields("zip"))
s.select(F.struct("id", F.col("addr.city").alias("c")).alias("packed"))
s.select(F.to_json("addr"))
```

### Nested access cheat sheet

| Type | Access | Notes |
|------|--------|-------|
| Struct | `col.field`, `col["field"]`, `getField` | `s.*` expands |
| Array | `col[i]` (0-based), `element_at(col, n)` (1-based), `getItem` | out of range: NULL (non-ANSI) vs error (ANSI) |
| Map | `col["key"]`, `element_at(col, key)` | missing key NULL/ANSI error |
| Array of struct | `col.field` returns **array of field values** (automatic `GetArrayStructFields`) | `df.select("items.sku")` -> array<string> |

Nested column pruning (`spark.sql.optimizer.nestedSchemaPruning.enabled`) pushes `select("addr.city")` into Parquet/Delta so only that leaf column chunk is read; ORC nested pruning is on in newer versions (`spark.sql.optimizer.nestedPredicatePushdown.supportedFileSources` for filters).

### Semi-structured: VARIANT (Spark 4.0 / DBR 15.3+)

```sql
SELECT parse_json('{"a":1,"b":[1,2]}') AS v;
SELECT v:a::int, variant_get(v, '$.b[0]', 'int') FROM t;
```

VARIANT stores JSON-like data in a binary format with fast path access, avoiding repeated `from_json` parsing and rigid schemas. Prefer it for evolving payloads where schema-on-write is impractical.

---

## 14. Explode, flatten, and pivot

### Explode family

```python
d = spark.createDataFrame(
    [(1, ["a", "b"], {"x": 1}), (2, [], {}), (3, None, None)],
    "id INT, arr ARRAY<STRING>, m MAP<STRING,INT>")

d.select("id", F.explode("arr").alias("e"))              # drops rows with empty/NULL arrays (id 2, 3 disappear)
d.select("id", F.explode_outer("arr").alias("e"))        # keeps them with NULL
d.select("id", F.posexplode("arr").alias("pos", "e"))    # position + element
d.select("id", F.posexplode_outer("arr"))
d.select("id", F.explode("m"))                           # columns: key, value
d.select("id", F.inline(F.array(F.struct(F.lit(1).alias("a")))))     # explode array<struct> into columns
# SQL: lateral view
spark.sql("SELECT id, e FROM d LATERAL VIEW OUTER explode(arr) t AS e")
# SQL: set-returning function in FROM / LATERAL (3.x+)
spark.sql("SELECT d.id, e FROM d, LATERAL explode(d.arr) AS t(e)")
```

Gotchas:

- Only **one generator per select** in older syntax (multiple `explode` in a single select is an error in DataFrame API: `Only one generator allowed per select clause`). Chain selects or use `arrays_zip` + one explode, or `inline`.
- Exploding multiplies rows and **the other columns are replicated**: wide payload columns multiply memory/shuffle: select only needed columns beforehand.
- Skew: a few rows with million-element arrays create giant partitions; consider `repartition` after explode.
- `explode` on NULL/empty drops the parent row: use `*_outer` when the parent must survive.

```python
# explode two parallel arrays together
z = d.withColumn("z", F.explode(F.arrays_zip("arr", "arr")))   # fields named after columns (arr, arr -> use distinct names)
```

### Flatten

```python
# flatten(array<array<T>>) -> array<T>  (one level only)
spark.sql("SELECT flatten(array(array(1,2), array(3))) AS f")

# "flattening" structs: expand nested structs into columns
def flatten_struct(df):
    cols = []
    for f in df.schema.fields:
        if isinstance(f.dataType, StructType):
            for sub in f.dataType.fields:
                cols.append(F.col(f"{f.name}.{sub.name}").alias(f"{f.name}_{sub.name}"))
        else:
            cols.append(F.col(f.name))
    return df.select(cols)

# fully recursive flatten (structs only; arrays require explode decisions)
def flatten_all(df):
    while any(isinstance(f.dataType, StructType) for f in df.schema.fields):
        df = flatten_struct(df)
    return df
```

Two meanings of "flatten": the `flatten` function (array of arrays) and struct flattening (select `s.*`). Arrays of structs need explode first, then `s.*`.

### Pivot

```python
sales = spark.createDataFrame(
    [("US", "Q1", 10), ("US", "Q2", 20), ("EU", "Q1", 5), ("EU", "Q3", 7)], "region STRING, q STRING, amt INT")

sales.groupBy("region").pivot("q").sum("amt")                       # without values: extra job to find distinct values
sales.groupBy("region").pivot("q", ["Q1", "Q2", "Q3", "Q4"]).agg(F.sum("amt"))    # explicit values: no extra job, stable schema
```

```
+------+----+----+----+----+
|region|  Q1|  Q2|  Q3|  Q4|
+------+----+----+----+----+
|    US|  10|  20|null|null|
|    EU|   5|null|   7|null|
```

- Without explicit values Spark runs a distinct query to collect values, limited by `spark.sql.pivotMaxValues` (10000; exceeding raises an error). The result schema then depends on data (bad for pipelines): always pass values.
- Implementation: a single aggregation with `first/sum(CASE WHEN q = 'Q1' THEN amt END)` per value; cost grows linearly with pivot values (wide plans with thousands of values get slow; consider the long format).
- Missing combos produce NULL (use `.na.fill(0)`); multiple aggregates produce columns named `Q1_sum(amt)`; alias them.
- SQL: `SELECT * FROM sales PIVOT (SUM(amt) FOR q IN ('Q1','Q2','Q3'))`.

### Unpivot / melt

```python
sales_wide.unpivot(["region"], ["Q1", "Q2", "Q3"], "q", "amt")        # 3.4+ (alias melt)
# older: stack
sales_wide.selectExpr("region", "stack(3, 'Q1', Q1, 'Q2', Q2, 'Q3', Q3) AS (q, amt)")
```

SQL `UNPIVOT` (3.4+) drops NULL values by default (`EXCLUDE NULLS`); use `INCLUDE NULLS` to keep them. The DataFrame `unpivot` keeps NULLs (check your version).

---

# Deep-dive Q&A

**Q1 (Intermediate). What is the real difference between a DataFrame and a Dataset in Scala, and why is `ds.filter(_.amount > 100)` slower than `ds.filter($"amount" > 100)`?**

`DataFrame = Dataset[Row]`. With a typed lambda Catalyst cannot see inside the function. The plan gets `DeserializeToObject` (decode UnsafeRow into JVM `Order` objects), the user function, and `SerializeFromObject`. This blocks predicate pushdown into Parquet, can force reading all columns, and breaks whole-stage codegen continuity. With a Column expression the predicate is an `GreaterThan(amount, 100)` node that is pushed to the scan as `PushedFilters: [GreaterThan(amount,100.0)]` and evaluated on binary data.

**Q2 (Intermediate). `spark.read.csv(path, inferSchema=True)` vs explicit schema: list all the costs and risks of inference.**

An additional pass over the data (extra job before the real one; `samplingRatio` can reduce on JSON); non-deterministic schemas between runs as data varies (all-null column becomes string, `007` becomes int 7); inferred `double` vs `decimal` precision issues; schema drift undetected; no control over nullability; errors surface late. An explicit DDL schema skips the extra job, keeps types stable, and with `mode=FAILFAST` or a corrupt column gives data-quality feedback.

**Q3 (Intermediate). Why does `df.write.mode("overwrite").partitionBy("dt").parquet(path)` delete partitions not in `df`, and how do you avoid it?**

Default `spark.sql.sources.partitionOverwriteMode=static`: overwrite deletes everything under the path (or all partitions matching the static partition spec) before writing. Use `dynamic` mode to overwrite only the partitions present in the output, or Delta's `replaceWhere` for an explicit, validated predicate. With `insertInto` + dynamic mode, also overwrites only touched partitions. Dynamic mode on plain files is not atomic; Delta commit is.

**Q4 (Advanced). Explain why `a.join(b, a.k == b.k)` followed by `select("k")` fails but `a.join(b, "k")` doesn't. What does the optimizer do with the duplicate attribute?**

With an expression join, the output has two attributes both named `k` with distinct expression ids (`k#10`, `k#25`); resolving the string `"k"` is ambiguous. `USING`/list join produces a *merged* output: for inner joins a single `k` (coalesced or taken from the left), for full outer a `coalesce(a.k, b.k)`. This also changes semantics for `select("*")` and for outer joins (left key is null where only right matched unless using USING).

**Q5 (Advanced). `df.filter(~F.col("cid").isin(blocked_list))` returns zero rows even though many cids are not blocked. Why?**

`blocked_list` contains `None`. `x NOT IN (1, 2, NULL)` evaluates to `NOT (x=1 OR x=2 OR x=NULL)` = NOT(NULL) = NULL for non-matching x, so the filter rejects everything. Remove nulls from the list or use `left_anti`/`NOT EXISTS` which have set-membership semantics ignoring null on the build side.

**Q6 (Intermediate). Difference between `union`, `unionByName`, `unionAll`; when does `union` silently corrupt data?**

`unionAll` is an alias of `union` (both UNION ALL, positional). When column orders differ but types are compatible (e.g. both strings), values land under the wrong names with no error. `unionByName` resolves by name; with `allowMissingColumns=True` missing columns are null-filled. Use `unionByName` as the default and check types after.

**Q7 (Advanced). A left join with a WHERE on the right table's column loses left rows. Explain at the plan level.**

`WHERE right.col = 2025` is a null-rejecting predicate over the right side. Catalyst's `EliminateOuterJoin` rule sees that rows with null right columns cannot satisfy the predicate and rewrites `LeftOuter` to `Inner`, so unmatched left rows are dropped (and enables more pushdown). To keep outer semantics put the condition into the ON clause or pre-filter the right DataFrame. The plan shows `Join Inner` instead of `LeftOuter`.

**Q8 (Intermediate). What are the output differences between `explode`, `explode_outer`, `posexplode`, and `inline`?**

`explode` produces one row per element and drops rows whose array/map is NULL or empty. `explode_outer` keeps those as a single row with NULL. `posexplode` adds the 0-based position column `pos`. For maps, explode yields `key`, `value` columns. `inline` explodes an array of structs into one column per field (and `inline_outer`).

**Q9 (Advanced). `groupBy().pivot("status").count()` is suddenly slow and its output columns changed overnight. Why, and what is the fix?**

Without explicit values Spark first runs a job to collect distinct `status` values, so a new status adds a column (schema drift) and a high-cardinality pivot column (e.g. a bad record with free text) makes thousands of columns and an enormous plan (each pivot value = a conditional aggregate), hitting `spark.sql.pivotMaxValues`. Fix: pass the expected values list explicitly (and handle unknowns by grouping them as "other" before pivoting), or keep data in long format.

**Q10 (Intermediate). What does `df.cache()` followed by `df.createOrReplaceTempView("v")` and a SQL query on `v` do?**

The cache is keyed by the analyzed logical plan, so `spark.sql("select * from v")` that expands to the same plan matches the `InMemoryRelation` and reads from memory (`InMemoryTableScan`). Subtle: if the SQL adds a different projection/filter prior to matching, Spark's `CacheManager` can still reuse cached data for matching sub-plans (plan fragment match) but not for semantically different upstream plans. Dropping the view does not unpersist the data.

**Q11 (Advanced). A Parquet read fails with `SparkUpgradeException: ... reading dates before 1582-10-15 or timestamps before 1900-01-01 ... from Parquet files can be ambiguous`. What is happening and what are the options?**

Spark 3.0 switched from the hybrid Julian/Gregorian calendar to Proleptic Gregorian. Files written by Spark 2.x/Hive with ancient dates are ambiguous. Config `spark.sql.parquet.datetimeRebaseModeInRead` is `EXCEPTION` by default. Choose `CORRECTED` (read as written, Proleptic) if the files were written by Spark 3+ or the values are "correct", or `LEGACY` (rebase from hybrid calendar) if files came from Spark 2.x/Hive. Per-read: `.option("datetimeRebaseMode", "CORRECTED")`. The write-side equivalent is `datetimeRebaseModeInWrite`.

**Q12 (Advanced). Why can `df.write.mode("overwrite").parquet(p)` where `df` reads from `p` lose data, and why is Delta immune?**

Overwrite deletes the target during job setup (before tasks finish reading input lazily from the same location); files disappear mid-read or the listing used for the plan points to deleted files (`FileNotFoundException`). Plain file sources have no snapshot isolation. Delta reads a specific snapshot version from the log and writes new files; the old files stay until `VACUUM`, and the commit atomically switches the log. Workaround for plain files: write to a temp location then swap, or `.cache()`/`checkpoint()` and trigger an action first (brittle).

**Q13 (Advanced). How do `insertInto` and `saveAsTable(append)` differ in column matching and why does that matter?**

`insertInto` resolves **by position** ignoring names (types are cast or errored depending on ANSI/store assignment policy `spark.sql.storeAssignmentPolicy` = ANSI default); a reordered DataFrame silently writes values to the wrong columns. `saveAsTable` into an existing table with `append` resolves by name for modern table sources, and `DataFrameWriterV2.append()` is by name as well. SQL `INSERT INTO ... BY NAME` exists in newer runtimes. Defensive coding: `df.select(*table_columns)` before write or use `writeTo(...).append()`.

**Q14 (Intermediate). `df.na.fill(0)` did not fill a column. Why?**

`fill` with a numeric value only affects numeric columns; a string column containing nulls or a numeric stored as string is ignored. Use the dict form with correctly typed values, or `coalesce(col, lit(...))`.

**Q15 (Advanced). Explain how a left-anti join differs from `NOT IN` and `NOT EXISTS` when the right side contains NULL keys.**

`left_anti` and `NOT EXISTS` ignore null right keys (a null key can never equal anything, so no match found; left row kept). `NOT IN (subquery)` is null-aware: if the subquery returns any NULL, comparison becomes unknown for all non-matching rows -> no rows returned. Spark implements `NOT IN` with a null-aware anti join (supports only single-column case efficiently; multi-column falls back to nested loop and can be catastrophic at scale). Prefer `NOT EXISTS` unless you truly want SQL null semantics.

**Q16 (Intermediate). When are CSV and JSON reads splittable, and why does it matter?**

Uncompressed CSV and JSON Lines are splittable (task per ~128 MB split, record boundaries resolved by scanning to next newline). gzip is not splittable, so a single 20 GB `.csv.gz` is read by one task (hours). `multiLine=true` disables splitting too (the parser needs the whole document). bzip2 and (with Hadoop codecs) lzo+index are splittable. Fix: re-ingest into Parquet/Delta once, or split upstream into multiple files of ~128 MB-1 GB compressed.

**Q17 (Advanced). You have a DataFrame with 100 columns and need to apply the same transformation to 60 of them. Compare a `for` loop of `withColumn` to a single `select`. Which one is better and why does it matter for plan size?**

Each `withColumn` adds a `Project` node over the previous one; Catalyst collapses adjacent projects (`CollapseProject`), but analysis cost is roughly quadratic in the number of projections (re-resolving expression trees) and the driver can spend minutes or hit `StackOverflowError` with hundreds. A single `select` (or `withColumns` in 3.3+) builds one projection. Both produce equivalent optimised plans in the end; the difference is driver-side analysis time and memory.

**Q18 (Intermediate). What does `df.dropDuplicates(["k"])` keep, and is it deterministic?**

It keeps an arbitrary row per key (implemented as `first()` aggregate over each key), not deterministic across runs after shuffles. For deterministic dedup use a window: `row_number() over (partition by k order by updated_at desc)` and filter `rn = 1` (Module 03), or `max_by`/`min_by` aggregates.

**Q19 (Advanced). `select` on an array-of-struct column `items.sku` returns `array<string>`. How do you get one row per sku with the order id?**

`df.select("order_id", F.explode("items").alias("it")).select("order_id", "it.sku", "it.qty")`. Or `F.inline("items")` to explode and expand struct fields in one step. Remember `explode` drops orders with empty `items`; use `explode_outer`/`inline_outer` to keep them.

# Worked examples

## Example 1: Robust ingestion of dirty CSV into Delta with quarantine

```python
from pyspark.sql import functions as F
from pyspark.sql.types import *

schema = StructType([
    StructField("order_id", LongType()),
    StructField("customer_id", StringType()),
    StructField("amount", StringType()),          # land as string; cast safely later
    StructField("order_ts", StringType()),
    StructField("_corrupt", StringType()),
])

raw = (spark.read.schema(schema)
       .option("header", True)
       .option("mode", "PERMISSIVE")
       .option("columnNameOfCorruptRecord", "_corrupt")
       .csv("/Volumes/main/landing/orders/2025-01-31/")
       .select("*", F.col("_metadata.file_path").alias("src_file"))
       .cache())                                  # needed: _corrupt queries on raw files are restricted

typed = (raw
    .withColumn("amount_d",  F.expr("try_cast(amount AS DECIMAL(18,2))"))
    .withColumn("order_ts_t", F.expr("try_to_timestamp(order_ts, 'yyyy-MM-dd HH:mm:ss')"))
    .withColumn("is_bad", F.col("_corrupt").isNotNull()
                          | F.col("order_id").isNull()
                          | F.col("amount_d").isNull()
                          | F.col("order_ts_t").isNull()))

good = (typed.filter(~F.col("is_bad"))
        .select("order_id", "customer_id", F.col("amount_d").alias("amount"),
                F.col("order_ts_t").alias("order_ts"), "src_file"))
bad  = typed.filter("is_bad").select("src_file", "_corrupt", "order_id", "amount", "order_ts")

good.writeTo("main.silver.orders").append()
bad.write.mode("append").saveAsTable("main.quarantine.orders_rejects")
raw.unpersist()
```

Under the hood: the explicit schema avoids an inference job; PERMISSIVE keeps malformed rows and fills `_corrupt`; `try_cast` returns NULL rather than aborting under ANSI; the cache prevents scanning the CSV twice for good and bad branches (and satisfies the corrupt-column restriction); `writeTo.append` resolves columns by name. Two writes mean two jobs; the cached relation is read by both. In production prefer Auto Loader with `rescuedDataColumn` for incremental ingestion (Module 10).

## Example 2: Correct, null-safe incremental dimension join and anti-join validation

```python
orders = spark.table("main.silver.orders")                  # 500M rows
cust   = spark.table("main.silver.customers")               # 20M rows, key customer_id, many columns

# 1. Validate dimension uniqueness: otherwise the join inflates revenue.
dup = cust.groupBy("customer_id").count().filter("count > 1")
assert dup.isEmpty(), "customers not unique on key"

# 2. Join only the needed columns; cast keys to one type
cust_slim = cust.select(F.col("customer_id").cast("string").alias("customer_id"), "segment", "country")
enriched = (orders.withColumn("customer_id", F.col("customer_id").cast("string"))
            .join(cust_slim, "customer_id", "left"))

# 3. Orphans: orders whose customer is missing (null-safe anti join; keeps null customer_ids as orphans)
orphans = orders.join(cust_slim, "customer_id", "left_anti")

# 4. Reconcile
assert enriched.count() == orders.count()                    # no fan-out
enriched.explain("formatted")
```

Under the hood: the left join `Exchange`s both sides on `customer_id` (SMJ) or AQE promotes `cust_slim` to a broadcast if the runtime size is below the threshold (20M rows x 3 narrow columns is likely > 10 MB, so SMJ). Pruning to three columns cuts shuffle volume dramatically (Parquet column pruning + `Project` pushdown). The anti join is an `LeftAnti` SMJ/BHJ. The count assertions are separate jobs: in production compute them as metrics inside a single action (e.g. `agg(count(*), ...)`) or on cached data to avoid repeated scans.

## Example 3: Parsing nested JSON events into relational tables

```python
events_schema = """
  event_id STRING, user STRUCT<id: BIGINT, email: STRING>,
  items ARRAY<STRUCT<sku: STRING, qty: INT, price: DECIMAL(10,2)>>,
  attrs MAP<STRING, STRING>, ts TIMESTAMP
"""
ev = spark.read.schema(events_schema).json("/data/events/")

# header table: flatten struct, keep map as is
hdr = ev.select("event_id", "user.id", "user.email", "ts", "attrs")

# line items: explode array of structs; keep orders with no items using inline_outer
items = ev.select("event_id", F.inline_outer("items"))              # columns: sku, qty, price
items = items.withColumn("line_total", F.col("qty") * F.col("price"))

# attributes: pivot a bounded set of keys
attrs = ev.select("event_id", F.explode_outer("attrs").alias("k", "v")) \
          .groupBy("event_id").pivot("k", ["utm_source", "utm_medium", "device"]).agg(F.first("v"))

# total per event with higher-order function, no explode needed
tot = ev.select("event_id",
    F.aggregate("items", F.lit(0).cast("decimal(18,2)"),
                lambda acc, x: acc + x.qty * x.price).alias("total"))
```

Under the hood: the schema-driven JSON reader skips inference; `inline_outer` generates rows via a `Generate` node (outer=true preserves childless parents); pivoting with explicit values compiles into one aggregation with conditional `first`; the `aggregate` lambda is a `ArrayAggregate` expression evaluated in codegen, avoiding a shuffle (compared with explode + groupBy). The `ev` DataFrame is scanned three times: cache it (`MEMORY_AND_DISK`) or write it to Delta once if reused.

# Cheat sheet

| Task | API / Config | Notes |
|------|--------------|-------|
| Explicit schema | `spark.read.schema("a INT, b STRING")` | Avoids inference job |
| Parse mode | `.option("mode","PERMISSIVE"/"DROPMALFORMED"/"FAILFAST")` | + `columnNameOfCorruptRecord` |
| Save modes | `append`, `overwrite`, `ignore`, `errorifexists` (default) | |
| Dynamic overwrite | `spark.sql.sources.partitionOverwriteMode=dynamic` | Default `static` |
| Delta predicate overwrite | `.option("replaceWhere", "dt = '2025-01-01'")` | Atomic |
| Modern writer | `df.writeTo("c.s.t").append()/createOrReplace()` | By-name |
| Positional insert | `df.write.insertInto(t)` | By position! |
| File size | `maxRecordsPerFile`; `repartition(n, col)` | |
| Temp views | `createOrReplaceTempView`, `createOrReplaceGlobalTempView` (`global_temp.`) | |
| Joins | inner, left, right, full, left_semi, left_anti, cross | Hints: broadcast, merge, shuffle_hash |
| Null-safe equality | `eqNullSafe`, SQL `<=>` | |
| Union | `unionByName(allowMissingColumns=True)` | Positional `union` is dangerous |
| Set ops | `intersect`, `subtract`, `exceptAll`, `intersectAll` | |
| Nulls | `na.fill/drop/replace`, `coalesce`, `isNull`, `nullif` | |
| ANSI | `spark.sql.ansi.enabled` (default true in 4.0) | `try_cast`, `try_divide` |
| Time zone | `spark.sql.session.timeZone` | Set to UTC |
| Arrays | `explode`, `explode_outer`, `posexplode`, `transform`, `filter`, `aggregate`, `array_*` | |
| Struct fields | `withField`, `dropFields`, `s.*` | 3.1+ |
| Pivot | `groupBy().pivot(col, values).agg()` | `spark.sql.pivotMaxValues`=10000 |
| Unpivot | `df.unpivot(ids, values, name, valueName)` | 3.4+ |
| Parquet rebase | `spark.sql.parquet.datetimeRebaseModeInRead` | EXCEPTION default |
| Case sensitivity | `spark.sql.caseSensitive` | false |
| Source metadata | `_metadata.file_path` | Replaces `input_file_name()` |
| Map dup keys | `spark.sql.mapKeyDedupPolicy` | EXCEPTION |
| File splitting | `spark.sql.files.maxPartitionBytes` | 128 MiB |
| Ignore bad files | `spark.sql.files.ignoreCorruptFiles` | false |

# Quiz

**1.** Which statement is true about `df.write.mode("overwrite").partitionBy("dt").parquet(p)` with default settings?
A. Only partitions in `df` are replaced  B. The whole target path is replaced  C. It appends  D. It fails if the path exists

**2.** `a.join(b, "k", "left_anti")` where `b.k` contains NULLs returns:
A. No rows  B. Rows of `a` with no equal key in `b`, including those with null `k`  C. Rows with nulls only  D. An error

**3.** What does `F.explode("arr")` do to a row where `arr` is an empty array?
A. Keeps it with NULL  B. Drops the row  C. Raises error  D. Returns one row with `[]`

**4.** Which is not splittable?
A. Uncompressed JSON Lines  B. Parquet  C. Gzip-compressed CSV  D. Uncompressed CSV

**5.** In ANSI mode, `CAST('abc' AS INT)` returns:
A. NULL  B. 0  C. An error  D. -1

**6.** `df.write.insertInto("t")` matches columns:
A. By name  B. By position  C. By type  D. Randomly

**7.** Best way to compare `df1` and `df2` for equality including duplicates:
A. `df1.subtract(df2)`  B. `df1.exceptAll(df2)` both directions  C. `df1.union(df2)`  D. `df1 == df2`

**8.** `groupBy("r").pivot("q").sum("v")` without explicit values:
A. Does not scan data  B. Runs an extra job to discover distinct values  C. Always uses 10 values  D. Is a narrow transformation

**9.** Scope of `createGlobalTempView("v")`:
A. One session  B. All sessions in the same application, under `global_temp`  C. All applications  D. Persisted to metastore

**10.** Which Dataset operation prevents predicate pushdown?
A. `filter($"amount" > 100)`  B. `filter(o => o.amount > 100)`  C. `where("amount > 100")`  D. `select("amount")`

## Answers

<details>
<summary>Show answers</summary>

1. **B**. Default `partitionOverwriteMode=static` deletes the whole target before writing.
2. **B**. Anti join keeps left rows without a match; null keys never match so they are kept.
3. **B**. `explode` drops empty/NULL arrays; use `explode_outer` to keep them.
4. **C**. Gzip is not splittable (Parquet is split by row groups, so it is not "unsplittable").
5. **C**. ANSI mode raises `CAST_INVALID_INPUT`; use `try_cast` for NULL.
6. **B**. `insertInto` is positional.
7. **B**. `exceptAll` in both directions respects duplicate counts.
8. **B**. A distinct-values job runs first; pass explicit values to avoid it.
9. **B**. Global temp views are application-wide under the `global_temp` database.
10. **B**. A typed lambda is opaque to Catalyst so it cannot be pushed to the scan.

</details>

# Scenario-based problems

## Scenario 1 (coding): Overwriting a daily partition destroys history

**Situation.** A nightly job recomputes yesterday's data and writes `df.write.mode("overwrite").partitionBy("dt").parquet("s3://lake/gold/daily_sales")`. After a re-run for one day, 3 years of history disappeared. The table is plain Parquet (not Delta) consumed by external readers. Volume: ~2 GB/day, 3 years of data.

Starter code:

```python
df = compute_sales(spark, run_date)             # one dt only
df.write.mode("overwrite").partitionBy("dt").parquet("s3://lake/gold/daily_sales")
```

**Task.** Fix it so only `dt = run_date` is replaced, safely re-runnable, then say what you would change long-term.

<details>
<summary>Solution</summary>

**Cause.** `partitionOverwriteMode=static` (default): overwrite wipes the entire target path.

**Fix 1 (minimal):**

```python
spark.conf.set("spark.sql.sources.partitionOverwriteMode", "dynamic")
(compute_sales(spark, run_date)
   .repartition(4)                       # ~ 512 MB files: 2 GB/day
   .write.mode("overwrite")
   .partitionBy("dt")
   .parquet("s3://lake/gold/daily_sales"))
```

With dynamic mode only partitions that appear in the DataFrame are replaced; idempotent for the same `run_date`. Caveat: S3 + Hadoop committer is non-atomic: readers may see a partial partition during commit; consider an S3-aware committer.

**Fix 2 (long-term): move to Delta** and use `replaceWhere` for atomic, validated overwrites:

```python
(df.write.format("delta").mode("overwrite")
   .option("replaceWhere", f"dt = '{run_date}'")
   .saveAsTable("main.gold.daily_sales"))
```

`replaceWhere` fails if the DataFrame contains rows outside the predicate (guarding against mistakes), readers get snapshot isolation, and history is recoverable by time travel (`RESTORE`). Also add a guard: assert `df.filter(F.col("dt") != run_date).isEmpty()`.

</details>

## Scenario 2 (coding): Revenue doubled after adding a customer attribute

**Situation.** An analyst joined `orders` (120M rows) to `customer_contacts` to add `email`, and daily revenue doubled. `customer_contacts` has one row per (customer, contact_type).

Starter code:

```python
enriched = orders.join(contacts, "customer_id", "left")
enriched.groupBy("dt").agg(F.sum("amount")).show()
```

**Task.** Diagnose and fix with a deterministic rule (primary contact preferred, otherwise most recently updated), without exploding the shuffle.

<details>
<summary>Solution</summary>

**Diagnosis.** Many-to-one assumption violated: contacts has multiple rows per customer, so each order is duplicated per contact. Confirm: `contacts.groupBy("customer_id").count().filter("count > 1").count()` and compare `enriched.count()` with `orders.count()`.

**Fix.** Reduce the dimension to one row per key *before* the join using a window ranking (deterministic ordering) or `max_by`:

```python
from pyspark.sql import Window

w = Window.partitionBy("customer_id").orderBy(
        F.when(F.col("contact_type") == "primary", 0).otherwise(1),
        F.col("updated_at").desc(),
        F.col("contact_id"))                       # final tiebreaker for determinism

contact1 = (contacts.withColumn("rn", F.row_number().over(w))
            .filter("rn = 1").select("customer_id", "email"))

enriched = orders.join(contact1, "customer_id", "left")
assert enriched.count() == orders.count()          # in prod: as a data-quality check
```

Alternative without window: `contacts.groupBy("customer_id").agg(F.max_by("email", F.struct(...)))` using a struct ordering key. Add a uniqueness test on the dimension in the pipeline so fan-out fails fast. The window on contacts (small relative to orders) shuffles only the dimension.

</details>

## Scenario 3: Pipeline silently produced NULLs after a Spark 4 / ANSI upgrade

**Situation.** After moving a pipeline to a runtime where ANSI mode is on, a job that loaded vendor files fails with `CAST_INVALID_INPUT` at 02:00; previously it ran for two years. Some vendor rows carry `"N/A"` in a numeric column; the downstream dashboards had been ignoring those rows through NULL.

**Task.** Decide how to handle it without turning off ANSI globally, and what the data-quality implication is.

<details>
<summary>Solution</summary>

Old behaviour: non-ANSI cast returned NULL silently, so bad values vanished from aggregates (sums skipped them) with no signal. ANSI correctly surfaces them. Options:

1. Keep ANSI on and make intent explicit with `try_cast`, plus quarantine:

```python
parsed = df.withColumn("qty_i", F.expr("try_cast(qty AS INT)"))
bad = parsed.filter(F.col("qty").isNotNull() & F.col("qty_i").isNull())
bad.write.mode("append").saveAsTable("main.quarantine.vendor_qty")
good = parsed.filter(~(F.col("qty").isNotNull() & F.col("qty_i").isNull()))
```

2. Use `na.replace(["N/A", "NA", ""], None, "qty")` before casting for known sentinels.
3. Emit a metric (count of rejected values) and alert on threshold: this is the data-quality outcome the old behaviour hid.

Avoid `spark.sql.ansi.enabled=false` as a blanket fix: it re-enables overflow wraparound and silent NULLs. If you must as a stopgap, scope it to that job and file a ticket.

</details>

## Scenario 4: Pivot job produces 8,000 columns and runs out of memory

**Situation.** A report pivots `event_name` (free-text names from client SDKs, about 8,000 distinct values over a month) by user: `df.groupBy("user_id").pivot("event_name").count()`, 600M rows. The driver runs a distinct query first, the plan is huge, and the job fails with driver OOM / stage never starts.

**Task.** Propose a design that yields a usable result.

<details>
<summary>Solution</summary>

A pivot with N values compiles into N conditional aggregates per group; N = 8,000 creates a massive expression tree (code generation limits fall back to interpreted mode), a wide intermediate row, and a nondeterministic schema. Redesign:

1. Keep long format: `groupBy("user_id", "event_name").count()`; store as a narrow table (user_id, event_name, cnt). Downstream consumers filter or pivot a **small** subset.
2. If a wide feature table is required for ML, restrict to the top-K events (e.g. 200) found in a governed lookup table and pass them explicitly:

```python
top = [r[0] for r in (df.groupBy("event_name").count().orderBy(F.desc("count")).limit(200).collect())]
wide = (df.withColumn("event_name", F.when(F.col("event_name").isin(top), F.col("event_name")).otherwise("other"))
          .groupBy("user_id").pivot("event_name", top + ["other"]).count().na.fill(0))
```

3. Alternative sparse representation: `groupBy("user_id").agg(F.map_from_entries(F.collect_list(F.struct("event_name", "cnt"))))` as a map column, or a sparse vector for MLlib.

Operationally: pass explicit values to eliminate the discovery job, aggregate first (long) then pivot (small), and set the driver size modestly rather than raising `spark.sql.pivotMaxValues`.

</details>

## Scenario 5: Cross-engine date shifts in Parquet

**Situation.** Historical Parquet files produced years ago by Spark 2.4/Hive contain birth dates before 1582 and 1900-era timestamps. Reading them in Spark 3.5 raises `SparkUpgradeException`; a quick fix (`CORRECTED`) makes the job pass but analysts report 10-day shifts for some old dates compared with the source system.

**Task.** Explain and give the right procedure.

<details>
<summary>Solution</summary>

Spark 2.x/Hive wrote dates using the hybrid Julian+Gregorian calendar; Spark 3 uses Proleptic Gregorian. Dates before 1582-10-15 differ by up to ~10 days between the calendars. `CORRECTED` reads the stored day numbers as Proleptic dates *without* conversion, which is right for files written by Spark 3+ but wrong for legacy-written files; `LEGACY` rebases hybrid -> Proleptic, which preserves the intended calendar date for Spark 2.x/Hive files.

Procedure: identify the writer from the Parquet footer metadata (the `org.apache.spark.version` key; files written by Spark 2.x or Hive are the ambiguous ones); read those files with `datetimeRebaseModeInRead=LEGACY`, rewrite them once with Spark 3+ (`datetimeRebaseModeInWrite=CORRECTED`), then read the rewritten copy normally. Verify by spot-checking a known early date against the source system.

</details>

# References

- Spark SQL, DataFrames and Datasets Guide: https://spark.apache.org/docs/latest/sql-programming-guide.html
- Data Sources (generic load/save, CSV, JSON, Parquet, ORC, Avro, JDBC): https://spark.apache.org/docs/latest/sql-data-sources.html
- Spark SQL reference (ANSI compliance, data types, null semantics, functions): https://spark.apache.org/docs/latest/sql-ref.html
- ANSI compliance: https://spark.apache.org/docs/latest/sql-ref-ansi-compliance.html
- Migration guide (3.x to 4.0 behaviour changes): https://spark.apache.org/docs/latest/sql-migration-guide.html
- PySpark API reference: https://spark.apache.org/docs/latest/api/python/index.html
- Spark SQL built-in functions: https://spark.apache.org/docs/latest/api/sql/index.html
- Databricks docs home: https://docs.databricks.com/
- Delta Lake documentation: https://docs.delta.io/
- Paper: Armbrust et al., "Spark SQL: Relational Data Processing in Spark" (SIGMOD 2015).
- Books: Chambers & Zaharia, *Spark: The Definitive Guide*; Damji et al., *Learning Spark, 2nd ed.*; Karau & Warren, *High Performance Spark*.
