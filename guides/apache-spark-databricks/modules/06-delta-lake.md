# Module 06 — Delta Lake

> **TLDR:** Delta Lake turns Parquet files on object storage into ACID tables with an ordered transaction log, and getting good results from it in production comes down to how you handle MERGE, retention, file layout and concurrent writers.

## What you'll be able to do

- Explain how Delta provides ACID transactions on object storage using an ordered, atomic transaction log and optimistic concurrency control.
- Read a `_delta_log` directory by hand: commits, checkpoints, `add`/`remove`/`metaData`/`protocol` actions.
- Write correct and efficient `MERGE`, `UPDATE`, `DELETE` and `replaceWhere`/dynamic-overwrite logic, and predict conflict behaviour between concurrent writers.
- Control schema enforcement and evolution (`mergeSchema`, `overwriteSchema`, `spark.databricks.delta.schema.autoMerge.enabled`, column mapping).
- Use time travel, `RESTORE`, `VACUUM`, `OPTIMIZE`, Z-order, liquid clustering, deletion vectors and Change Data Feed, and know the retention interactions among them.
- Compare Delta, Iceberg and Hudi, and describe Delta Sharing and Delta Live Tables (Lakeflow Declarative Pipelines) at an architectural level.

**Prerequisites:** Modules 02-05 (DataFrame I/O, SQL, shuffles, file layout and pushdown). Module 07 (streaming) is helpful for the CDF and streaming-read sections.

> Version note: Delta Lake OSS releases (3.x, 4.x) and Databricks Runtime (DBR) evolve independently. Features such as liquid clustering, deletion vectors, row tracking, type widening and Unity Catalog managed tables are generally available earlier on Databricks than in OSS. Where behaviour differs, this page says so; always check the release notes of your exact version.

---

## 1. Delta Lake overview — ACID on object storage

### The problem

Object stores (S3, ADLS Gen2, GCS) offer immutable objects, cheap storage and (now) strong read-after-write consistency, but no multi-object atomicity, no efficient directory rename on S3, and no isolation. A plain Parquet "table" is a directory listing, which means:

- A job that fails midway leaves partial output visible to readers.
- Concurrent readers see a half-written overwrite.
- Concurrent writers clobber each other.
- Schema drift goes unnoticed; listing millions of files is slow; there is no way to delete/update rows without rewriting directories by hand.

### What Delta adds

Delta Lake is an open table format and storage layer: Parquet data files plus a transaction log (`_delta_log/`) that defines which files make up each version of the table.

| Property | How Delta provides it |
|---|---|
| **Atomicity** | A commit is a single log file (`000...N.json`) written atomically (put-if-absent). Data files written before the commit are invisible until the log entry exists. |
| **Consistency** | Schema enforcement, `CHECK` constraints, `NOT NULL`, protocol versioning. |
| **Isolation** | Snapshot isolation for readers; optimistic concurrency control with conflict detection for writers; configurable isolation level (`WriteSerializable` is the documented default, `Serializable` is stricter). |
| **Durability** | Data and log live in durable object storage. |
| Extras | Time travel, `MERGE`, CDF, streaming source/sink with exactly-once, data skipping with per-file statistics, compaction, clustering. |

```
          readers                      writers
             |                            |
   read _last_checkpoint + JSON tail      |   1. write new Parquet files (invisible)
   = consistent snapshot version N        |   2. validate against commits since read version
             |                            |   3. atomically create N+1.json  (put-if-absent)
             v                            v        -> fail => conflict check / retry / abort
        +-------------------- object storage ---------------------+
        |  part-0001.parquet ... | _delta_log/0000..0N.json,ckpt  |
        +--------------------------------------------------------+
```

### The one-sentence mental model

**A Delta table is its log, not its directory.** Each Parquet file is immutable. The table at version N is "the set of files the log says are live at N". Nearly everything else follows from this. Writes can be atomic because they only add one log file. Old versions can be read because the old files are still on disk. `VACUUM` is dangerous because it deletes files that old versions still need. `UPDATE` is expensive because it rewrites whole immutable files. Concurrency is optimistic because two writers race to create the same next log file. If you keep this model in mind, most Delta behaviour is predictable rather than something to memorise.

### Atomic commit on different stores

Atomic "create if not exists" is the primitive. S3 historically lacked it (S3 now supports conditional writes, which recent Delta versions can use). Open-source Delta on S3 therefore historically required a **LogStore** implementation using DynamoDB for multi-cluster writes (`S3DynamoDBLogStore`); single-cluster writes on S3 were safe with the default LogStore. ADLS Gen2, GCS and HDFS provide atomic rename/create semantics natively. On Databricks, the commit coordination is handled by the platform (and Unity Catalog managed tables use catalog-managed coordination in newer releases; check the docs for the current status). Treat "multi-cluster concurrent writes to S3 from OSS Spark" as something you must configure explicitly.

### Where Delta fits

Delta is the default table format on Databricks and the storage layer of the medallion architecture. Hot spots in production: small-file management, concurrent writes/conflicts, retention settings (`VACUUM` vs time travel vs CDF vs streaming), and layout (partitioning vs clustering).

---

## 2. Delta table format — the transaction log

### Directory layout

```
/lake/sales/orders/
  _delta_log/
    00000000000000000000.json          # version 0
    00000000000000000001.json
    ...
    00000000000000000010.checkpoint.parquet     # checkpoint at v10 (single-part)
    00000000000000000020.checkpoint.<uuid>.json # v2 checkpoint "UUID-named" (with checkpointPolicy v2) - optional
    _last_checkpoint                    # JSON pointer to the latest checkpoint
    _commits/                           # present for catalog-managed / coordinated commits
  _change_data/                         # CDF files (only if CDF enabled and changes recorded)
  order_date=2025-06-01/part-00000-<uuid>-c000.snappy.parquet
  part-00001-<uuid>-c000.zstd.parquet   # unpartitioned layout (liquid clustering has no partition dirs)
```

Names in the log are zero-padded 20-digit version numbers.

### Actions in a commit

Each JSON commit file is newline-delimited JSON; each line is one **action**:

| Action | Meaning |
|---|---|
| `metaData` | Table id, schema (`schemaString`), partition columns, `configuration` (properties), `createdTime`. Appears in version 0 and whenever schema/properties change. |
| `protocol` | `minReaderVersion`, `minWriterVersion`, plus `readerFeatures` / `writerFeatures` (table features, reader v3 / writer v7). Increasing the protocol is mostly irreversible and can lock out older clients. |
| `add` | A data file now part of the table: `path`, `partitionValues`, `size`, `modificationTime`, `dataChange`, `stats` (JSON: `numRecords`, `minValues`, `maxValues`, `nullCount`), optional `tags`, `deletionVector`, `baseRowId`/`defaultRowCommitVersion`, `clusteringProvider`. |
| `remove` | A file logically removed (tombstone): `path`, `deletionTimestamp`, `dataChange`. The physical file stays until `VACUUM`. |
| `cdc` | A change-data file written for CDF (under `_change_data`). |
| `txn` | Application transaction id (`appId`, `version`) used for idempotent writes (`txnAppId`/`txnVersion`) and by streaming sinks. |
| `commitInfo` | Operation name (`WRITE`, `MERGE`, `OPTIMIZE`...), parameters, `readVersion`, `isolationLevel`, `isBlindAppend`, `operationMetrics`, user, cluster. Source for `DESCRIBE HISTORY`. |
| `domainMetadata` | Domain-specific metadata (e.g. clustering columns for liquid clustering). |

Example commit (abridged):

```json
{"commitInfo":{"timestamp":1750000000000,"operation":"MERGE","operationParameters":{"predicate":"[\"(t.id = s.id)\"]"},"readVersion":41,"isolationLevel":"WriteSerializable","isBlindAppend":false,"operationMetrics":{"numTargetRowsUpdated":"120","numTargetRowsInserted":"30","numTargetFilesAdded":"4","numTargetFilesRemoved":"4"}}}
{"remove":{"path":"part-0007-aaa.snappy.parquet","deletionTimestamp":1750000000000,"dataChange":true}}
{"add":{"path":"part-0012-bbb.snappy.parquet","partitionValues":{},"size":1048576,"modificationTime":1750000000000,"dataChange":true,"stats":"{\"numRecords\":5000,\"minValues\":{\"id\":1},\"maxValues\":{\"id\":9999},\"nullCount\":{\"id\":0}}"}}
```

### Computing a snapshot

The state at version N is the result of replaying actions: start from the latest checkpoint at or before N (Parquet file holding the consolidated state: protocol, metadata, all live `add` actions, un-vacuumed `remove` tombstones, `txn`s), then apply JSON commits after it. Rules: the latest `metaData`/`protocol` wins; an `add` for a path overrides earlier ones; a `remove` cancels an `add`.

Reconciliation cost: checkpoints are written every `delta.checkpointInterval` commits (default `10`). Snapshot construction cost scales with the number of live files, not the number of historical commits (thanks to checkpoints). Very large tables (millions of files) benefit from multi-part checkpoints and, in newer protocol versions, V2 checkpoints and log compaction (`*.compacted.json` files) to speed reads.

Retention of log metadata: `delta.logRetentionDuration` (default `interval 30 days`) controls how long old JSON commits/checkpoints are kept (cleaned up opportunistically after checkpoints). It bounds how far back **time travel** can go for metadata; `delta.deletedFileRetentionDuration` (default `interval 7 days`) bounds when data files may be physically removed by `VACUUM` (Section 8). Both must be satisfied to time-travel.

### Optimistic concurrency control (OCC)

```
Writer:  read snapshot @ version R  ->  compute changes  ->  write new data files
         -> attempt to create commit R+1
         -> if R+1 exists (someone else committed): load the commits R+1..latest,
            check for CONFLICT between what I read/changed and what they changed
              no conflict  -> retry as latest+1 (automatic, transparent)
              conflict     -> throw ConcurrentModificationException subclass
```

```mermaid
sequenceDiagram
    participant A as Writer A (append)
    participant B as Writer B (MERGE)
    participant L as _delta_log
    A->>L: read snapshot v10
    B->>L: read snapshot v10
    A->>A: write new Parquet files
    B->>B: scan files matching ON predicate, write rewritten files
    A->>L: create 11.json (put-if-absent) succeeds
    B->>L: create 11.json fails, already exists
    B->>L: read 11.json and check conflicts
    alt A added no files that match B's read predicate
        B->>L: create 12.json succeeds
    else A added files B should have read
        B-->>B: ConcurrentAppendException
    end
```

The key point is that **the conflict check is logical, not physical**. Losing the race for `11.json` is normal and harmless. Delta only aborts when the winning commit changed something the loser *depended on*: it added files that could match the loser's read predicate, or removed files the loser read or also removed. That is why narrow predicates matter so much. Delta can only prove two writers are independent if their predicates (partition values, or file min/max stats) show they touched disjoint data.

Conflict exceptions (Delta OSS and Databricks): `ConcurrentAppendException`, `ConcurrentDeleteReadException`, `ConcurrentDeleteDeleteException`, `ConcurrentTransactionException`, `MetadataChangedException`, `ProtocolChangedException`.

Conflict matrix (operations that "read" files vs concurrent modifications):

| My operation reads/changes... | Concurrent commit that conflicts |
|---|---|
| `INSERT` (blind append) | Generally none: blind appends read nothing, so concurrent appends do not conflict |
| `UPDATE`/`DELETE`/`MERGE` that scanned partition/files P | Concurrent *append* of rows that match my predicate in P (`ConcurrentAppendException`); concurrent delete/rewrite of a file I read (`ConcurrentDeleteReadException`); both deleting the same file (`ConcurrentDeleteDeleteException`) |
| Any | Concurrent schema change (`MetadataChangedException`), protocol upgrade |
| `OPTIMIZE` | Only conflicts if concurrent ops *remove* files it compacted; appends are fine |

Isolation levels (table property `delta.isolationLevel`): `Serializable` is the strongest and guarantees the committed history is equivalent to a serial order of writes *and* reads; `WriteSerializable` only guarantees serialisability of **writes**, allowing some reads to observe states not in the serial history in exchange for fewer conflicts. The documented default is `WriteSerializable` (Databricks docs); `Serializable` is the opt-in stricter level. Check the `isolationLevel` field in `DESCRIBE HISTORY` / commit info for what a given commit actually used.

Practical mitigations: make predicates **disjoint** (include the partition column / clustering column in `MERGE ... ON` and `UPDATE ... WHERE` so Delta can prove writers touch different files), use partition- or key-scoped jobs, enable **row-level concurrency** (available with deletion vectors / liquid clustering on Databricks: conflicts are detected at row level, so concurrent `UPDATE`/`DELETE`/`MERGE` touching different rows in the same file no longer conflict), and retry on `ConcurrentModificationException` with backoff.

### Table features and protocol versions

`minReaderVersion`/`minWriterVersion` pairs are legacy bundles; reader version 3 / writer version 7 enable per-feature flags (`deletionVectors`, `columnMapping`, `timestampNtz`, `v2Checkpoint`, `typeWidening`, `rowTracking`, `icebergCompatV2`, `variantType`, ...). Enabling a feature upgrades the protocol; clients that do not understand it cannot read/write. `ALTER TABLE ... DROP FEATURE` exists for some features (e.g. deletion vectors) but requires a history-truncation wait. Do not upgrade production tables casually: check downstream readers (BI engines, Trino, Athena, older Spark/DBR, Delta Sharing recipients).

---

## 3. Creating and reading Delta tables

### Create

```python
# DataFrameWriter: path-based (unmanaged path) or table-based
(df.write.format("delta")
   .mode("overwrite")
   .partitionBy("order_date")                 # optional; see Section 14 for the modern alternative
   .save("/lake/sales/orders"))

df.write.format("delta").mode("overwrite").saveAsTable("main.sales.orders")   # Unity Catalog three-level name
```

```sql
CREATE TABLE IF NOT EXISTS main.sales.orders (
  order_id     BIGINT      NOT NULL,
  customer_id  BIGINT,
  amount       DECIMAL(18,2),
  order_ts     TIMESTAMP,
  order_date   DATE GENERATED ALWAYS AS (CAST(order_ts AS DATE)),   -- generated column
  CONSTRAINT positive_amount CHECK (amount >= 0)
)
USING DELTA
CLUSTER BY (customer_id, order_date)        -- liquid clustering (Databricks, and Delta OSS 3.1+/4.x)
TBLPROPERTIES ('delta.enableChangeDataFeed' = 'true')
COMMENT 'Orders';

-- CTAS and clone
CREATE TABLE main.sales.orders_copy AS SELECT * FROM main.sales.orders;
CREATE TABLE main.sales.orders_dev SHALLOW CLONE main.sales.orders;   -- metadata-only copy, references source files
CREATE TABLE main.sales.orders_bk  DEEP CLONE    main.sales.orders;   -- copies data files; incremental re-clone supported
```

Programmatic API (`delta-spark` package: `from delta.tables import DeltaTable`):

```python
from delta.tables import DeltaTable
(DeltaTable.createIfNotExists(spark)
   .tableName("main.sales.orders")
   .addColumn("order_id", "BIGINT", nullable=False)
   .addColumn("amount", "DECIMAL(18,2)")
   .addColumn("order_ts", "TIMESTAMP")
   .property("delta.enableChangeDataFeed", "true")
   .clusterBy("order_id")
   .execute())
```

Managed vs external: a **managed** table lets the catalog own the storage location (dropping the table deletes data; in Unity Catalog the data is retained for a recovery window before deletion, check the docs for the exact retention); an **external** table points at a location you control (`LOCATION 's3://...'`) and `DROP TABLE` only removes metadata. On Unity Catalog, prefer managed tables (they get Predictive Optimization, automatic maintenance, and optimised storage) unless data must be co-owned with external systems.

Convert existing Parquet in place:

```sql
CONVERT TO DELTA parquet.`/lake/legacy/orders` PARTITIONED BY (order_date DATE);
```
This scans footers and writes an initial log; no data is rewritten. Do not run concurrently with writers to the Parquet directory.

### Local quickstart (OSS, runnable)

You don't need a workspace to learn how the log behaves. This runs on a laptop with `pip install pyspark delta-spark`. Match the `delta-spark` version to your PySpark version: Delta 3.x pairs with Spark 3.5, Delta 4.x with Spark 4.

```python
from delta import configure_spark_with_delta_pip
from delta.tables import DeltaTable
from pyspark.sql import SparkSession

builder = (SparkSession.builder.appName("delta-lab")
    .config("spark.sql.extensions", "io.delta.sql.DeltaSparkSessionExtension")
    .config("spark.sql.catalog.spark_catalog", "org.apache.spark.sql.delta.catalog.DeltaCatalog"))
spark = configure_spark_with_delta_pip(builder).getOrCreate()   # adds the matching Delta jars

path = "/tmp/delta/orders"
spark.range(0, 5).selectExpr("id AS order_id", "id * 10 AS amount") \
     .write.format("delta").mode("overwrite").save(path)                     # v0

dt = DeltaTable.forPath(spark, path)
dt.update("order_id = 2", {"amount": "999"})                                 # v1: rewrites one file
dt.delete("order_id = 4")                                                     # v2
dt.history().select("version", "operation").orderBy("version").show()
spark.read.format("delta").option("versionAsOf", 0).load(path).orderBy("order_id").show()
```

```text
+-------+---------+
|version|operation|
+-------+---------+
|      0|    WRITE|
|      1|   UPDATE|
|      2|   DELETE|
+-------+---------+

+--------+------+
|order_id|amount|
+--------+------+
|       0|     0|
|       1|    10|
|       2|    20|
|       3|    30|
|       4|    40|
+--------+------+
```

Next, run `ls /tmp/delta/orders/_delta_log` and open `00000000000000000001.json`. You'll see a `remove` for the file that held `order_id = 2` and an `add` for its rewritten replacement, which is copy-on-write at work. (The `operation` for `mode("overwrite")` on a new path is `WRITE`. Some versions label table creation differently, so treat the exact string as illustrative.)

### Reading tables and metadata

```python
spark.read.format("delta").load("/lake/sales/orders")
spark.table("main.sales.orders")
spark.sql("SELECT * FROM delta.`/lake/sales/orders`")      # path as table identifier

# Options
spark.read.format("delta").option("versionAsOf", 12).load(path)
spark.read.format("delta").option("timestampAsOf", "2025-06-01T00:00:00Z").load(path)
spark.read.format("delta").option("readChangeFeed", "true").option("startingVersion", 12).load(path)
```

Reads are snapshot reads at the latest version at query planning time. The scan operator is `FileScan parquet`/`PhotonScan` with data filters, partition filters and **data skipping** (file stats pruning) applied before tasks are created. `DESCRIBE DETAIL` shows `numFiles`, `sizeInBytes`, `partitionColumns`, `clusteringColumns`, `properties`, `minReaderVersion`/`minWriterVersion`, `tableFeatures`.

```sql
DESCRIBE DETAIL main.sales.orders;
DESCRIBE HISTORY main.sales.orders LIMIT 20;
SHOW TBLPROPERTIES main.sales.orders;
```

### Writing modes and idempotency

| Mode | Behaviour |
|---|---|
| `append` | adds files; blind append (`isBlindAppend=true`) never conflicts with other appends |
| `overwrite` | replaces the whole table (or, with `replaceWhere`/dynamic partition overwrite, selected data); old files are tombstoned, so the previous version remains time-travel readable |
| `ignore`, `errorifexists` | standard |

```python
# Selective overwrite: atomically replaces rows matching the predicate; rejects rows that violate it (unless disabled)
(df.write.format("delta").mode("overwrite")
   .option("replaceWhere", "order_date >= '2025-06-01' AND order_date < '2025-06-02'")
   .saveAsTable("main.sales.orders"))

# Dynamic partition overwrite - only partitions present in df are replaced
(df.write.format("delta").mode("overwrite")
   .option("partitionOverwriteMode", "dynamic").saveAsTable("main.sales.orders"))
```

SQL: `INSERT INTO t REPLACE WHERE <predicate> SELECT ...` and `INSERT OVERWRITE` (dynamic when table is partitioned and mode is dynamic). Prefer `replaceWhere` for idempotent daily reloads: it checks that all new rows satisfy the predicate (`spark.databricks.delta.replaceWhere.constraintCheck.enabled`, default `true`), preventing accidental data in other ranges.

Idempotent writes for retry-prone writers (e.g. `foreachBatch`): the `txnAppId` + `txnVersion` options make duplicate batches no-ops. Delta records a `txn` action `(appId, version)` in the commit. A later write that has the same `appId` and a version less than or equal to the recorded one is skipped silently. This matters because `foreachBatch` is at-least-once: if the driver dies after the Delta commit but before the streaming checkpoint is updated, the same `batch_id` is replayed.

```python
APP_ID = "orders-stream-v1"     # stable per logical writer; change it if you reset the checkpoint

def append_batch(batch_df, batch_id):
    (batch_df.write.format("delta").mode("append")
       .option("txnAppId", APP_ID).option("txnVersion", batch_id)
       .saveAsTable("main.sales.orders"))
```

Pitfall: if you delete the checkpoint and restart, `batch_id` starts again at 0, which is below the recorded version, so **every new batch is silently skipped**. Use a new `txnAppId` whenever the checkpoint is reset.

### Python/SQL equivalents

| Task | DataFrame / DeltaTable API | SQL |
|---|---|---|
| Insert | `df.write.mode("append")` | `INSERT INTO` |
| Update | `DeltaTable.forName(spark, t).update(condition, set)` | `UPDATE t SET ... WHERE ...` |
| Delete | `.delete(condition)` | `DELETE FROM t WHERE ...` |
| Upsert | `.merge(src, cond).whenMatched...` | `MERGE INTO` |
| History | `.history()` | `DESCRIBE HISTORY` |
| Optimize | `.optimize().executeCompaction()` / `.executeZOrderBy(...)` | `OPTIMIZE` |
| Vacuum | `.vacuum(retentionHours)` | `VACUUM` |
| Restore | `.restoreToVersion(v)` | `RESTORE TABLE` |

---

## 4. DML operations

All DML on Delta is **copy-on-write at file granularity** by default: the files containing affected rows are rewritten and the old files are tombstoned (`remove`) in the same commit. With **deletion vectors** (Section 13) `DELETE`/`UPDATE`/`MERGE` can instead mark rows as deleted in a side file (merge-on-read), deferring the rewrite.

### INSERT

```sql
INSERT INTO main.sales.orders VALUES (1, 10, 9.99, current_timestamp());
INSERT INTO main.sales.orders SELECT * FROM staging.orders_new;
INSERT INTO main.sales.orders BY NAME SELECT amount, order_id, ... FROM staging;   -- match by column name
INSERT OVERWRITE main.sales.orders SELECT ...;                                     -- full (or dynamic partition) overwrite
INSERT INTO main.sales.orders REPLACE WHERE order_date = '2025-06-01' SELECT ...;
```

Appends are blind (no read), so they rarely conflict. `INSERT` follows schema enforcement (Section 6): by default positional; `BY NAME` is safer; extra columns fail unless schema evolution is enabled.

### UPDATE and DELETE

```sql
UPDATE main.sales.orders SET status = 'SHIPPED' WHERE order_id IN (SELECT order_id FROM staging.shipped);
DELETE FROM main.sales.orders WHERE order_date < date_sub(current_date(), 365 * 7);
```
```python
from delta.tables import DeltaTable
dt = DeltaTable.forName(spark, "main.sales.orders")
dt.update(condition="status = 'NEW'", set={"status": "'PENDING'"})   # values are SQL expression strings
dt.delete("order_date < '2018-01-01'")
```

Execution (copy-on-write): (1) find candidate files by scanning with the predicate (using partition pruning and data skipping on stats); (2) read those files, apply the change, write new files; (3) commit `remove` for old and `add` for new. Efficiency therefore depends on how many files the predicate touches: a `DELETE WHERE user_id = 7` on a table not clustered by `user_id` rewrites *every file containing that user* (potentially the whole table). Delete on a partition predicate that aligns exactly with partition boundaries is metadata-only (no data rewrite; only `remove` actions).

### MERGE (upsert)

```sql
MERGE INTO main.sales.orders AS t
USING staging.orders_cdc AS s
  ON t.order_id = s.order_id AND t.order_date = s.order_date           -- include partition/cluster cols to prune
WHEN MATCHED AND s.op = 'D' THEN DELETE
WHEN MATCHED AND s.op = 'U' THEN UPDATE SET t.amount = s.amount, t.status = s.status
WHEN NOT MATCHED AND s.op <> 'D' THEN INSERT (order_id, order_date, amount, status) VALUES (s.order_id, s.order_date, s.amount, s.status)
WHEN NOT MATCHED BY SOURCE AND t.order_date >= '2025-06-01' THEN DELETE;   -- reconcile deletions (scoped!)
```
```python
(DeltaTable.forName(spark, "main.sales.orders").alias("t")
   .merge(src.alias("s"), "t.order_id = s.order_id AND t.order_date = s.order_date")
   .whenMatchedUpdate(condition="s.op = 'U'", set={"amount": "s.amount", "status": "s.status"})
   .whenMatchedDelete(condition="s.op = 'D'")
   .whenNotMatchedInsert(condition="s.op <> 'D'",
        values={"order_id": "s.order_id", "order_date": "s.order_date", "amount": "s.amount", "status": "s.status"})
   .whenNotMatchedBySourceDelete(condition="t.order_date >= '2025-06-01'")
   .execute())

# Wildcards (schema-evolution friendly)
#   .whenMatchedUpdateAll()  .whenNotMatchedInsertAll()
```

Clauses are evaluated **in order, first match wins** per row. Current Delta and Databricks versions allow multiple clauses of each kind (`WHEN MATCHED`, `WHEN NOT MATCHED`, `WHEN NOT MATCHED BY SOURCE`). Only the last clause of each kind may be unconditional. Older releases limited the number of `WHEN MATCHED` clauses, so check your version if a long clause list is rejected. A row that matches no clause condition is left unchanged (matched target rows) or ignored (unmatched source rows). `WHEN NOT MATCHED BY SOURCE` (Delta 2.3+/DBR 12.2+) acts on target rows with no source match; **always bound it with a predicate** or you will delete everything the source doesn't contain.

### How MERGE executes (two passes)

```
Pass 1: inner join (target x source) on ON-condition  -> set of touched target files
        (uses target data skipping; if multiple source rows match one target row for
         UPDATE/DELETE -> error "Cannot perform Merge as multiple source rows matched ...")
Pass 2: rewrite touched files: outer join of those files with source, apply clauses
        write new files; commit remove/add
```

Consequences and tuning:

1. **Multiple-match error:** if >1 source row matches a target row and an `UPDATE`/`DELETE` applies, the merge fails (non-deterministic otherwise). Deduplicate the source first (latest per key via `row_number()` or `max_by`). (Special case: a single unconditional `DELETE` clause permits multiple matches.)
2. **Narrow the ON condition** with partition or clustering columns and literal range predicates so pass 1 prunes files:
   `ON t.id = s.id AND t.event_date >= '2025-06-01'` (literal bounds, because Delta cannot prune on a non-literal derived from the source unless via DPP-like dynamic file pruning on Databricks).
3. **Shuffle:** both passes are joins. Keep the source small enough to broadcast where possible, either by filtering it or with a `broadcast(src)` hint, so the target side is not shuffled. `spark.databricks.delta.merge.repartitionBeforeWrite.enabled` repartitions merge output by partition columns before writing, which avoids a flood of small files on partitioned tables. Its default has changed across versions, so check the effective value.
4. **Low-shuffle merge (Databricks):** unmodified rows in touched files are copied through without being shuffled, which preserves their existing Z-order/clustering. Only the modified rows go through the shuffle. It is on by default in current DBR.
5. **Photon** accelerates merge pass 2 on Databricks.
6. **Write amplification:** a merge touching 0.1% of rows scattered across all files rewrites all files. Mitigations: cluster/Z-order by the merge key, deletion vectors (Section 13), smaller target file size for heavy-update tables (`delta.tuneFileSizesForRewrites=true`), or `MERGE` only the affected partitions.
7. **Idempotency:** re-running the same `MERGE` with the same source gives the same result only if it is keyed on a unique key and every `SET` is an **absolute assignment** (`amount = s.amount`). Relative updates (`amount = t.amount + s.delta`) double-apply on retry. Guard those with a version or sequence column (`WHEN MATCHED AND s.seq > t.seq`).
8. **`INSERT`-only merge optimisation:** if the only clause is `WHEN NOT MATCHED THEN INSERT`, Delta runs a single anti-join and only **adds** files. Nothing is rewritten and no target files are removed. That makes it cheap and less conflict-prone. Use it for insert-if-absent deduplication ("ingest each event id once").
9. **Streaming upserts** use `foreachBatch` with `MERGE`; ensure batch dedup by key and consider `txnVersion` for idempotence.
10. **Schema evolution in merge:** controlled by `spark.databricks.delta.schema.autoMerge.enabled` (default `false`) and `UPDATE SET *`/`INSERT *`; Databricks also supports `MERGE WITH SCHEMA EVOLUTION` (newer runtimes). Explicit column assignments never add columns.
11. **Null-safe keys:** `ON t.k = s.k` does not match NULL keys; use `<=>` where nulls are legitimate keys.

### Source dedup pattern

```python
from pyspark.sql import functions as F, Window
w = Window.partitionBy("order_id").orderBy(F.col("event_ts").desc(), F.col("seq").desc())
latest = (cdc.withColumn("rn", F.row_number().over(w)).filter("rn = 1").drop("rn"))
```

An equivalent version without a window, which is often cheaper because it is one aggregation with no sort inside partitions:

```python
latest = (cdc.groupBy("order_id")
             .agg(F.max_by(F.struct("op", "amount", "status", "event_ts", "seq"),
                           F.struct("event_ts", "seq")).alias("r"))
             .select("order_id", "r.*"))
```

```text
input (order_id, op, amount, event_ts, seq)      latest
(1, 'U', 10.0, 09:00, 1)                         (1, 'U', 12.0, 09:05, 2)
(1, 'U', 12.0, 09:05, 2)                         (2, 'D', null, 09:01, 1)
(2, 'D', null, 09:01, 1)
```

Always include a **tiebreaker** (`seq`, offset or LSN) in the ordering. If two events share the same `event_ts` and nothing else breaks the tie, `row_number()` picks one arbitrarily, and a retry may pick the other one.

### Concurrent MERGE writers

Two jobs merging into the same table conflict if they touch the same files (`ConcurrentAppendException`: another txn added files matching my read predicate; `ConcurrentDeleteReadException`/`DeleteDelete`: both rewrote the same file). Remedies in Section 2: disjoint partition predicates in `ON`, row-level concurrency (deletion vectors + liquid clustering on Databricks), retries, or serialising writers.

A minimal retry wrapper. Retry only conflict errors and never retry blindly on other failures:

```python
import random, time
from delta.exceptions import ConcurrentModificationException   # base class of the Concurrent*Exception family

def with_conflict_retry(fn, attempts=5, base_s=2.0):
    for i in range(attempts):
        try:
            return fn()
        except ConcurrentModificationException:
            if i == attempts - 1:
                raise
            time.sleep(base_s * 2 ** i + random.uniform(0, 1))   # exponential backoff + jitter

with_conflict_retry(lambda: spark.sql(merge_sql))
```

Retrying is safe because a failed commit left nothing visible (its data files are orphans that `VACUUM` removes later). It is only *correct* if the operation is idempotent, which is item 7 above.

---

## 5. Schema evolution

Delta stores the schema in the log (`metaData.schemaString`). Evolution is opt-in per write or via configuration.

### Additive evolution — `mergeSchema`

```python
# New columns in df are appended to the table schema (nullable); existing rows read NULL for them
(df_with_new_col.write.format("delta").mode("append")
   .option("mergeSchema", "true").saveAsTable("main.sales.orders"))

# Session-wide for MERGE / INSERT paths
spark.conf.set("spark.databricks.delta.schema.autoMerge.enabled", "true")     # default false
```

What `mergeSchema` allows automatically: adding new columns (including nested struct fields), type upcasts that Delta supports implicitly (`ByteType`->`ShortType`->`IntegerType`, `NullType` -> any, and some others per docs), and missing columns in the incoming data (filled with `NULL`). It does **not** allow: dropping columns, renaming, changing a column from `int` to `string`, narrowing types, changing nullability from nullable to NOT NULL.

### Overwrite the schema — `overwriteSchema`

```python
(df_new_schema.write.format("delta").mode("overwrite")
   .option("overwriteSchema", "true").saveAsTable("main.sales.orders"))
```
Replaces both data and schema (and with partitioning changes, the partition layout) — needs `mode("overwrite")` of the whole table; not valid with `replaceWhere` / dynamic partition overwrite. Old versions remain time-travel readable with their *old* schema (time travel uses the schema of the version read).

### Explicit DDL

```sql
ALTER TABLE t ADD COLUMNS (discount DECIMAL(5,2) COMMENT 'pct', channel STRING AFTER amount);
ALTER TABLE t ALTER COLUMN amount COMMENT 'gross amount';
ALTER TABLE t ALTER COLUMN customer_id SET NOT NULL;           -- validates existing data
ALTER TABLE t ALTER COLUMN customer_id DROP NOT NULL;
ALTER TABLE t ADD CONSTRAINT valid_amount CHECK (amount >= 0);  -- validates existing data first
```

### Rename and drop columns — column mapping

Plain Delta binds columns to Parquet column names, so rename/drop would require rewriting files. **Column mapping** (`delta.columnMapping.mode` = `name`, protocol reader v2/writer v5, or table features on v3/v7) maps logical names to physical names stored in the log, making these metadata-only:

```sql
ALTER TABLE t SET TBLPROPERTIES ('delta.minReaderVersion' = '2', 'delta.minWriterVersion' = '5', 'delta.columnMapping.mode' = 'name');
ALTER TABLE t RENAME COLUMN cust_id TO customer_id;
ALTER TABLE t DROP COLUMN legacy_flag;           -- metadata-only; data stays in files until rewritten (REORG ... APPLY (PURGE))
```
Caveats: enabling column mapping upgrades the protocol (older readers lose access); streaming reads from a table with non-additive schema changes need schema tracking (`schemaTrackingLocation`) in newer runtimes or the stream stops with an error to be restarted; CDF reads across non-additive changes are restricted. Parquet physical columns get names like `col-<uuid>`; external tools reading raw Parquet files see them.

### Type widening

Newer runtimes/Delta versions support **type widening** (`delta.enableTypeWidening`): `ALTER COLUMN c TYPE BIGINT` for `INT` -> `BIGINT`, float->double, date->timestamp_ntz (with limits) without rewriting existing files; readers upcast on the fly. Verify availability and supported widenings for your runtime (it is relatively recent).

### Evolution through merge and streaming

```python
spark.conf.set("spark.databricks.delta.schema.autoMerge.enabled", "true")
(dt.alias("t").merge(src.alias("s"), "t.id = s.id")
   .whenMatchedUpdateAll().whenNotMatchedInsertAll().execute())   # *All variants carry new columns
```
Structured Streaming writes to Delta accept `.option("mergeSchema", "true")`. A streaming *read* of Delta fails by default if the source schema changes in a non-additive way.

### Schema evolution strategy

| Layer | Recommendation |
|---|---|
| Bronze (raw) | Permissive: capture everything (`mergeSchema`, `_rescued_data` with Auto Loader, `schemaEvolutionMode`) |
| Silver | Controlled: explicit DDL via migration; enforce; alert on drift |
| Gold | Contracted: changes reviewed; additive-only for consumers; versioned views |

---

## 6. Schema enforcement

Delta validates every write against the table schema and rejects incompatible writes **at write time** (schema-on-write), unlike Parquet directories where mismatches surface at read time (or silently corrupt results).

### What is checked

| Check | Behaviour on violation |
|---|---|
| Extra columns in the incoming DataFrame (not in table) | `AnalysisException: A schema mismatch detected when writing to the Delta table` unless `mergeSchema` |
| Incompatible data types (e.g. string into int column) | Rejected (Spark may allow safe casts per `spark.sql.storeAssignmentPolicy` = `ANSI` default: ANSI store assignment errors on overflow/invalid casts; `LEGACY` mode permissive) |
| Column name case differences | Delta is case-preserving but case-insensitive; two columns differing only by case cannot coexist |
| Missing columns in incoming data | Allowed for append: filled with `NULL` (if nullable). Not allowed if column is `NOT NULL` |
| `NOT NULL` violation | `DeltaInvariantViolationException` (`NOT NULL constraint violated for column`) |
| `CHECK` constraint violation | `DeltaInvariantViolationException: CHECK constraint ... violated by row` ; the whole write fails |
| Partition column mismatch / changes | Rejected unless `overwriteSchema` |
| Generated column expression mismatch | Rejected if provided value != generated value |

```sql
ALTER TABLE main.sales.orders ADD CONSTRAINT amount_nonneg CHECK (amount >= 0);
ALTER TABLE main.sales.orders ALTER COLUMN order_id SET NOT NULL;
SHOW TBLPROPERTIES main.sales.orders;      -- delta.constraints.amount_nonneg = amount >= 0
```

### Position vs name

`df.write.insertInto`/`INSERT INTO` are **positional**; `saveAsTable` with `mode("append")` and `DataFrameWriter.format("delta").save` resolve by **name**. Mixing them silently shifts columns if types happen to line up. Prefer `INSERT INTO ... BY NAME` (or `df.writeTo(...).append()` which is by name) and unit-test column order for position-based writers.

### Why enforce

- Gatekeeping: bad batches fail atomically; no partial garbage.
- Data contracts are enforced by the storage layer, not by every consumer.
- Evolution is explicit; accidental drift cannot silently propagate.

### Practical handling of rejected data

Quarantine pattern: validate with Spark expressions before write, route violating rows to a `*_quarantine` table with the failure reason; keep `CHECK` constraints as the last line of defence. Auto Loader's `_rescued_data` column and `badRecordsPath`/`PERMISSIVE` modes handle parse-level issues upstream.

```python
from pyspark.sql import functions as F

# coalesce(..., false) turns NULL (unknown) into "invalid", so every row lands in exactly one table
is_valid = F.coalesce(F.expr("amount >= 0 AND order_id IS NOT NULL"), F.lit(False))
checked = df.withColumn("_is_valid", is_valid)

good = checked.filter("_is_valid").drop("_is_valid")
bad  = (checked.filter("NOT _is_valid").drop("_is_valid")
               .withColumn("_reason", F.lit("amount<0 or amount/order_id null"))
               .withColumn("_ingest_ts", F.current_timestamp()))
good.write.format("delta").mode("append").saveAsTable("main.sales.orders")
bad.write.format("delta").mode("append").saveAsTable("main.sales.orders_quarantine")
```
Why the `coalesce` matters: under SQL three-valued logic, `amount >= 0` is `NULL` when `amount` is NULL. Then both `filter(cond)` and `filter(NOT cond)` drop the row, because `NOT NULL` is still `NULL`, and the row disappears silently. Forcing the condition to a strict boolean guarantees `count(good) + count(bad) = count(df)`, which is worth asserting in tests. In production, also cache or persist `checked` (or write it once to a staging table) so the source isn't read twice.

---

## 7. Time travel

Because old data files are retained (tombstoned, not deleted) and the log records every version, you can query the table as of an earlier version.

```sql
SELECT * FROM main.sales.orders VERSION AS OF 42;
SELECT * FROM main.sales.orders TIMESTAMP AS OF '2025-06-01 00:00:00';
SELECT * FROM main.sales.orders@v42;                 -- Databricks shorthand; also @20250601000000000 timestamp form
DESCRIBE HISTORY main.sales.orders;                  -- version, timestamp, userName, operation, operationParameters, operationMetrics
```
```python
spark.read.option("versionAsOf", 42).table("main.sales.orders")
spark.read.option("timestampAsOf", "2025-06-01").table("main.sales.orders")
```

Timestamp resolution: the latest commit whose **commit timestamp** is <= the given time (file modification time of the commit, or `inCommitTimestamp` when that table feature is enabled; in-commit timestamps make this robust against copied/restored logs).

### Restore and clone

```sql
RESTORE TABLE main.sales.orders TO VERSION AS OF 42;    -- creates a NEW commit that re-adds/removes files to match v42
RESTORE TABLE main.sales.orders TO TIMESTAMP AS OF '2025-06-01';
CREATE TABLE main.sales.orders_snap SHALLOW CLONE main.sales.orders VERSION AS OF 42;
```
`RESTORE` fails if the data files of the target version were already vacuumed (`FileNotFoundException`-style error), and it is itself a versioned operation (you can undo it). It does not undo schema-incompatible protocol upgrades.

### What bounds how far back you can go

```
time travel window = min( delta.logRetentionDuration  (default 30 days: log JSON/checkpoint kept),
                          VACUUM retention actually executed (delta.deletedFileRetentionDuration default 7 days) )
```
In practice the **VACUUM retention (7 days by default)** is the binding limit for data; the log is retained longer, which gives a confusing state: `DESCRIBE HISTORY` lists a 20-day-old version but `VERSION AS OF` on it fails because files are gone. To keep 30 days of time travel set both properties (`delta.deletedFileRetentionDuration = 'interval 30 days'`) and mind the storage cost. Time travel is **not a backup**: it relies on the same storage and on retention; use `DEEP CLONE` to a separate location/account for real backups and DR.

### Uses and cautions

- Auditing, reproducing ML training data and reports, debugging bad pipelines, undoing mistakes (`RESTORE`), and diffing versions (`EXCEPT` of two versions, or CDF).
- `VERSION AS OF` reads the *schema of that version*; schema evolutions are visible. Reading very old versions is slower (it needs old checkpoints/log files; the snapshot is rebuilt).
- Streaming reads cannot "time travel" in the same way; use `startingVersion`/`startingTimestamp`.
- GDPR deletes: a `DELETE` does not erase data from previous versions; run `VACUUM` (after retention) to physically remove. Plan retention vs compliance timelines accordingly.
- Time travel on shallow clones references source files; if the source is vacuumed, the clone breaks.

---

## 8. VACUUM

`VACUUM` physically deletes data files that are **no longer referenced by the current table version** and are **older than the retention threshold**. It does not touch the log.

```sql
VACUUM main.sales.orders;                        -- uses delta.deletedFileRetentionDuration (7 days default)
VACUUM main.sales.orders RETAIN 168 HOURS;
VACUUM main.sales.orders DRY RUN;                -- lists up to a limited number of files that would be deleted
VACUUM main.sales.orders LITE;                   -- newer: use the log instead of listing the storage (faster); check availability
```
```python
DeltaTable.forName(spark, "main.sales.orders").vacuum(168)    # hours
```

### Mechanics

1. List all files under the table directory (distributed listing; the expensive part on large tables, and why `LITE` modes exist).
2. Compute the set of files referenced by the latest snapshot (and files within retention referenced by `remove` tombstones newer than the threshold).
3. Delete unreferenced files whose modification time is older than the retention threshold. Directories starting with `_` (e.g. `_delta_log`, `_change_data` handled specially) and hidden files are skipped; CDF files in `_change_data` are vacuumed on their own schedule.
4. Does **not** remove `remove` tombstones from the log (those age out via log cleanup).

### Retention rules and the safety check

- Default threshold 7 days. Reducing below it fails with a safety error unless `spark.databricks.delta.retentionDurationCheck.enabled=false`. **Do not disable it casually**: a long-running reader/writer (batch job, streaming query lagging behind, a long `OPTIMIZE`) may still need files that you would delete; they would fail with `FileNotFoundException`/"file referenced in the transaction log cannot be found".
- Concurrent readers: the retention window must exceed the longest-running query/stream lag plus clock skew.
- Streams reading the table using `startingVersion` or lagging checkpoints need files for the versions they have yet to process (or the stream fails).
- CDF requires change files / versions within retention.
- Cost: `VACUUM` over millions of files can take hours; schedule weekly, use auto-compute sized clusters, enable Predictive Optimization (Databricks Unity Catalog managed tables run `VACUUM` automatically).
- Storage-lifecycle rules (S3 lifecycle expiry) on table prefixes can corrupt Delta tables; never apply them to the data/log directories.
- With deletion vectors, `VACUUM` removes old DV files; `REORG TABLE ... APPLY (PURGE)` rewrites files to physically drop soft-deleted rows before vacuum.

### Example maintenance job

```python
for t in ["main.bronze.events", "main.silver.orders"]:
    spark.sql(f"OPTIMIZE {t}")
    spark.sql(f"VACUUM {t} RETAIN 168 HOURS")
```
Order: `OPTIMIZE` first (it tombstones many small files), `VACUUM` later (after retention they are deleted).

---

## 9. OPTIMIZE — file compaction and Z-order

### Small files problem

Streaming and frequent micro-batch writes, `MERGE`s and over-partitioned tables create many small files. Costs: slow listing, per-file open overhead, poor compression, low data-skipping effectiveness (many stats entries to scan), driver planning overhead. Target file size for analytical tables: roughly **128 MB - 1 GB** (Databricks auto-tunes target size by table size; OPTIMIZE default target `1 GB`; `delta.targetFileSize` overrides).

### OPTIMIZE (bin-packing compaction)

```sql
OPTIMIZE main.sales.orders;
OPTIMIZE main.sales.orders WHERE order_date >= '2025-06-01';            -- partition predicate only (for partitioned tables)
OPTIMIZE main.sales.orders ZORDER BY (customer_id, order_ts);           -- compaction + multi-dimensional clustering
OPTIMIZE main.sales.orders FULL;                                        -- liquid clustering tables: re-cluster ALL data (not just new/unclustered)
```
```python
dt = DeltaTable.forName(spark, "main.sales.orders")
dt.optimize().where("order_date >= '2025-06-01'").executeCompaction()
dt.optimize().executeZOrderBy("customer_id")
```

Properties:
- **Bin-packing is idempotent**: files already at or above the target size are left alone, so re-running `OPTIMIZE` on a compacted partition does almost nothing. **Z-ordering is not idempotent**. It tries to be incremental, but new data cannot be merged into an existing Z-order without re-sorting, so repeated runs can rewrite large parts of a partition. Budget its cost as proportional to the data in scope, and scope it with `WHERE` on partition columns.
- Runs as a normal Spark job; it commits atomically (`remove` small files, `add` large ones, `dataChange=false`) so readers and streams are unaffected; concurrent appends are fine; concurrent updates/deletes touching compacted files can cause conflicts for the writer.
- Does not delete old files; `VACUUM` does.
- `dataChange = false` means streaming readers of the table ignore the rewritten files (no duplicates downstream).

Related controls (Databricks):

| Property / conf | Purpose |
|---|---|
| `delta.autoOptimize.optimizeWrite = true` | repartition/bin-pack data **during writes** to produce fewer, larger files (adds shuffle at write time; good for partitioned tables, `MERGE`, `INSERT`). On by default for some operations on newer runtimes/managed tables |
| `delta.autoOptimize.autoCompact = true` | after a write, run a small, synchronous compaction (target `128 MB` files by default) when a partition has many small files (`spark.databricks.delta.autoCompact.minNumFiles`, default `50`) |
| `delta.targetFileSize` / `delta.tuneFileSizesForRewrites` | target file size; smaller target for merge-heavy tables |
| Predictive Optimization (UC managed tables) | platform runs `OPTIMIZE`, `VACUUM`, `ANALYZE` automatically based on usage |
| OSS | `OPTIMIZE` compaction since Delta 1.2, `ZORDER BY` since 2.0; auto compaction in OSS 3.x (`delta.autoOptimize.autoCompact`) with OSS-specific settings |

### Z-ordering

Z-order is a space-filling curve (interleaving the bits of the ranks of multiple columns) that sorts rows so that rows close in *all* Z-order columns are stored close together, tightening per-file min/max ranges on each of those columns, so **data skipping** can discard more files for filters on any subset of them.

```
Sort by (a, b):             files are tight on a, but b spans the whole range per file
Z-order by (a, b):          each file covers a small rectangle in (a, b) space -> filters on a OR b OR both skip well
```

Guidance:
- Choose columns used often in selective filters/joins and with **high cardinality** (partition columns are not useful to Z-order; low-cardinality columns are better partitioned/clustered).
- Effectiveness drops with more columns (typically 1-4 max); only columns with **statistics** collected (the first 32 columns by default, `delta.dataSkippingNumIndexedCols`, or `delta.dataSkippingStatsColumns`) work.
- Z-order is applied within the OPTIMIZE scope (partition); cost is a full rewrite of the data it processes (expensive, run on a schedule), and later appends are not Z-ordered until the next run.
- For new tables on Databricks, prefer **liquid clustering** (Section 14); Z-order and partitioning are not compatible with liquid clustering on the same table.

### Data skipping: why layout matters

Partitioning, Z-order and liquid clustering all exist to make **data skipping** effective. When a file is written, Delta stores its `numRecords` and per-column `minValues`/`maxValues`/`nullCount` in the `add` action. At planning time, a filter such as `customer_id = 42` is checked against each file's `[min, max]` range, and files that cannot contain 42 are never opened. The check costs nothing at execution time, but it only works if the values are **clustered**: when every file holds a random sample of customers, every file's range is roughly `[1, 10_000_000]` and nothing is skipped.

```text
unclustered            clustered by customer_id
file  min   max        file  min      max
f1    3     9.9M       f1    1        1.2M
f2    11    9.8M       f2    1.2M     2.5M     <- WHERE customer_id = 42 reads only f1
f3    1     10M        f3    2.5M     3.7M
```

Predicates that defeat skipping, even on a well-clustered column:

```sql
-- Skips: column compared to a literal
SELECT * FROM orders WHERE order_ts >= '2025-06-01' AND order_ts < '2025-06-02';
-- Usually does not skip: function wrapped around the column hides it from the min/max check
SELECT * FROM orders WHERE date_format(order_ts, 'yyyy-MM-dd') = '2025-06-01';
-- Does not skip: column beyond the first 32 (no stats collected) unless listed in delta.dataSkippingStatsColumns
```

Delta can rewrite some simple expressions, and generated columns let a filter on the base column prune by the derived partition column. Don't rely on that. Write range predicates on the raw column. To see whether it worked, compare "files read" and "files pruned" in the Spark UI SQL tab or the Databricks query profile.

### Verify benefit

```sql
-- operationMetrics in DESCRIBE HISTORY: numFilesAdded/Removed, filesAdded.min/max/avg, zOrderStats
-- Query-side: Spark UI SQL tab "files pruned"/"number of files read"; query profile on Databricks SQL
DESCRIBE HISTORY main.sales.orders LIMIT 5;
```

---

## 10. Delta table properties and configuration

Table properties are stored in `metaData.configuration` (set via `TBLPROPERTIES` / `ALTER TABLE SET TBLPROPERTIES`); session confs under `spark.databricks.delta.*` (Databricks) or `spark.databricks.delta.*` / `spark.delta.*` (OSS naming overlaps; check docs per version).

| Property | Default | Meaning |
|---|---|---|
| `delta.logRetentionDuration` | `interval 30 days` | how long log history (commit/checkpoint files) is kept |
| `delta.deletedFileRetentionDuration` | `interval 7 days` | minimum age before unreferenced data files can be vacuumed |
| `delta.checkpointInterval` | `10` | commits between checkpoints |
| `delta.autoOptimize.optimizeWrite` | unset (platform-dependent) | write-time file sizing |
| `delta.autoOptimize.autoCompact` | unset | post-write compaction |
| `delta.targetFileSize` | auto | target file size for OPTIMIZE/rewrites |
| `delta.tuneFileSizesForRewrites` | auto | smaller files for merge-heavy tables |
| `delta.dataSkippingNumIndexedCols` | `32` | number of leading columns with stats |
| `delta.dataSkippingStatsColumns` | unset | explicit list of columns for stats (overrides the count) |
| `delta.enableChangeDataFeed` | `false` | record row-level changes (Section 12) |
| `delta.enableDeletionVectors` | platform-dependent (often `true` for new UC tables on recent DBR) | merge-on-read deletes (Section 13) |
| `delta.columnMapping.mode` | `none` | `name`/`id` for rename/drop |
| `delta.appendOnly` | `false` | forbid `UPDATE`/`DELETE`/`MERGE` modifications (still allows `OPTIMIZE`/`VACUUM`) |
| `delta.isolationLevel` | `WriteSerializable` | concurrency isolation (`Serializable` stricter) |
| `delta.randomizeFilePrefixes` / `delta.randomPrefixLength` | `false` / `2` | S3 key-prefix spreading for old S3 throttling behaviour (largely obsolete) |
| `delta.compatibility.symlinkFormatManifest.enabled` | `false` | generate manifests for Presto/Athena-style readers |
| `delta.enableRowTracking` | `false` | stable row IDs (needed by some features) |
| `delta.feature.<name>` | | explicitly enable a table feature (`'supported'`) |
| `delta.parquet.compression.codec` / Spark Parquet codec | `snappy` (OSS) | compression codec (Databricks defaults to `zstd` on newer runtimes; check) |

Selected session confs (Databricks naming):

| Conf | Default | Meaning |
|---|---|---|
| `spark.databricks.delta.schema.autoMerge.enabled` | `false` | automatic schema evolution on merge/insert |
| `spark.databricks.delta.retentionDurationCheck.enabled` | `true` | VACUUM safety check |
| `spark.databricks.delta.properties.defaults.*` | | default table properties for newly created tables, e.g. `spark.databricks.delta.properties.defaults.enableChangeDataFeed=true` |
| `spark.databricks.delta.optimizeWrite.enabled` | unset | session-wide optimised writes |
| `spark.databricks.delta.autoCompact.enabled` | unset | session-wide auto compaction |
| `spark.databricks.delta.replaceWhere.constraintCheck.enabled` | `true` | validate rows against `replaceWhere` |
| `spark.databricks.delta.merge.repartitionBeforeWrite.enabled` | version-dependent | repartition merge output by partition columns |
| `spark.databricks.delta.stats.skipping` | `true` | use stats for file skipping |
| `spark.databricks.delta.optimize.maxFileSize` | `1GB` | OPTIMIZE target |
| `spark.databricks.delta.optimize.minFileSize` | `1GB` (files below are compaction candidates) | |

OSS Delta configures via `spark.sql.extensions=io.delta.sql.DeltaSparkSessionExtension` and `spark.sql.catalog.spark_catalog=org.apache.spark.sql.delta.catalog.DeltaCatalog`:

```python
from pyspark.sql import SparkSession
spark = (SparkSession.builder
   .config("spark.sql.extensions", "io.delta.sql.DeltaSparkSessionExtension")
   .config("spark.sql.catalog.spark_catalog", "org.apache.spark.sql.delta.catalog.DeltaCatalog")
   .getOrCreate())          # + delta-spark package matching your Spark version (delta-spark_2.12/2.13 for Spark 3.5; 4.x for Spark 4)
```

Notes: defaults of several properties differ across Databricks Runtime versions and between managed and external tables, so rely on `DESCRIBE DETAIL`/`SHOW TBLPROPERTIES` for the effective state. Set defaults for new tables with `spark.databricks.delta.properties.defaults.<property>`. Property changes are commits (`SET TBLPROPERTIES`) and can conflict with concurrent writers (`MetadataChangedException`).

---

## 11. Delta Live Tables (DLT) — declarative pipelines

DLT is the Databricks declarative pipeline framework (more recently branded **Lakeflow Spark Declarative Pipelines**; the Python module and docs have moved between the names `dlt` and `pyspark.pipelines`, so check which API your runtime/pipeline supports). You declare datasets and their queries; the engine infers the dependency graph, provisions and manages compute, orchestrates updates, handles retries, applies data-quality expectations and maintains the tables.

### Dataset types

| Type | Semantics | Use for |
|---|---|---|
| **Streaming table** | Incremental: each input row processed once (append-only sources, Auto Loader, Kafka, other streaming tables); checkpoint managed by the pipeline | Bronze ingestion, append-only silver |
| **Materialized view** | Result of a batch query; the engine incrementally refreshes where possible (incremental refresh) else recomputes | Aggregations, joins, gold |
| **View / temporary table** | Not published; intermediate logic | Reusable query fragments |

### Pipeline definition in Python and SQL

```python
import dlt
from pyspark.sql import functions as F

@dlt.table(comment="Raw orders via Auto Loader")
def orders_bronze():
    return (spark.readStream.format("cloudFiles")
            .option("cloudFiles.format", "json")
            .option("cloudFiles.inferColumnTypes", "true")
            .load("/Volumes/main/landing/orders/"))

@dlt.table(comment="Validated orders")
@dlt.expect_or_drop("valid_amount", "amount >= 0")
@dlt.expect("has_customer", "customer_id IS NOT NULL")          # record violations, keep rows
@dlt.expect_or_fail("pk_not_null", "order_id IS NOT NULL")      # fail the update
def orders_silver():
    return (dlt.read_stream("orders_bronze")
            .withColumn("order_date", F.to_date("order_ts"))
            .dropDuplicates(["order_id"]))

@dlt.table
def daily_revenue():
    return dlt.read("orders_silver").groupBy("order_date").agg(F.sum("amount").alias("revenue"))
```
```sql
CREATE OR REFRESH STREAMING TABLE orders_bronze
AS SELECT * FROM STREAM read_files('/Volumes/main/landing/orders/', format => 'json');

CREATE OR REFRESH STREAMING TABLE orders_silver (
  CONSTRAINT valid_amount EXPECT (amount >= 0) ON VIOLATION DROP ROW,
  CONSTRAINT pk_not_null  EXPECT (order_id IS NOT NULL) ON VIOLATION FAIL UPDATE
) AS SELECT * FROM STREAM(orders_bronze);

CREATE OR REFRESH MATERIALIZED VIEW daily_revenue
AS SELECT order_date, sum(amount) AS revenue FROM orders_silver GROUP BY order_date;
```

### Expectations

Three policies: **warn** (`expect`: keep rows, record metric), **drop** (`expect_or_drop`), **fail** (`expect_or_fail`). Metrics land in the pipeline event log (a Delta table), queryable for data-quality dashboards. Expectations are row-level SQL boolean expressions (no cross-row checks).

### CDC with `APPLY CHANGES` (AUTO CDC)

```python
dlt.create_streaming_table("customers_silver")
dlt.apply_changes(
    target="customers_silver",
    source="customers_cdc_bronze",
    keys=["customer_id"],
    sequence_by=F.col("event_seq"),                 # handles out-of-order events
    apply_as_deletes=F.expr("op = 'DELETE'"),
    except_column_list=["op", "event_seq"],
    stored_as_scd_type=1)                           # or 2 for history with __START_AT / __END_AT
```
Newer docs name this `create_auto_cdc_flow` / `AUTO CDC INTO`; the semantic is the same. It handles ordering, deletes (optionally tombstones), and SCD type 1/2 without hand-written `MERGE`.

### Operational model

- Pipelines run in **triggered** (run once and stop) or **continuous** mode; development mode (reuse cluster, no retries) vs production mode.
- Compute: serverless pipelines or classic clusters (`enhanced autoscaling`); Photon recommended.
- Target: a Unity Catalog schema (`catalog.schema`); datasets are UC-managed tables.
- Full refresh vs incremental update; `pipelines.reset.allowed = false` on a table to protect against accidental full refresh; selective refresh of specific tables.
- Limits/gotchas: you do not control the checkpoint location; a table is written by one pipeline (single owner); arbitrary side effects in dataset functions are discouraged (functions may be evaluated for planning); no `foreachBatch` sinks in the classic model (there are newer sink APIs); mixing `dlt.read` (batch) and `dlt.read_stream` semantics changes incremental behaviour.
- Comparison to hand-built Structured Streaming + jobs: less boilerplate, built-in quality metrics and lineage, automatic dependency ordering and retries; less control over exotic logic and scheduling; DBU pricing tier considerations apply.

---

## 12. Change Data Feed (CDF)

CDF records **row-level changes** between table versions so downstream consumers can process only changes (incremental ETL, CDC propagation, audit).

### Enabling CDF

```sql
ALTER TABLE main.sales.orders SET TBLPROPERTIES (delta.enableChangeDataFeed = true);
CREATE TABLE ... TBLPROPERTIES (delta.enableChangeDataFeed = true);
-- or for all new tables in a session:
SET spark.databricks.delta.properties.defaults.enableChangeDataFeed = true;
```
Only changes made **after** enabling are captured; history before is not backfilled.

### Reading the change feed

```python
changes = (spark.read.format("delta")
    .option("readChangeFeed", "true")
    .option("startingVersion", 41)        # or startingTimestamp; endingVersion / endingTimestamp optional
    .table("main.sales.orders"))
changes.select("order_id", "amount", "_change_type", "_commit_version", "_commit_timestamp").show()
```
```sql
SELECT * FROM table_changes('main.sales.orders', 41, 45);       -- inclusive version range
SELECT * FROM table_changes('main.sales.orders', '2025-06-01', '2025-06-02');
```

Extra columns: `_change_type` in {`insert`, `update_preimage`, `update_postimage`, `delete`}, `_commit_version`, `_commit_timestamp`.

Worked example. Suppose v41 inserts order 7 with amount 10, v42 runs `UPDATE ... SET amount = 15 WHERE order_id = 7`, and v43 deletes it:

```sql
SELECT order_id, amount, _change_type, _commit_version
FROM table_changes('main.sales.orders', 41, 43) ORDER BY _commit_version, _change_type;
```

```text
order_id  amount  _change_type       _commit_version
7         10      insert             41
7         10      update_preimage    42
7         15      update_postimage   42
7         15      delete             43
```

### Streaming consumption

The usual pattern is to stream the feed and `MERGE` each micro-batch into a downstream table. Because one micro-batch can span several commits, collapse the changes to the **last change per key** before merging:

```python
from delta.tables import DeltaTable
from pyspark.sql import functions as F, Window

def apply_changes_downstream(batch_df, batch_id):
    w = Window.partitionBy("order_id").orderBy(F.col("_commit_version").desc())
    last = (batch_df.filter("_change_type != 'update_preimage'")
                    .withColumn("rn", F.row_number().over(w)).filter("rn = 1").drop("rn"))
    (DeltaTable.forName(batch_df.sparkSession, "main.gold.orders_mirror").alias("t")
        .merge(last.alias("s"), "t.order_id = s.order_id")
        .whenMatchedDelete(condition="s._change_type = 'delete'")
        .whenMatchedUpdate(condition="s._change_type != 'delete'",
                           set={"amount": "s.amount", "status": "s.status"})
        .whenNotMatchedInsert(condition="s._change_type != 'delete'",
                              values={"order_id": "s.order_id", "amount": "s.amount", "status": "s.status"})
        .execute())

(spark.readStream.format("delta").option("readChangeFeed", "true")
   .option("startingVersion", "latest").table("main.sales.orders")
   .writeStream.foreachBatch(apply_changes_downstream)
   .option("checkpointLocation", "/Volumes/main/chk/orders_mirror")
   .trigger(availableNow=True).start())
```

This assumes `order_id` is unique in the source table, so one commit yields at most one non-preimage row per key and ordering by `_commit_version` is enough. If the source can hold duplicate keys, add a deterministic tiebreaker column. Delta does not enforce primary keys.

### Storage mechanics

- For append-only commits and whole-file deletes, CDF is **computed from the log** (the added/removed files) — no extra files written.
- For `UPDATE`/`DELETE`/`MERGE` that rewrite files, Delta writes **change data files** (`_change_data/` folder, `cdc` actions) containing only the changed rows with their `_change_type`, so the feed is not "the whole rewritten file".
- Subject to **VACUUM** retention for `_change_data` files and the log retention: reading changes for versions whose files were vacuumed fails.
- Storage overhead: extra Parquet per DML.

### Pitfalls and patterns

1. Pre/postimage: for updates you get both rows; for propagating to a target `MERGE`, filter `_change_type != 'update_preimage'`, then keep the **latest change per key** (`row_number() over (partition by key order by _commit_version desc)`) because a batch spanning several versions can contain multiple changes per key.
2. Schema changes: additive changes are visible; non-additive changes (rename/drop with column mapping) restrict CDF reads over those versions.
3. `OPTIMIZE`/`VACUUM` commits have `dataChange=false` and do not appear as changes. Compaction does not generate false updates.
4. `RESTORE` produces changes (rows re-inserted/deleted) in CDF.
5. Don't confuse CDF with Delta streaming source: a plain streaming read of a table that receives updates/deletes fails (`ignoreChanges`/`skipChangeCommits` or CDF are needed): `skipChangeCommits=true` ignores commits that delete/modify; CDF is the correct way to consume them.
6. For SCD2 or audit across long periods, don't rely on CDF alone: retention bounds it. Persist the changes downstream.
7. CDF + deletion vectors: supported; changes are computed correctly for DV-based deletes.

---

## 13. Deletion vectors

### How deletion vectors work

Without DVs, deleting one row from a 1 GB file rewrites the file (copy-on-write). With **deletion vectors**, Delta writes a small side structure (a compressed Roaring bitmap of row indexes within that file) and records it in the file's `add` action (`deletionVector` field: storage type, path/offset or inline, cardinality). Readers filter out those rows at scan time (merge-on-read). The physical purge occurs later during `OPTIMIZE`, `REORG TABLE ... APPLY (PURGE)` or auto-compaction (rewriting the file without the rows).

```
before:  file F (1,000,000 rows)
DELETE one row -> new add(F, deletionVector={cardinality:1, ...})   (no rewrite)
read:    scan F, skip rows in the bitmap
later:   OPTIMIZE / PURGE -> rewrite F as F' without the row, drop the DV
```

### Enabling deletion vectors

```sql
ALTER TABLE main.sales.orders SET TBLPROPERTIES ('delta.enableDeletionVectors' = true);
REORG TABLE main.sales.orders APPLY (PURGE);       -- materialise soft deletes; then VACUUM to physically remove old files
```
Notes: it upgrades the table protocol (reader v3 / writer v7 with the `deletionVectors` feature): older readers cannot read the table. Default enablement depends on the platform (Databricks enables DVs by default for new tables on recent runtimes; OSS requires explicit enablement; supported in OSS Delta 2.3+ for reads, 2.4+/3.x for DML writes). `ALTER TABLE ... DROP FEATURE deletionVectors` is available but requires purging and waiting out a history-retention period.

### What benefits

| Operation | Gain |
|---|---|
| `DELETE` / `UPDATE` / `MERGE` touching few rows per file | Much less write amplification and faster commits (Photon can use predictive I/O to speed up updates/deletes: `UPDATE` is implemented as DV-mark + insert of the new row version) |
| Concurrent writers | With row tracking/DVs, Databricks supports **row-level concurrency** (fewer `ConcurrentAppend/DeleteRead` conflicts) |
| GDPR/DSAR deletions | Fast logical delete, then purge + VACUUM to physically remove |

### Costs of deletion vectors

- Reads must apply DVs (slight overhead until compaction). Table with many DV'd files should be optimised regularly.
- `OPTIMIZE` rewrites files with DVs (and resets them), `VACUUM` is required afterward to reclaim.
- Interoperability: external engines must support DVs (Trino/Athena/Redshift Spectrum/Iceberg-uniform readers vary).
- Time travel and CDF still work (versions reference file + DV pairs).
- Interaction with `MERGE`: with DVs enabled, `MERGE` marks matched rows as deleted and writes updated rows to new files, rather than rewriting the old file; combined with low-shuffle merge, this makes selective merges cheap.

### Deletion vectors vs soft-delete columns

DVs are an *engine-level* physical mechanism; they are invisible to queries. An `is_deleted` flag column is an *application-level* soft delete (rows remain queryable, readers must filter). Use DVs for cost; use a flag for auditability/business semantics.

---

## 14. Liquid clustering

Replaces `PARTITIONED BY` and `ZORDER BY` with a flexible, evolvable clustering layout.

```sql
CREATE TABLE main.sales.orders (order_id BIGINT, customer_id BIGINT, order_ts TIMESTAMP, amount DECIMAL(18,2))
CLUSTER BY (customer_id, order_ts);

ALTER TABLE main.sales.orders CLUSTER BY (customer_id);        -- change keys; existing data is not rewritten immediately
ALTER TABLE main.sales.orders CLUSTER BY NONE;                 -- turn off
OPTIMIZE main.sales.orders;                                     -- incrementally clusters unclustered/new data
OPTIMIZE main.sales.orders FULL;                                -- re-cluster everything (e.g. after changing keys)
CREATE TABLE ... CLUSTER BY AUTO;                               -- automatic liquid clustering (Databricks, UC managed + Predictive Optimization): the platform chooses/changes keys
```
```python
df.write.format("delta").clusterBy("customer_id", "order_ts").saveAsTable("main.sales.orders")
(spark.readStream...writeStream.option("checkpointLocation", ckpt).clusterBy("customer_id").toTable("main.sales.orders"))
```

### How it works (conceptually)

Data is organised by a space-filling-curve-based clustering of the chosen keys (Hilbert-curve-like in Databricks docs) into files; `OPTIMIZE` incrementally clusters only data that is not yet clustered (unlike Z-order which rewrites partitions repeatedly), tracking clustered state per file in the log (`clusteringProvider`, `domainMetadata` for the clustering columns). Changing the keys does not require a rewrite upfront: old files remain clustered by the old keys and are re-clustered when `OPTIMIZE` runs (use `FULL` to force).

### Why prefer it to partitioning + Z-order

| Concern | Partitioning/Z-order | Liquid clustering |
|---|---|---|
| Choosing keys | Fixed at creation; changing requires rewriting the table | Can change keys any time (`ALTER TABLE CLUSTER BY`) |
| High-cardinality keys | Catastrophic for partitions (small files) | Fine (files are clustered, not directories) |
| Skew in key distribution | Hot partitions/tiny partitions | Handled by file-level clustering |
| Incremental maintenance | Z-order reprocesses partitions | Incremental: only new/unclustered files |
| Concurrent writes | Partition-based isolation | Row-level concurrency with DVs |
| Small tables / unknown access patterns | Hard | Automatic option (`CLUSTER BY AUTO`) |

### Liquid clustering gotchas

- Not combinable with `PARTITIONED BY` or `ZORDER` on the same table.
- Clustering keys must be columns with collected statistics (default first 32 columns; reorder or set stats columns); up to **4** clustering columns (check current limit in docs).
- Clustering is applied on write **only for some paths** (e.g. large enough writes, `OPTIMIZE`, and clustering-on-write for `INSERT`/`CTAS` on newer runtimes); otherwise new data stays unclustered until `OPTIMIZE`. Streaming and small appends need regular `OPTIMIZE` (Predictive Optimization automates it for managed tables).
- Requires specific minimum runtime versions (GA on DBR 15.2+ per docs; Delta OSS support from 3.1 for creation/optimisation, with fewer features); older readers cannot read tables with clustering since it uses the `clustering` and `domainMetadata` table features (readers that ignore clustering can still read data; check feature compatibility).
- Choose keys by **query filter frequency** (and join keys), not by uniqueness alone; don't include more than needed.
- Time travel/CDF/streaming work as usual.
- Compare partition guidance: for most new tables on Databricks, avoid partitioning (unless table > ~1 TB with very regular partition filters and each partition >= 1 GB, or you need partition-level operations/lifecycle/ACL).

---

## 15. Delta Sharing

Delta Sharing is an **open protocol** (REST-based) for secure, cross-organisation sharing of live data without copying it to the recipient or requiring them to be on the same platform.

```
Provider                                            Recipient
 Delta table (UC)  -- Share (named set of tables) -->  Recipient (identified by token / OIDC / Databricks identity)
 Delta Sharing server (Databricks-hosted or OSS) issues short-lived pre-signed URLs to the underlying Parquet files
 Recipient clients (Spark, pandas, Power BI, Tableau, Databricks, Snowflake, etc.) read the files directly from cloud storage
```

Key points:

- **Protocol**: client calls the sharing server (list shares/schemas/tables, query table metadata and file list, optionally with predicate hints and limit) and receives pre-signed URLs; data bytes flow directly from the provider's object storage (so egress costs fall on the provider unless using cloud-specific features like Cloudflare R2 replication to avoid egress).
- **Modes in Databricks**: *Databricks-to-Databricks* (recipient is a UC metastore: uses Unity Catalog identity and sharing without tokens; supports sharing views, volumes, notebooks, models, and streaming reads) and *open sharing* (token-based, any client; tables and views).
- **UC objects**: `CREATE SHARE`, `ALTER SHARE ADD TABLE`, `CREATE RECIPIENT`, `GRANT SELECT ON SHARE ... TO RECIPIENT`; recipients mount a share as a **catalog** in their metastore.
- **History sharing / CDF / streaming**: `WITH HISTORY` shares include table history so recipients can time travel, stream (`readStream` with Delta Sharing format), and read CDF (provider must enable CDF).
- **Security**: bearer tokens or OAuth (OIDC federation) for open recipients; IP access lists, token expiry; row/column filtering through shared views or dynamic views; audit via UC audit logs.
- **Limitations**: shared tables are read-only; recipients on older clients may not support tables with advanced features (deletion vectors / column mapping require reader features support; providers can choose `responseFormat=delta` vs `parquet` modes); provider's storage egress and compute costs; no automatic cross-cloud replication unless configured.

```python
# Recipient (open sharing, Python)
import delta_sharing
profile = "/path/to/config.share"                      # JSON with endpoint + bearerToken
client = delta_sharing.SharingClient(profile)
client.list_all_tables()
pdf = delta_sharing.load_as_pandas(f"{profile}#share.schema.table")
sdf = delta_sharing.load_as_spark(f"{profile}#share.schema.table")   # needs the delta-sharing-spark connector
```
```sql
-- Provider (Unity Catalog)
CREATE SHARE retail_share COMMENT 'Orders for partners';
ALTER SHARE retail_share ADD TABLE main.sales.orders WITH HISTORY;
CREATE RECIPIENT partner_a;                                    -- returns activation link for open recipients
GRANT SELECT ON SHARE retail_share TO RECIPIENT partner_a;
-- Recipient (Databricks-to-Databricks)
CREATE CATALOG partner_data USING SHARE provider_x.retail_share;
```

---

## 16. Delta vs Iceberg vs Hudi

All three are open table formats providing ACID, schema evolution, time travel and snapshot-based metadata over Parquet (or ORC/Avro) files on object storage.

| Dimension | Delta Lake | Apache Iceberg | Apache Hudi |
|---|---|---|---|
| Origin | Databricks (2019), Linux Foundation | Netflix (2017), Apache | Uber (2016), Apache |
| Metadata | Ordered JSON log + Parquet checkpoints (`_delta_log`) | Tree: catalog pointer -> metadata JSON -> manifest list -> manifests (Avro) -> data files | Timeline (`.hoodie`) of instants + metadata table (HFile/Parquet-backed index) |
| Commit atomicity | Put-if-absent of next log file (needs store support/LogStore) | Atomic swap of the catalog's metadata pointer (catalog-dependent: Hive, Glue, REST, Nessie, Unity, Polaris...) | Timeline instants with lock providers for multi-writer |
| Concurrency | Optimistic, file/row-level conflict detection | Optimistic, snapshot isolation | OCC (plus non-blocking concurrency control in recent versions) |
| Partitioning | Hive-style dirs + liquid clustering | **Hidden partitioning** with partition transforms (`days(ts)`, `bucket(n, id)`), partition evolution without rewrite | Hive-style; record key-oriented layout |
| Update model | Copy-on-write; merge-on-read via deletion vectors | CoW and MoR (delete files: position and equality deletes; v3 adds deletion vectors) | **CoW and MoR** (log files + base files), native design for upserts |
| Upserts / indexing | `MERGE` (join based); no primary key index | `MERGE`/row-level ops via engines; equality deletes for streaming | Record-key **index** (bloom, bucket, simple, record-level) built for fast upserts and incremental pulls |
| Streaming | Strong with Spark Structured Streaming source/sink, CDF | Flink/Spark streaming sources and sinks; incremental reads via snapshots | Strong streaming ingestion (DeltaStreamer/HoodieStreamer), incremental queries |
| Table services | `OPTIMIZE`, `VACUUM`, auto compaction, clustering | `rewrite_data_files`, `expire_snapshots`, manifest rewrite | Compaction, clustering, cleaning as inline/async services |
| Time travel | Version/timestamp; retention via vacuum/log | Snapshot id/timestamp/branches/tags | Instant time queries |
| Branching/tagging | Not native (shallow clones as workaround) | Native branches and tags | Limited |
| Engines | Spark (best), Flink, Trino, Presto, Athena, Snowflake, BigQuery, Redshift (varying), Delta Kernel for new connectors | Widest: Spark, Flink, Trino, Presto, Snowflake, BigQuery, Athena, Dremio, StarRocks, DuckDB | Spark, Flink, Trino/Presto, Hive |
| Governance/catalogs | Unity Catalog (open-sourced), Hive, Glue | REST catalog spec, Polaris, Nessie, Glue, Unity Catalog (Iceberg REST) | Hive metastore, Glue, etc. |
| Interoperability | **UniForm**: Delta tables expose Iceberg (and Hudi) metadata for reads by Iceberg clients; Delta Sharing | Iceberg as common read format; Databricks managed Iceberg tables | XTable (Apache XTable, previously OneTable) translates metadata across formats |
| Sweet spot | Spark/Databricks-centred lakehouse, streaming + batch | Multi-engine, vendor-neutral analytics lakehouses, hidden partitioning | CDC-heavy, upsert-heavy, low-latency incremental pipelines |

Selection guidance:
1. **On Databricks**: Delta is the default and most optimised (Photon, Predictive Optimization, DLT). Enable **UniForm** (or use Databricks managed Iceberg) when other engines must read the same data as Iceberg.
2. **Multi-engine neutrality / vendor independence**: Iceberg's spec and catalog ecosystem are the broadest.
3. **High-volume record-level upserts with indexing**: Hudi's design targets it, though Delta with DVs/liquid clustering and Iceberg MoR have narrowed the gap.
4. Format convergence: Iceberg v3 adds deletion vectors and row lineage, aligning with Delta's design; interoperability layers (UniForm, XTable) reduce lock-in. Treat feature matrices as moving targets and verify against current versions.

---

## Deep-dive Q&A

**Q1 (Intermediate). How does Delta achieve atomic commits on object storage that has no multi-file transactions?**

Data files are written first and are invisible: a file only belongs to the table if an `add` action references it in a committed log entry. The commit is a single JSON file `N+1.json` created with put-if-absent (or atomic rename) semantics. Either the file exists (all actions visible) or it does not (none). Crashed writers leave orphan Parquet files that no snapshot references; `VACUUM` eventually deletes them. On stores lacking atomic create (historically S3 without conditional writes), multi-cluster safety needs an external coordinator (e.g. the DynamoDB-based LogStore in OSS) or platform-managed coordination (Databricks).

---

**Q2 (Intermediate). What is in a checkpoint, and what happens if `_last_checkpoint` is missing or stale?**

A checkpoint is a Parquet file holding the reconciled state at version N: `protocol`, `metaData`, all live `add` actions, un-expired `remove` tombstones and `txn`s. Readers load the newest checkpoint plus subsequent JSON commits. `_last_checkpoint` is only a hint to avoid listing the log; if missing or stale, the reader lists `_delta_log` to find the newest checkpoint, which is slower but correct. Checkpoints are written every `delta.checkpointInterval` (default 10) commits.

---

**Q3 (Advanced). Two jobs run `MERGE INTO` against the same table and one fails with `ConcurrentAppendException`. Explain why and give three remedies.**

Job B's merge read files matching its `ON` condition (at version R). Job A committed new files that *could* match B's read predicate before B committed. Under the isolation level in use, B's result might differ had it seen A's rows, so Delta rejects B. Remedies: (1) make the predicates provably disjoint by putting partition/clustering columns with literal constraints in `ON` (e.g. `t.region = 'EU'` for job A and `'US'` for job B), so they touch disjoint files; (2) enable deletion vectors/row tracking on Databricks to get row-level concurrency; (3) retry with backoff on `ConcurrentModificationException`, or serialise writers (single writer funnel via a queue/stream). Also consider `WriteSerializable` isolation if semantics permit.

---

**Q4 (Advanced). A `MERGE` fails with "Cannot perform Merge as multiple source rows matched and attempted to modify the same target row". Why, and what is the correct fix?**

Because the result would depend on which source row wins. Deduplicate the source to one row per merge key using a deterministic ordering (`row_number() over (partition by key order by event_ts desc, seq desc)`), or aggregate with `max_by`. Do not "fix" it by using `INSERT`-only merge or `DISTINCT` unless the duplicates are exact duplicates. Note the single unconditional `DELETE` clause case does allow multiple matches.

---

**Q5 (Advanced). Why is `DELETE FROM t WHERE user_id = 7` slow on a 20 TB table, and how do you make it fast?**

Without clustering on `user_id`, user 7's rows are spread across many files, and copy-on-write rewrites every file containing any such row (stats-based skipping cannot exclude files whose min/max range spans 7). Options: cluster by `user_id` (liquid clustering or Z-order) so relevant rows sit in few files; enable deletion vectors so the delete only writes bitmaps; batch many deletes into one `MERGE`/`DELETE ... WHERE user_id IN (...)`; for GDPR flows also run `REORG ... APPLY (PURGE)` and `VACUUM` afterwards for physical removal.

---

**Q6 (Intermediate). What does `VACUUM` actually remove, and why can lowering retention to 0 hours break running jobs?**

It removes data files unreferenced by the latest snapshot and older than the retention threshold. Readers and streams that began on an older snapshot still reference those files by path; if they are deleted, the query fails with a file-not-found error. A long-running batch query, a lagging stream, or a concurrent `OPTIMIZE`/rewrite are exposed. The safety check (`spark.databricks.delta.retentionDurationCheck.enabled`) prevents retention below the configured minimum (default 7 days) unless explicitly disabled.

---

**Q7 (Intermediate). `DESCRIBE HISTORY` shows a version from 20 days ago but `VERSION AS OF` fails. Why?**

Log retention (`delta.logRetentionDuration`, 30 days) keeps history metadata, but `VACUUM` with default `deletedFileRetentionDuration` (7 days) has deleted the data files those versions refer to. Time travel needs both. Extend both properties if you need a longer window, bearing in mind storage cost, or use `DEEP CLONE` for durable snapshots.

---

**Q8 (Advanced). Compare `mergeSchema` and `overwriteSchema`. When is each dangerous?**

`mergeSchema` adds new (nullable) columns and allows certain widening on append/merge; it cannot drop/rename or narrow. It can silently let a typo'd column name become a permanent new column. `overwriteSchema` replaces the schema (and, with overwrite, the data and possibly partitioning) and can destroy downstream compatibility (readers, streams relying on the old schema). Use `mergeSchema` in controlled Bronze ingestion and DDL migrations for Silver/Gold; use `overwriteSchema` only for deliberate rebuilds, ideally after a `DEEP CLONE` backup.

---

**Q9 (Advanced). Explain how column mapping makes rename/drop possible and what you give up.**

Logical column names are mapped to physical Parquet column names (`delta.columnMapping.mode = name`) via metadata in the schema (`delta.columnMapping.id` / `physicalName`). Renames change the logical name only; drops remove the column from the schema without rewriting files. Costs: protocol upgrade (readers need column mapping support), physical names in files are opaque (`col-<uuid>`), external tools reading raw Parquet get confusing columns, and streaming/CDF readers need schema tracking or restarts after non-additive changes.

---

**Q10 (Intermediate). How do you choose between partitioning, Z-order and liquid clustering for a new 5 TB table filtered by `event_date` and `customer_id`?**

On Databricks: `CLUSTER BY (event_date, customer_id)` (or `CLUSTER BY AUTO` on managed tables). It avoids the small-files risk of partitioning on `customer_id`, lets you change keys later, and incrementally clusters new data. Partition by date only if you require partition-level lifecycle (drop old partitions via metadata), partition-scoped ACLs, or run OSS/older engines without clustering support; in that case each partition should be at least ~1 GB and Z-order by `customer_id` within it.

---

**Q11 (Advanced). Why does streaming from a Delta table fail after an `UPDATE` on the source, and how do you resolve it?**

The Delta streaming source assumes append-only input; a commit that removes/rewrites files with `dataChange=true` would otherwise duplicate rows downstream, so the stream throws an error ("Detected a data update... This is currently not supported"). Options: `skipChangeCommits = true` (ignore such commits, losing those changes), consume the **Change Data Feed** (`readChangeFeed`) and handle `_change_type`, or restructure so the source is append-only (e.g. an events table feeding a state table). `OPTIMIZE` does not trigger the error because it sets `dataChange=false`.

---

**Q12 (Advanced). You enabled CDF yesterday, and a consumer starting at `startingVersion = 5` (before enablement) fails. Why?**

CDF only records changes committed after the property is set. Reading versions before that have no change data (and file-based inference of changes for those commits is not performed). Start from the enabling version or backfill with a snapshot read and then switch to CDF from that version.

---

**Q13 (Intermediate). What does `OPTIMIZE` do to concurrent readers and streams?**

Nothing visible: it commits `remove`/`add` pairs with `dataChange=false`, so snapshot readers see the same logical data, and streaming consumers ignore the rewrite. Concurrent appends succeed; concurrent updates/deletes touching the same files may conflict. Old files stay until `VACUUM`.

---

**Q14 (Advanced). Describe what data skipping needs in order to work, and three reasons it fails to prune.**

It needs per-file min/max/nullCount stats in the log for the filtered column (default first 32 columns; strings truncated), and a predicate of a form comparable to the stats (column vs literal; `=`, ranges, `IN`, `IS NULL`). Failure reasons: (1) data not clustered, so each file's min/max spans the full range; (2) the column is beyond the indexed column limit or the predicate wraps the column in a function/cast; (3) high-cardinality long strings with truncated stats or stats disabled; also stale/absent stats on files written by engines that do not write them (can be recomputed with `ANALYZE TABLE ... COMPUTE DELTA STATISTICS` on Databricks).

---

**Q15 (Advanced). How do deletion vectors change the cost model of `MERGE`, and what is the downside?**

Matched rows are marked deleted in a bitmap and the updated versions are written to new (small) files instead of rewriting whole files, so write cost scales with changed rows rather than touched files. Downside: reads must apply DVs; many DV-laden files and small new files degrade scans until `OPTIMIZE`/`REORG ... PURGE` runs; the protocol upgrade breaks older readers; VACUUM and purge needed for physical deletion (compliance).

---

**Q16 (Advanced). Explain `replaceWhere` vs dynamic partition overwrite vs `INSERT OVERWRITE` for idempotent daily loads.**

`replaceWhere` atomically deletes rows matching an explicit predicate and inserts the new data, validating that incoming rows satisfy the predicate; it works on non-partitioned and clustered tables too. Dynamic partition overwrite replaces only partitions that appear in the incoming data; it depends on partitioning and mistakes (an unexpected extra partition value in the data) overwrite unintended partitions. Full `overwrite` replaces the table. For retry-safe daily jobs use `replaceWhere` with a date predicate: re-running replaces the same slice with no duplicates.

---

**Q17 (Intermediate). How does Delta handle schema enforcement for `INSERT INTO` vs DataFrame `append`?**

`INSERT INTO` (and `insertInto`) is positional by default; `INSERT INTO ... BY NAME` and `DataFrameWriter.format("delta").mode("append")`/`saveAsTable` resolve by name. Type compatibility follows `spark.sql.storeAssignmentPolicy` (ANSI default raises errors on invalid casts/overflow). Extra columns fail unless `mergeSchema`; missing nullable columns are filled with NULL.

---

**Q18 (Advanced). What is the relationship between `RESTORE`, time travel and `VACUUM`, and is `RESTORE` rewriting data?**

`RESTORE` is a metadata operation that commits `add`/`remove` actions to make the table equal to the target version, reusing existing files; hence it requires those files still exist. It is itself a new version (and so reversible). It does not rewrite data. If `VACUUM` has deleted the files, `RESTORE` fails.

---

**Q19 (Advanced). When would you choose DLT / declarative pipelines over hand-written Structured Streaming jobs?**

Choose declarative pipelines when you want dependency inference, managed checkpoints, built-in expectations with metrics, automatic retries/backfill, CDC (`APPLY CHANGES`/AUTO CDC) with SCD handling, and lineage with less code. Choose hand-written jobs for custom sinks and logic (`foreachBatch` with arbitrary targets), strict control of triggers and checkpoint locations, multi-writer tables, or when running on OSS. Account for pricing/tier and the constraint that a table is owned by a single pipeline.

---

**Q20 (Intermediate). What are the main limitations of Delta Sharing?**

Read-only access; recipients' clients must support the table's reader features (deletion vectors, column mapping, etc.) or the provider must choose a compatible response format/share mode; egress costs borne by the provider; row/column security requires shared views or filtering strategies; history/streaming/CDF sharing require `WITH HISTORY` and the relevant table features; recipients see data as of the latest version by default (no automatic snapshot pinning).

---

## Worked examples

### Example 1 — Idempotent CDC upsert with dedup, DV-friendly layout and retries

**Goal.** Apply a micro-batch of Debezium-style change events (`op` in `c/u/d`, `ts_ms`, `lsn`) to `main.silver.customers` exactly once effectively, even if the batch is retried.

```python
from delta.tables import DeltaTable
from pyspark.sql import functions as F, Window

spark.sql("""
CREATE TABLE IF NOT EXISTS main.silver.customers (
  customer_id BIGINT NOT NULL, name STRING, email STRING, tier STRING, updated_ts TIMESTAMP, _lsn BIGINT)
CLUSTER BY (customer_id)
TBLPROPERTIES ('delta.enableDeletionVectors' = true, 'delta.enableChangeDataFeed' = true)
""")

def upsert_batch(batch_df, batch_id: int):
    w = Window.partitionBy("customer_id").orderBy(F.col("_lsn").desc())
    latest = (batch_df.withColumn("rn", F.row_number().over(w)).filter("rn = 1").drop("rn"))   # one row per key

    tgt = DeltaTable.forName(spark, "main.silver.customers")
    (tgt.alias("t")
        .merge(latest.alias("s"), "t.customer_id = s.customer_id")
        .whenMatchedDelete(condition="s.op = 'd'")
        .whenMatchedUpdate(condition="s.op IN ('u','c') AND s._lsn > t._lsn",      # ignore stale replays
            set={"name": "s.name", "email": "s.email", "tier": "s.tier",
                 "updated_ts": "s.updated_ts", "_lsn": "s._lsn"})
        .whenNotMatchedInsert(condition="s.op <> 'd'",
            values={"customer_id": "s.customer_id", "name": "s.name", "email": "s.email",
                    "tier": "s.tier", "updated_ts": "s.updated_ts", "_lsn": "s._lsn"})
        .execute())

(spark.readStream.table("main.bronze.customers_cdc")
      .writeStream.foreachBatch(upsert_batch)
      .option("checkpointLocation", "/Volumes/main/chk/customers_silver")
      .trigger(availableNow=True).start())
```

**Under the hood.**
1. Source dedup guarantees at most one source row per key, avoiding the "multiple source rows matched" error.
2. The `_lsn > t._lsn` guard makes replays of an old batch no-ops for updates (idempotence). A replayed delete finds no match and does nothing. A replayed insert finds the row it created earlier, and since `_lsn` is equal rather than greater, it is a no-op. One edge case: if a key was deleted and an older `c`/`u` event for it is replayed later, there is no target row to compare against, so it is re-inserted. If that matters, keep a soft-delete tombstone row (`is_deleted = true`, `_lsn`) instead of physically deleting.
3. Pass 1 of the merge joins on `customer_id`; because the table is clustered by `customer_id`, only files whose min/max range overlaps the batch keys are candidates. With deletion vectors, matched rows are marked deleted and new row versions go to new small files, so write amplification is proportional to changed rows.
4. CDF is enabled, so downstream consumers can read `update_preimage/postimage/delete` rows.
5. If the micro-batch is retried after a driver crash (checkpoint offsets not committed), `foreachBatch` re-runs the same batch with the same `batch_id`; the `_lsn` guard keeps the merge idempotent. For blind-append sinks you would use `txnAppId`/`txnVersion` instead.
6. Maintenance: run `OPTIMIZE main.silver.customers` regularly (or rely on Predictive Optimization), which clusters new files and purges DVs.

### Example 2 — Reading the log: reconstructing what happened

Suppose these commits exist:

```
v0: protocol, metaData, add f1, add f2          (CREATE TABLE + INSERT)
v1: add f3                                       (append)
v2: remove f1, add f4                            (UPDATE rewrote f1 -> f4)
v3: remove f2, remove f3, add f5                 (OPTIMIZE compaction, dataChange=false)
```
```python
import json, os, re

def live_files(log_dir: str, as_of: int | None = None) -> set[str]:
    """Replay JSON commits 0..as_of. Teaching aid only: ignores checkpoints, so it
    fails once log cleanup has deleted early commits (use DeltaTable / Delta Kernel for real work)."""
    commit = re.compile(r"^(\d{20})\.json$")          # skips .crc, checkpoints, compacted logs
    versions = sorted(int(m.group(1)) for f in os.listdir(log_dir) if (m := commit.match(f)))
    live = set()
    for v in versions:
        if as_of is not None and v > as_of:
            break
        with open(os.path.join(log_dir, f"{v:020d}.json")) as fh:
            for line in fh:
                a = json.loads(line)
                if "add" in a:
                    live.add(a["add"]["path"])          # paths are URL-encoded relative paths
                elif "remove" in a:
                    live.discard(a["remove"]["path"])
    return live

log_dir = "/tmp/delta/orders/_delta_log"                # local path; use cloud SDKs for s3:// etc.
print(sorted(live_files(log_dir)))           # ['f4', 'f5']        (latest)
print(sorted(live_files(log_dir, as_of=2)))  # ['f2', 'f3', 'f4']  (v2)
```

Equivalent in SQL: `SELECT * FROM delta.`/lake/sales/orders` VERSION AS OF 2` reads `f2, f3, f4` (v2 state), while latest reads `f4, f5`. `RESTORE TO VERSION AS OF 1` would commit `remove f4, f5` and `add f1, f2, f3` (provided those files are not vacuumed, i.e. still within the retention period).

What each maintenance operation does here:
- `VACUUM` (after 7 days) deletes `f1, f2, f3` physically (unreferenced by v3 and older than retention); time travel to v0-v2 is then impossible even though `DESCRIBE HISTORY` still lists them.
- A streaming reader sees v2's change as an error (rewrite with `dataChange=true`) but ignores v3 (`dataChange=false`).
- A new checkpoint at v10 would contain only `f4, f5` plus tombstones within retention.

### Example 3 — Migrating a partitioned, Z-ordered table to liquid clustering safely

**Situation.** `main.events.clicks` (12 TB) is partitioned by `event_date` (about 1,000 partitions, 12 GB each) and Z-ordered by `user_id`. Queries filter by `user_id` and a date range; a new tenant-based filter pattern (`tenant_id`) has appeared and the hourly OPTIMIZE ZORDER cost is rising.

**Steps.**

```sql
-- 1. Safety: deep clone backup (cheap enough compared with risk)
CREATE TABLE main.backup.clicks_pre_lc DEEP CLONE main.events.clicks;

-- 2. Liquid clustering cannot be added to a partitioned table in place; create a new clustered table
CREATE TABLE main.events.clicks_lc
CLUSTER BY (tenant_id, user_id, event_ts)
TBLPROPERTIES ('delta.enableDeletionVectors' = true)
AS SELECT * FROM main.events.clicks;                     -- CTAS: clustering applied on write for this path

OPTIMIZE main.events.clicks_lc FULL;                     -- ensure everything is clustered
```
```python
# 3. Validate equivalence and performance with representative queries
a = spark.table("main.events.clicks").filter("user_id = 42 AND event_date >= '2025-05-01'").count()
b = spark.table("main.events.clicks_lc").filter("user_id = 42 AND event_ts >= '2025-05-01'").count()
assert a == b
```
```sql
-- 4. Cut over: pause writers, final incremental catch-up (MERGE/INSERT of new rows or replay the stream from a checkpoint offset),
--    then swap names (UC supports ALTER TABLE ... RENAME TO), or repoint views
ALTER TABLE main.events.clicks RENAME TO main.events.clicks_old;
ALTER TABLE main.events.clicks_lc RENAME TO main.events.clicks;
```

**Reasoning.** Partitioning by date plus Z-order on `user_id` only supports skipping on one added dimension and its OPTIMIZE reprocesses partitions. Clustering on `(tenant_id, user_id, event_ts)` lets the three filters prune, supports changing keys later, and makes `OPTIMIZE` incremental. Trade-offs: downstream readers need clustering-compatible clients, streams reading the old table must restart against the new table (new checkpoint, plan replay), and the migration needs a controlled cutover. Remove the old table only after the retention and validation window.

---

## Cheat sheet

| Task | Command / property | Notes |
|---|---|---|
| Create | `CREATE TABLE ... USING DELTA [CLUSTER BY (...)]` | UC managed preferred |
| Convert | `CONVERT TO DELTA parquet.`path`` | no rewrite |
| Clone | `SHALLOW CLONE` / `DEEP CLONE` | shallow = metadata only; deep = copy |
| Read history | `DESCRIBE HISTORY t`, `DESCRIBE DETAIL t` | |
| Time travel | `VERSION AS OF n`, `TIMESTAMP AS OF`, `t@vN` | needs files not vacuumed |
| Restore | `RESTORE TABLE t TO VERSION AS OF n` | new commit |
| Upsert | `MERGE INTO ... WHEN MATCHED / NOT MATCHED [BY SOURCE]` | dedup source; prune with ON |
| Selective overwrite | `replaceWhere`, `INSERT INTO ... REPLACE WHERE`, `partitionOverwriteMode=dynamic` | |
| Idempotent append | `txnAppId` + `txnVersion` | |
| Schema evolve | `mergeSchema`, `spark.databricks.delta.schema.autoMerge.enabled`, `overwriteSchema` | default autoMerge `false` |
| Rename/drop col | `delta.columnMapping.mode = name` | protocol upgrade |
| Constraints | `ADD CONSTRAINT ... CHECK`, `SET NOT NULL` | |
| Compact | `OPTIMIZE t [WHERE ...]`, `OPTIMIZE t FULL` | `FULL` for liquid |
| Z-order | `OPTIMIZE t ZORDER BY (c1, c2)` | not with clustering |
| Clustering | `CLUSTER BY (c...)`, `ALTER TABLE ... CLUSTER BY`, `CLUSTER BY AUTO` | not with partitions/Z-order |
| Vacuum | `VACUUM t [RETAIN n HOURS] [DRY RUN]` | default 7 days |
| Retention props | `delta.logRetentionDuration` (30d), `delta.deletedFileRetentionDuration` (7d) | time travel needs both |
| Checkpoint | `delta.checkpointInterval` (10) | |
| Stats | `delta.dataSkippingNumIndexedCols` (32), `delta.dataSkippingStatsColumns` | |
| Write sizing | `delta.autoOptimize.optimizeWrite`, `delta.autoOptimize.autoCompact`, `delta.targetFileSize` | |
| CDF | `delta.enableChangeDataFeed=true`; `readChangeFeed`, `table_changes()` | `_change_type`, `_commit_version` |
| Deletion vectors | `delta.enableDeletionVectors=true`; `REORG TABLE t APPLY (PURGE)` | protocol upgrade |
| Isolation | `delta.isolationLevel` (`WriteSerializable` default / `Serializable`) | |
| Append-only | `delta.appendOnly=true` | |
| Sharing | `CREATE SHARE`, `CREATE RECIPIENT`, `GRANT SELECT ON SHARE` | `WITH HISTORY` for CDF/streaming |
| Streaming ignore updates | `skipChangeCommits=true` | or use CDF |
| OSS setup | `DeltaSparkSessionExtension`, `DeltaCatalog` | match delta-spark to Spark version |
| Drop feature | `ALTER TABLE t DROP FEATURE f` | after purge + retention wait |

---

## Quiz

**1.** What makes a Parquet file part of a Delta table version?
- A. Being in the table directory
- B. Being referenced by an `add` action (and not later `remove`d) in the log
- C. Having a recent modification time
- D. Being listed in the Hive metastore

**2.** Default `delta.deletedFileRetentionDuration`?
- A. 1 day  B. 7 days  C. 30 days  D. 365 days

**3.** A `MERGE` fails with "multiple source rows matched". The correct fix is to:
- A. Increase shuffle partitions
- B. Deduplicate the source to one row per key deterministically
- C. Enable `mergeSchema`
- D. Run `VACUUM`

**4.** Which option changes a column from `STRING` to `INT` on an existing populated table via `mergeSchema`?
- A. Yes, automatically
- B. No; `mergeSchema` cannot make incompatible type changes
- C. Yes, with `overwriteSchema`
- D. Only in streaming writes

**5.** `OPTIMIZE` commits with `dataChange = false`. What is the consequence for streaming readers?
- A. They reprocess the compacted data
- B. They ignore those commits and do not see duplicates
- C. They fail
- D. They restart from version 0

**6.** To rename a column without rewriting data you need:
- A. `mergeSchema`
- B. Column mapping mode `name`
- C. `OPTIMIZE`
- D. Z-order

**7.** Which statement about deletion vectors is true?
- A. They physically delete rows immediately
- B. They mark rows deleted via a side bitmap; physical removal happens on rewrite (OPTIMIZE/PURGE) and later VACUUM
- C. They require partitioning
- D. They are readable by every Delta reader

**8.** With liquid clustering, how do you re-cluster all existing data after changing the keys?
- A. `OPTIMIZE t ZORDER BY`
- B. `OPTIMIZE t FULL`
- C. `VACUUM t`
- D. `ALTER TABLE t PARTITIONED BY`

**9.** Time travel to a version fails although `DESCRIBE HISTORY` lists it. Most likely cause:
- A. The log was corrupted
- B. VACUUM removed the data files
- C. CDF is enabled
- D. The table is managed

**10.** CDF row `_change_type` values for an update are:
- A. `update`
- B. `update_preimage` and `update_postimage`
- C. `delete` and `insert`
- D. `merge`

### Answers

<details markdown="1">
<summary>Show answers</summary>

1. **B** — The log, not the directory contents, defines table membership.
2. **B** — 7 days (`interval 7 days`); log retention is 30 days.
3. **B** — Ambiguity in which source row to apply must be removed by deterministic dedup.
4. **B** — Incompatible type changes are not allowed by `mergeSchema`; they need a rewrite or explicit migration.
5. **B** — `dataChange=false` rewrites are ignored by streaming sources, avoiding duplicates.
6. **B** — Column mapping decouples logical names from physical Parquet names, making rename metadata-only.
7. **B** — Soft deletion via bitmap, with purge on rewrite and VACUUM to remove old files.
8. **B** — `OPTIMIZE ... FULL` re-clusters all data in liquid-clustered tables.
9. **B** — History metadata outlives data files when VACUUM retention is shorter than log retention.
10. **B** — Updates yield a preimage and a postimage row.

</details>

---

## Scenario-based problems

### Scenario 1 — Nightly MERGE grows from 10 minutes to 3 hours (Debugging)

**Symptoms.** `MERGE INTO silver.orders t USING updates s ON t.order_id = s.order_id` runs nightly against a 15 TB table with ~2M updated rows (0.01% of the table). Run time grew steadily from 10 min to 3 h as the table grew. The Spark UI shows pass 1 scanning all files and pass 2 rewriting ~85% of files. Table is unpartitioned and unclustered; `order_id` is a random UUID-like key; rows touched are spread across all files.

<details markdown="1">
<summary>Solution</summary>

Cause: no file-level pruning on `order_id` (random keys; every file's min/max spans the domain), so pass 1 scans everything and pass 2 rewrites every file containing at least one updated row (almost all).

Fixes, in increasing effort:
1. **Add a pruning predicate based on business semantics**: updates only affect recent orders (e.g. `order_date >= current_date - 30`). Add `AND t.order_date >= '<literal>'` to the `ON` condition and cluster/partition by `order_date`.
2. **Cluster by the merge key or date**: `ALTER TABLE ... CLUSTER BY (order_date, order_id)` (if clustered table) and `OPTIMIZE`; for a hash/uuid key, clustering on the key still helps because sorting makes each file's range narrow.
3. **Enable deletion vectors** so pass 2 writes bitmaps + small new files rather than rewriting 85% of the data: `ALTER TABLE silver.orders SET TBLPROPERTIES ('delta.enableDeletionVectors' = true)`; run `OPTIMIZE` weekly to purge.
4. Use Photon and low-shuffle merge (default on current runtimes), a broadcast of `updates` if small.
5. `delta.tuneFileSizesForRewrites = true` for smaller target files so rewrites move less data per touched file.

```sql
ALTER TABLE silver.orders CLUSTER BY (order_date, order_id);
ALTER TABLE silver.orders SET TBLPROPERTIES ('delta.enableDeletionVectors' = true, 'delta.tuneFileSizesForRewrites' = true);
OPTIMIZE silver.orders FULL;
MERGE INTO silver.orders t USING updates s
  ON t.order_id = s.order_id AND t.order_date >= date_sub(current_date(), 30)
WHEN MATCHED THEN UPDATE SET *
WHEN NOT MATCHED THEN INSERT *;
```
Validate with `DESCRIBE HISTORY` operation metrics: `numTargetFilesRemoved`, `numTargetRowsCopied`, `scanTimeMs`, `rewriteTimeMs`.

**Correctness warning about fix 1.** Adding `t.order_date >= ...` to `ON` changes the meaning of the merge, not just its speed. An update for an order older than 30 days no longer matches, so it falls into `WHEN NOT MATCHED THEN INSERT` and creates a **duplicate** order. Apply the date bound only if the business rule truly guarantees that late updates never happen, or route out-of-window updates to a separate, slower merge (or a quarantine table). The same filter on the source side (`s.order_date >= ...`) is not a replacement either, because it doesn't prune the target.
</details>

### Scenario 2 — Coding: dedup and idempotent upsert from a replayable source (Coding)

**Problem.** A bronze table `bronze.orders_events(order_id, status, amount, event_ts, ingest_id)` receives duplicate and out-of-order events. Write a function that upserts into `silver.orders(order_id, status, amount, event_ts)` so that: (1) only the latest event per `order_id` in the batch is applied, (2) an older event never overwrites a newer one already in silver, (3) events with `status = 'CANCELLED_DELETE'` delete the row, (4) the function is safe to retry.

**Starter code**

```python
from delta.tables import DeltaTable
from pyspark.sql import functions as F, Window

def upsert_orders(batch_df, batch_id):
    # TODO
    pass
```

<details markdown="1">
<summary>Solution</summary>

```python
from delta.tables import DeltaTable
from pyspark.sql import functions as F, Window

def upsert_orders(batch_df, batch_id):
    w = (Window.partitionBy("order_id")
               .orderBy(F.col("event_ts").desc(), F.col("ingest_id").desc()))   # deterministic tiebreak
    latest = (batch_df.withColumn("rn", F.row_number().over(w))
                      .filter("rn = 1").drop("rn"))

    silver = DeltaTable.forName(spark, "silver.orders")
    (silver.alias("t")
        .merge(latest.alias("s"), "t.order_id = s.order_id")
        .whenMatchedDelete(condition="s.status = 'CANCELLED_DELETE' AND s.event_ts >= t.event_ts")
        .whenMatchedUpdate(
            condition="s.status <> 'CANCELLED_DELETE' AND s.event_ts > t.event_ts",
            set={"status": "s.status", "amount": "s.amount", "event_ts": "s.event_ts"})
        .whenNotMatchedInsert(
            condition="s.status <> 'CANCELLED_DELETE'",
            values={"order_id": "s.order_id", "status": "s.status",
                    "amount": "s.amount", "event_ts": "s.event_ts"})
        .execute())
```

Reasoning: dedup guarantees one source row per key (avoids the multiple-match error); `s.event_ts > t.event_ts` (strict) prevents stale events overwriting newer data and makes replays no-ops for updates; the delete clause is guarded likewise (`>=` so a delete at the same timestamp wins); unmatched deletes do not insert phantom rows. Retrying the same batch produces the same final state because every clause is conditional on event time. Use it with `foreachBatch` (`.option("checkpointLocation", ...)`). A caveat: a delete followed by a late-arriving older update re-inserts the row (since no match exists); if that matters, keep a tombstone (soft delete flag) rather than physically deleting.
</details>

### Scenario 3 — Accidental delete discovered 3 days later (Recovery)

**Symptoms.** A developer ran `DELETE FROM gold.revenue WHERE region IS NULL` intending a different table; discovered 3 days later after dashboards dropped. In the meantime, daily appends and one `OPTIMIZE` ran. Table retention settings are defaults. Business wants the deleted rows back but must keep the 3 days of new data.

<details markdown="1">
<summary>Solution</summary>

1. Find the bad commit: `DESCRIBE HISTORY gold.revenue` -> version V with `operation = DELETE`, predicate `region IS NULL`, `numDeletedRows`.
2. Files from version V-1 are still referenced by tombstones for 3 days (< 7-day retention) so time travel works. Do **not** `RESTORE` (that would lose the 3 days of appends).
3. Re-insert the deleted rows, using the pre-delete snapshot as the source, and avoid duplicates via anti-join/merge:

```sql
MERGE INTO gold.revenue t
USING (SELECT * FROM gold.revenue VERSION AS OF <V-1> WHERE region IS NULL) s
  ON t.txn_id = s.txn_id
WHEN NOT MATCHED THEN INSERT *;
```
(`txn_id` the table's business key; if no key exists, use a `REPLACE`-style approach: `INSERT INTO ... SELECT ... VERSION AS OF V-1 WHERE region IS NULL` since the rows are known to be absent now, after confirming no later load re-created them.)
4. Validate counts (`numDeletedRows` from history) and checksums vs the old snapshot.
5. Act quickly: `VACUUM` after day 7 would make recovery impossible. Prevent recurrence: restrict `MODIFY` privilege in Unity Catalog, protect critical tables with `delta.appendOnly` where applicable, require PR review for DML scripts, keep `DEEP CLONE` backups, and consider longer `deletedFileRetentionDuration` for gold tables.
</details>

### Scenario 4 — Streaming job fails after an upstream "fix" (Debugging)

**Symptoms.** A Structured Streaming job reading `bronze.events` (Delta) failed overnight: "Detected a data update (for example part-0000...) in the source table at version 812. This is currently not supported." Upstream team ran a one-off `UPDATE` to correct a field. The stream must continue with minimal data loss and no reprocessing of the entire table.

<details markdown="1">
<summary>Solution</summary>

The update commit rewrote files with `dataChange=true`, which the append-only streaming source refuses to process (it cannot tell new rows from rewritten ones).

Options:
1. If the correction does **not** need to be propagated downstream: restart with `.option("skipChangeCommits", "true")` on the source (the update commit is ignored; new appends continue).
2. If it must be propagated: enable CDF on the source (`delta.enableChangeDataFeed = true`) and switch the reader to `readChangeFeed`, handling `update_postimage` and deletes in the sink (`foreachBatch` + `MERGE`). Note the CDF would only exist for commits after enabling; for the already-committed version 812 you need a one-off backfill (compute the delta between versions 811 and 812 with `EXCEPT`, apply to the sink).
3. Longer term: agree with upstream that Bronze is append-only; corrections go in as new events (Silver resolves via latest-wins), never in-place updates.

After switching, keep the same checkpoint location (the option changes affect the reading behaviour but the checkpointed offsets remain valid for `skipChangeCommits`; switching to CDF requires a new checkpoint or `startingVersion` and a one-time reconciliation).
</details>

### Scenario 5 — Coding: replaceWhere reload with validation (Coding)

**Problem.** A daily job reloads `events` for date `D` from a corrected source. The table is clustered (not partitioned) and receives concurrent appends for other dates from a streaming job. Implement an idempotent, atomic reload that cannot write rows outside `D`, and verify that concurrent streaming appends do not break it.

**Starter code**

```python
def reload_day(spark, d: str, src_df):
    # TODO: replace only day d atomically
    pass
```

<details markdown="1">
<summary>Solution</summary>

```python
from pyspark.sql import functions as F

def reload_day(spark, d: str, src_df):
    pred = f"event_date = '{d}'"
    out = src_df.filter(pred)                                   # guarantee the predicate
    (out.write.format("delta").mode("overwrite")
        .option("replaceWhere", pred)                           # atomic delete+insert
        .saveAsTable("main.events.clicks"))
    # verification
    cnt = spark.table("main.events.clicks").filter(pred).count()
    assert cnt == out.count(), f"count mismatch for {d}"
```

Reasoning: `replaceWhere` makes the delete and insert one commit, so readers never see an empty day; it validates that all written rows satisfy the predicate (constraint check, default on), and re-running yields the same final state (idempotent). Concurrent streaming appends for *other* dates are blind appends of files that cannot match `event_date = D`; Delta's conflict check evaluates the reload's read predicate against concurrently added files' partition/stats information; with a clustered table, the check is stats-based, so appended files whose date range includes `D` could trigger `ConcurrentAppendException`. Mitigations: catch `ConcurrentAppendException` and retry (appends of other dates will pass on retry), run the reload while the stream is paused, or ensure the streaming job writes only recent dates beyond `D`. If the table is partitioned by `event_date`, conflict detection is exact and concurrent appends to other partitions never conflict. Under `WriteSerializable`, appends rarely conflict with such overwrites; verify via commit info.
</details>

### Scenario 6 — Storage cost spike after enabling CDF and deletion vectors (Cost/Design)

**Symptoms.** A 40 TB table receiving heavy daily `MERGE`s grew by 25% in a month after enabling CDF and DVs; no data growth in the source. Time-travel retention was set to 90 days "for audit".

<details markdown="1">
<summary>Solution</summary>

Contributors: (1) 90-day `deletedFileRetentionDuration` retains every rewritten file for 90 days (copy-on-write churn can multiply storage); (2) CDF writes change files for each `MERGE` (`_change_data/`) retained until vacuumed; (3) DV files and un-purged soft-deleted rows add overhead until `OPTIMIZE`/`PURGE`; (4) `OPTIMIZE` rewrites create more tombstoned files.

Actions: quantify with `DESCRIBE DETAIL` (live size) vs actual storage size (cloud inventory) to measure the "vacuumable" overhead; reduce `deletedFileRetentionDuration` to the true operational need (7-14 days) and implement audit via explicit snapshots (`DEEP CLONE` monthly) or CDF-derived history tables rather than 90 days of time travel on a 40 TB table; run `REORG ... APPLY (PURGE)` + `VACUUM`; turn CDF off if no consumer reads it, or consume and persist; schedule `VACUUM` (Predictive Optimization if on UC managed tables). Review `delta.logRetentionDuration` (small effect: JSON only).
</details>

---

## Prevent a late update from reviving a deletion

A delete at source version 12 precedes a delayed update from version 11. Physically removing the target row also removes the comparison point for a later MERGE. Keep a tombstone with the latest version until the replay horizon has passed. This model assumes a unique source order per key.

```python
state = {}
for key, version, value in [("A", 12, None), ("A", 11, "old")]:
    if key not in state or version > state[key][0]:
        state[key] = (version, value)
print(state)
print([k for k, (_, v) in state.items() if v is not None])
```

```text
{'A': (12, None)}
[]
```

## Review questions

**1. Why deduplicate each source batch first?**

Multiple source rows could match the same target. Pick the latest complete state deterministically and quarantine conflicting ties.

**2. Can you use the Delta commit version as source order?**

A delayed delivery can commit later. Keep the producer sequence separately from the order of table commits.

**3. What else determines whether an old snapshot is readable?**

Its log history and referenced files must remain available. Test restoration against the oldest promised snapshot before reducing retention.

## References

- Delta Lake documentation (open source): https://docs.delta.io/
- Delta Lake protocol specification (GitHub): https://github.com/delta-io/delta/blob/master/PROTOCOL.md
- Delta Lake GitHub repository: https://github.com/delta-io/delta
- Databricks documentation, Delta Lake on Databricks: https://docs.databricks.com/
- Delta Sharing project: https://delta.io/sharing/ and protocol repo https://github.com/delta-io/delta-sharing
- Apache Iceberg documentation: https://iceberg.apache.org/docs/latest/
- Apache Hudi documentation: https://hudi.apache.org/docs/overview
- Apache Spark documentation: https://spark.apache.org/docs/latest/
- Armbrust et al., "Delta Lake: High-Performance ACID Table Storage over Cloud Object Stores" (PVLDB 2020)
- Armbrust et al., "Lakehouse: A New Generation of Open Platforms that Unify Data Warehousing and Advanced Analytics" (CIDR 2021)
- Book: *Delta Lake: The Definitive Guide* (Denny Lee, Tristen Wentling, Scott Haines, Prashanth Babu; O'Reilly)
