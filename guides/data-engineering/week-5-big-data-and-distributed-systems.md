# Week 5 — Big Data Processing & Distributed Systems

> **Theme:** Master distributed data processing with Spark, Kafka, and stream processing frameworks  
> **Schedule:** 8 hours/day, Monday–Friday | Weekend project sessions  
> **Tools needed:** PySpark (local), Docker (Kafka, Flink), Java/Scala basics helpful, 16GB+ RAM recommended

---

## Day 21 (Mon) — Apache Spark Fundamentals

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Why Spark? The evolution from MapReduce: in-memory processing, lazy evaluation, DAG-based execution. Spark ecosystem: Spark Core, Spark SQL, Spark Streaming/Structured Streaming, MLlib, GraphX. Spark vs. MapReduce: 10–100x performance improvements. Spark's role in the modern data stack. |
| **Hour 2** | 60 min | **Theory:** Spark architecture — Driver program (SparkContext/SparkSession), Cluster Manager (Standalone, YARN, Mesos, Kubernetes), Executors (JVM processes on worker nodes). Application → Job → Stage → Task hierarchy. How Spark distributes work across a cluster. |
| **Hour 3** | 60 min | **Theory:** RDD fundamentals — Resilient Distributed Datasets. Properties: immutable, distributed, fault-tolerant (lineage), lazily evaluated. Transformations (map, filter, flatMap, reduceByKey, groupByKey, join) vs. Actions (collect, count, take, saveAsTextFile, reduce). Narrow vs. wide transformations and shuffle. |
| **Hour 4** | 60 min | **Theory:** DataFrames and Datasets — schema-aware, optimized API built on RDDs. DataFrame = Dataset[Row]. PySpark DataFrame API: `select()`, `filter()`, `groupBy()`, `agg()`, `join()`, `withColumn()`, `orderBy()`. Column expressions. UDFs (User Defined Functions) and why to avoid them when possible (serialization overhead). |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Install PySpark locally (`pip install pyspark`). Create a SparkSession. Load a large CSV dataset (>1GB — use NYC taxi data or generate with Python). Explore: `printSchema()`, `show()`, `describe()`, `count()`. Perform basic transformations: filter rows, select columns, add computed columns. |
| **Hour 6** | 60 min | **Hands-on:** DataFrame operations practice. (1) Group by pickup location, compute average fare and trip count. (2) Join trip data with zone lookup table. (3) Window function: rank top 10 pickup locations by revenue per month. (4) Pivot: create a month × location revenue matrix. (5) Save results as Parquet with partitioning by month. |
| **Hour 7** | 60 min | **Hands-on:** RDD operations (for understanding, not daily use). Create an RDD from a text file. (1) Word count using flatMap → map → reduceByKey. (2) Compute average using map → aggregate. (3) Join two RDDs. Compare execution time and code complexity: RDD vs. DataFrame for the same operations. |
| **Hour 8** | 60 min | **Practice & Review:** Explore the Spark UI (localhost:4040). Examine: Jobs tab (DAG visualization), Stages tab (shuffle details), Storage tab (cached data), SQL tab (query plans). Run a complex query and trace its execution through the UI. Document what you observe. Summarize RDD vs. DataFrame vs. Dataset. |

### Resources
- 📖 *Learning Spark, 2nd Edition* — Jules Damji et al. (O'Reilly) ⭐ Essential
- 📖 *Spark: The Definitive Guide* — Bill Chambers & Matei Zaharia
- 🔗 [PySpark Documentation](https://spark.apache.org/docs/latest/api/python/)
- 🎥 [Spark Tutorial — freeCodeCamp](https://www.youtube.com/results?search_query=apache+spark+tutorial+freecodecamp) — YouTube
- 🔗 [NYC Taxi Dataset](https://www.nyc.gov/site/tlc/about/tlc-trip-record-data.page) — Large dataset for practice
- 📝 [Spark By Examples](https://sparkbyexamples.com/) — PySpark code examples

---

## Day 22 (Tue) — Advanced Spark & Performance Tuning

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Catalyst optimizer — how Spark optimizes queries. Four phases: Analysis → Logical Optimization → Physical Planning → Code Generation. Logical optimizations: predicate pushdown, column pruning, constant folding, filter reordering. Viewing query plans: `explain()`, `explain(True)` for all phases. |
| **Hour 2** | 60 min | **Theory:** Tungsten execution engine — whole-stage code generation (compiles query plans to Java bytecode), off-heap memory management, cache-aware computation. How Tungsten avoids JVM object overhead. Understanding the Physical Plan: WholeStageCodegen, Scan, Filter, Project, Exchange (shuffle), Sort, Aggregate. |
| **Hour 3** | 60 min | **Theory:** Partitioning and shuffling — `repartition()` vs. `coalesce()`. Understanding shuffle: hash partitioning, range partitioning. Shuffle's impact on performance (disk I/O, network transfer, serialization). `spark.sql.shuffle.partitions` (default 200). Bucketing: pre-partitioned tables that avoid shuffle on joins. `partitionBy()` for write-time partitioning. |
| **Hour 4** | 60 min | **Theory:** Join strategies — (1) Broadcast Hash Join (small table broadcast to all executors, fastest), (2) Sort-Merge Join (large-large joins, both sides sorted), (3) Shuffle Hash Join (one side fits in memory after shuffle). Broadcast hint: `broadcast()`. Data skew handling: salting technique (add random prefix to skewed key, join, remove prefix). Adaptive Query Execution (AQE): auto-coalesce shuffle partitions, auto-optimize join strategy, auto-handle skew. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Query plan analysis. Write 5 queries of increasing complexity. For each: (1) Run `explain(True)` to see all plan phases, (2) Identify: scans, filters (pushdown or not?), joins (type?), shuffles (stages), aggregations. (3) Draw the execution plan on paper. |
| **Hour 6** | 60 min | **Hands-on:** Broadcast join optimization. (1) Join a large table (10M+ rows) with a small lookup table (1000 rows). Check the plan — is it using BroadcastHashJoin? (2) Force broadcast: `df_large.join(broadcast(df_small), ...)`. (3) Compare execution time: default join vs. broadcast join. (4) Experiment with `spark.sql.autoBroadcastJoinThreshold`. |
| **Hour 7** | 60 min | **Hands-on:** Handle data skew. (1) Create a skewed dataset (90% of rows have key = "A", 10% distributed across other keys). (2) Join with another table on the skewed key — observe slow performance in Spark UI (one task takes much longer). (3) Implement salting: add random suffix to skewed key, join, aggregate. (4) Enable AQE (`spark.sql.adaptive.enabled=true`) and compare. |
| **Hour 8** | 60 min | **Practice & Review:** Comprehensive tuning exercise. Given a slow Spark job (provided scenario): (1) Check Spark UI for bottlenecks, (2) Adjust `spark.sql.shuffle.partitions`, (3) Cache intermediate DataFrames where reused, (4) Replace UDFs with built-in functions, (5) Document before/after metrics. Create a "Spark Performance Tuning Checklist." |

### Resources
- 📖 *Learning Spark, 2nd Edition* — Ch. 7: Optimizing and Tuning Spark Applications ⭐
- 📖 *High Performance Spark* — Holden Karau & Rachel Warren
- 🎥 [Spark Performance Tuning — Databricks](https://www.youtube.com/results?search_query=spark+performance+tuning+databricks) — YouTube
- 🔗 [Spark UI Guide](https://spark.apache.org/docs/latest/web-ui.html)
- 🔗 [AQE in Spark 3.0](https://spark.apache.org/docs/latest/sql-performance-tuning.html#adaptive-query-execution)
- 📝 [Understanding Spark Joins](https://sparkbyexamples.com/spark/spark-sql-dataframe-join/)
- 📝 [Data Skew Solutions](https://medium.com/search?q=spark+data+skew+salting)

---

## Day 23 (Wed) — Spark SQL & Structured Streaming

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Spark SQL deep dive — `spark.sql()` for SQL queries, temporary views (`createOrReplaceTempView`), global temp views. Catalog API: `spark.catalog.listDatabases()`, `listTables()`. Hive Metastore integration. Managed vs. external tables. SQL window functions in Spark. |
| **Hour 2** | 60 min | **Theory:** Structured Streaming fundamentals — treat a live data stream as an unbounded table that keeps growing. Input sources: Kafka, files, socket, rate. Output sinks: Kafka, files (Parquet, Delta), console, memory, foreach. Triggers: default (micro-batch ASAP), fixed interval, once (batch-like), continuous (experimental, low-latency). |
| **Hour 3** | 60 min | **Theory:** Event-time processing — event time vs. processing time. Why event time matters (out-of-order events). Watermarks: `withWatermark("event_time", "10 minutes")` — tells Spark how late data can arrive. Effect on window aggregations: data arriving after watermark is dropped. Configuring watermark thresholds. |
| **Hour 4** | 60 min | **Theory:** Output modes and state management — Append mode (only new rows, no updates), Complete mode (full result table, for aggregations), Update mode (only changed rows). Stateful operations: windowed aggregations, stream-stream joins, deduplication. State store backends: HDFS (default), RocksDB. Checkpointing for fault tolerance. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Spark SQL exercises. Create temporary views from DataFrames. Write SQL queries: (1) Multi-table joins with SQL syntax, (2) Window functions (running total, rank, percentile), (3) CUBE and ROLLUP for multi-dimensional aggregations, (4) Pivot tables. Compare SQL vs. DataFrame API for the same queries. |
| **Hour 6** | 60 min | **Hands-on:** Build a basic streaming pipeline. Use the `rate` source (generates rows at a specified rate). Apply transformations: filter, add computed columns. Write to console sink in append mode. Then switch to a file source: monitor a directory for new JSON files, process them as they arrive, write output as Parquet. |
| **Hour 7** | 60 min | **Hands-on:** Windowed streaming aggregation. Generate simulated e-commerce events (order_id, product_id, amount, event_time) as JSON files. Build a streaming query that: (1) Reads events, (2) Computes 5-minute tumbling window aggregations (total revenue, order count per window), (3) Uses watermark of 2 minutes for late data, (4) Writes results to Delta Lake. Monitor the query: `query.status`, `query.lastProgress`. |
| **Hour 8** | 60 min | **Practice & Review:** Stream-stream join exercise. Create two streams: orders (order_id, customer_id, amount, order_time) and shipments (order_id, shipped_time). Join orders with shipments within a 24-hour time range using event-time watermarks. Write joined results to Delta Lake. Document: How does Spark handle state for stream-stream joins? What happens to unmatched orders? |

### Resources
- 📖 *Learning Spark, 2nd Edition* — Ch. 8: Structured Streaming ⭐
- 📖 *Streaming Systems* — Tyler Akidau et al. (theory of watermarks and windows)
- 🔗 [Structured Streaming Programming Guide](https://spark.apache.org/docs/latest/structured-streaming-programming-guide.html)
- 🎥 [Structured Streaming Deep Dive](https://www.youtube.com/results?search_query=spark+structured+streaming+deep+dive) — YouTube
- 🔗 [Delta Lake Streaming Guide](https://docs.delta.io/latest/delta-streaming.html)
- 📝 Practice: Build a real-time dashboard data pipeline using Structured Streaming

---

## Day 24 (Thu) — Apache Kafka Fundamentals

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Why Kafka? The problem of point-to-point integrations. Kafka as a distributed event streaming platform. Use cases: messaging, activity tracking, metrics, log aggregation, stream processing, event sourcing, CDC. Kafka vs. traditional message queues (RabbitMQ, SQS): consumer groups, retention, replay. |
| **Hour 2** | 60 min | **Theory:** Kafka architecture — Brokers (servers forming the cluster), Topics (categories/feeds), Partitions (ordered, immutable sequence of records within a topic), Offsets (unique sequential ID per record per partition). Replication: leader and follower replicas, ISR (In-Sync Replicas), acks configuration. ZooKeeper role (legacy) and KRaft mode (ZooKeeper-less, Kafka 3.3+). |
| **Hour 3** | 60 min | **Theory:** Producers deep dive — partitioning strategy (key-based hash, round-robin, custom partitioner), batching (linger.ms, batch.size), compression (gzip, snappy, lz4, zstd), acknowledgments (acks=0, acks=1, acks=all), idempotent producer (enable.idempotence=true, exactly-once per partition), retries and ordering guarantees (max.in.flight.requests.per.connection). |
| **Hour 4** | 60 min | **Theory:** Consumers deep dive — Consumer groups (parallel consumption, one partition per consumer in group), offset management (auto commit vs. manual commit), rebalancing (when consumers join/leave), partition assignment strategies (range, round-robin, sticky, cooperative sticky). Exactly-once semantics: idempotent producer + transactional API. Consumer lag monitoring. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Set up Kafka locally using Docker Compose. Use Confluent Platform or Bitnami Kafka images. Start: ZooKeeper (or KRaft), 3 Kafka brokers. Create topics with different partition counts and replication factors. Use `kafka-topics.sh` to list, describe topics. |
| **Hour 6** | 60 min | **Hands-on:** Producer and consumer exercises. (1) Use `kafka-console-producer.sh` to send messages. (2) Use `kafka-console-consumer.sh` to read messages (from beginning, from latest). (3) Write a Python producer (`confluent-kafka` or `kafka-python`) that sends JSON events (user clicks) to a topic with key-based partitioning. (4) Write a Python consumer that reads and processes events. |
| **Hour 7** | 60 min | **Hands-on:** Consumer groups and partitions. (1) Create a topic with 6 partitions. (2) Start 3 consumers in the same group — observe each gets 2 partitions. (3) Add a 4th consumer — observe rebalancing. (4) Kill a consumer — observe remaining consumers take over its partitions. (5) Start a consumer in a different group — observe it gets all messages independently. |
| **Hour 8** | 60 min | **Hands-on:** Schema Registry and serialization. Set up Confluent Schema Registry (Docker). (1) Register an Avro schema for user events. (2) Modify the Python producer to serialize with Avro and register schemas. (3) Modify the consumer to deserialize with schema. (4) Evolve the schema: add a new optional field — demonstrate backward compatibility. |

### Resources
- 📖 *Kafka: The Definitive Guide, 2nd Edition* — Gwen Shapiro et al. (O'Reilly) ⭐ Essential
- 📖 *Designing Data-Intensive Applications* — Ch. 11: Stream Processing
- 🔗 [Apache Kafka Documentation](https://kafka.apache.org/documentation/)
- 🔗 [Confluent Developer](https://developer.confluent.io/) — Free tutorials and courses
- 🎥 [Kafka Tutorial — Conduktor](https://www.youtube.com/results?search_query=apache+kafka+tutorial+conduktor) — YouTube
- 🔗 [Confluent Docker Quick Start](https://docs.confluent.io/platform/current/platform-quickstart.html)
- 📝 [Kafka Python Client](https://docs.confluent.io/kafka-clients/python/current/overview.html)
- 🔗 [Kafka Connect Documentation](https://kafka.apache.org/documentation/#connect)

---

## Day 25 (Fri) — Stream Processing Frameworks: Flink, Kafka Streams, ksqlDB

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Apache Flink overview — true stream processing engine (not micro-batch). Architecture: JobManager, TaskManagers, slots. Flink's data model: DataStream API, Table API, SQL. Event-time processing with watermarks. Flink state management: keyed state (ValueState, ListState, MapState), operator state. Checkpointing and savepoints for exactly-once guarantees. |
| **Hour 2** | 60 min | **Theory:** Flink advanced concepts — windowing: tumbling, sliding, session, global windows. Triggers and evictors. Process functions for fine-grained control. Broadcast state for slowly changing config data. Side outputs for splitting streams. Flink SQL and dynamic tables. CEP (Complex Event Processing) library for pattern detection. |
| **Hour 3** | 60 min | **Theory:** Kafka Streams — lightweight stream processing library (no separate cluster needed, runs in your application). KStream (record stream) vs. KTable (changelog stream). Operations: map, filter, flatMap, groupByKey, aggregate, join (KStream-KStream, KStream-KTable, KTable-KTable). State stores (RocksDB). Interactive queries for serving state. Exactly-once with Kafka transactions. |
| **Hour 4** | 60 min | **Theory:** ksqlDB — SQL-based stream processing on Kafka. CREATE STREAM, CREATE TABLE from Kafka topics. Push queries (continuous) vs. pull queries (point lookups). Windowed aggregations. Joins. Materialized views. Connectors. When to use: simple transformations, prototyping, teams without JVM expertise. Comparison: Flink vs. Spark Streaming vs. Kafka Streams vs. ksqlDB. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Set up Flink locally (Docker or standalone). Write a simple Flink application (Python PyFlink or Java/Scala): read from a socket/file source, apply transformations (filter, map, keyBy), write to a sink. Use the Flink Web UI to monitor job execution, checkpoints, and backpressure. |
| **Hour 6** | 60 min | **Hands-on:** Flink windowed aggregation. Build a real-time analytics pipeline: (1) Generate events (user_id, event_type, timestamp) to a socket or Kafka topic. (2) Flink reads events, applies watermarks. (3) Compute 1-minute tumbling window aggregations: event count per user per window. (4) Handle late events with allowed lateness. Write results to console or file. |
| **Hour 7** | 60 min | **Hands-on:** Build a fraud detection prototype. Use Kafka as source. Events: (transaction_id, user_id, amount, merchant, timestamp). Detect suspicious patterns: (1) More than 3 transactions within 1 minute for the same user (use Flink CEP or window aggregation), (2) Transaction amount > 3x the user's average (use keyed state). Output alerts to a separate Kafka topic. |
| **Hour 8** | 60 min | **Practice & Review:** ksqlDB hands-on. Start ksqlDB from Docker Compose (Confluent). Create a STREAM from a Kafka topic. Run continuous aggregation queries. Create a materialized TABLE from aggregated stream. Run pull queries against the table. Compare the developer experience: writing the same logic in Flink vs. ksqlDB. Create a stream processing framework comparison chart. |

### Resources
- 📖 *Stream Processing with Apache Flink* — Fabian Hueske & Vasiliki Kalavri (O'Reilly) ⭐
- 📖 *Kafka Streams in Action* — Bill Bejeck (Manning)
- 📖 *Streaming Systems* — Tyler Akidau et al. (theory) ⭐
- 🔗 [Apache Flink Documentation](https://nightlies.apache.org/flink/flink-docs-stable/)
- 🔗 [Kafka Streams Documentation](https://kafka.apache.org/documentation/streams/)
- 🔗 [ksqlDB Documentation](https://docs.ksqldb.io/)
- 🎥 [Apache Flink Tutorial](https://www.youtube.com/results?search_query=apache+flink+tutorial+for+beginners) — YouTube
- 📝 [Flink Playground](https://nightlies.apache.org/flink/flink-docs-stable/docs/try-flink/local_installation/)

---

## Weekend — Review & Capstone Mini-Project

### Saturday (4–6 hours) — Build

**Project: Complete Streaming Data Pipeline**

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | **Ingestion layer:** Set up Kafka with 3 brokers (Docker Compose). Create topics: `raw-events` (12 partitions), `processed-events` (6 partitions), `alerts` (3 partitions). Write a Python event generator that simulates an e-commerce platform: page views, add-to-cart, purchases, with realistic timestamps and occasional out-of-order events. Produce to `raw-events` with Avro serialization. |
| **Hours 3–4** | **Processing layer:** Build a Spark Structured Streaming application that: (1) Reads from `raw-events` Kafka topic, (2) Deserializes Avro using Schema Registry, (3) Applies watermarks (5 minutes), (4) Computes sliding window aggregations: revenue per 5-minute window with 1-minute slide, (5) Detects anomalies: purchase amount > 2 standard deviations, (6) Writes processed data to Delta Lake (Silver layer), (7) Writes alerts to `alerts` Kafka topic. |
| **Hours 5–6** | **Serving layer:** Create Gold-layer Delta tables: hourly revenue summary, real-time product performance, customer session analysis. Set up a simple dashboard (Jupyter notebook with plotly or Streamlit) that queries the Gold tables and auto-refreshes. Test the full pipeline end-to-end: produce events → Kafka → Spark → Delta Lake → Dashboard. Verify late data handling works correctly. |

### Sunday (3–4 hours) — Document & Review

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | Documentation: Architecture diagram, data flow with latency at each stage, exactly-once guarantee analysis, capacity planning (events/sec throughput), failure recovery scenarios (what happens if Spark crashes? Kafka broker dies?). |
| **Hours 3–4** | Week 5 retrospective. Can you explain: Spark's Catalyst optimizer? Kafka consumer group rebalancing? Flink checkpointing? Watermarks and late data? If not, revisit. Prepare for Week 6: review Docker, Terraform basics, cloud provider free tiers. |

---

## Week 5 Checklist

- [ ] Understand Spark architecture: driver, executors, stages, tasks
- [ ] Can write PySpark DataFrame operations fluently
- [ ] Can read and optimize Spark execution plans (Catalyst, Tungsten)
- [ ] Can handle data skew with salting and AQE
- [ ] Understand Spark Structured Streaming: watermarks, windows, output modes
- [ ] Can set up Kafka: brokers, topics, producers, consumers, consumer groups
- [ ] Understand Kafka producers: partitioning, acks, idempotency
- [ ] Understand Kafka consumers: offsets, rebalancing, exactly-once
- [ ] Can set up Schema Registry with Avro serialization
- [ ] Have hands-on experience with Flink or Kafka Streams
- [ ] Completed the streaming pipeline capstone project

---

## Combine partial averages correctly

Two workers report different sample counts. Averaging their final averages gives the smaller partition equal influence. Send a sum and count per partition, then divide once after merging.

```python
parts = [[100], [0, 0, 0, 0]]
pairs = [(sum(p), len(p)) for p in parts]
print(sum(s / n for s, n in pairs) / len(parts))
print(sum(s for s, n in pairs) / sum(n for s, n in pairs))
```

```text
50.0
20.0
```

## Scenario-Based Interview Questions — Week 5

### Q1. Your Spark job processes 2TB of data daily but takes 6 hours. The cluster has 100 executors with 4 cores and 16GB each. Spark UI shows that 90% of the time is spent on one stage. What's happening?

**Answer:** This is almost certainly a **data skew** problem — one partition has significantly more data than others.

**Diagnosis from Spark UI:**
- Go to the **Stages** tab → click the slow stage.
- Check the **Task Duration** distribution: if median is 2 minutes but max is 5 hours, one task is processing a massively skewed partition.
- Check **Shuffle Read Size/Records** per task: one task reading 100GB while others read 1GB.

**Common causes:**
- A `JOIN` or `GROUP BY` on a column with a hot key (e.g., `user_id = NULL` for 30% of rows, or `country = 'US'` dominating).
- A `REPARTITION` or `COALESCE` that created uneven partitions.

**Fixes:**

1. **Salting (for joins on skewed keys):**

   ```python
   from pyspark.sql.functions import rand, concat, lit, col

   # Add random salt to the skewed key (0-9)
   skewed_df = large_df.withColumn("salt", (rand() * 10).cast("int"))
   skewed_df = skewed_df.withColumn("salted_key", concat(col("join_key"), lit("_"), col("salt")))

   # Explode the small table with all salt values
   small_exploded = small_df.crossJoin(spark.range(10).withColumnRenamed("id", "salt"))
   small_exploded = small_exploded.withColumn("salted_key", concat(col("join_key"), lit("_"), col("salt")))

   # Join on salted key — distributes the hot key across 10 partitions
   result = skewed_df.join(small_exploded, "salted_key")
   ```

2. **Adaptive Query Execution (Spark 3.0+):**

   ```python
   spark.conf.set("spark.sql.adaptive.enabled", "true")
   spark.conf.set("spark.sql.adaptive.skewJoin.enabled", "true")
   spark.conf.set("spark.sql.adaptive.skewJoin.skewedPartitionFactor", "5")
   spark.conf.set("spark.sql.adaptive.skewJoin.skewedPartitionThresholdInBytes", "256m")
   ```
   AQE automatically detects skewed partitions during shuffle and splits them.

3. **Filter/separate the hot key:**

   ```python
   hot_key_df = df.filter(col("key") == "hot_value")
   normal_df = df.filter(col("key") != "hot_value")
   # Process separately, union results
   result = normal_df.join(dim, "key").union(hot_key_df.crossJoin(dim.filter(col("key") == "hot_value")))
   ```

---

### Q2. Your Kafka consumer group has 10 consumers but the topic has 3 partitions. What happens to 7 of the consumers?

**Answer:** **7 consumers sit idle** — they receive no data.

**Kafka's partition assignment rule:** Each partition is assigned to exactly one consumer in a consumer group. With 3 partitions and 10 consumers:
- 3 consumers each get 1 partition (active).
- 7 consumers get no partitions (idle, wasting resources).

**Why this design:**
- A partition is the unit of parallelism in Kafka.
- Within a partition, messages are strictly ordered. If two consumers could read the same partition, order guarantees would break.
- Maximum useful consumers = number of partitions.

**Fixes:**
1. **Increase partitions to match consumers:** `kafka-topics.sh --alter --topic orders --partitions 10`. Now all 10 consumers are active.
   - **Caveat:** Increasing partitions changes key-based routing. Messages with the same key may land on different partitions than before. This breaks ordering guarantees for existing keys.

2. **Reduce consumers to match partitions:** If 3-way parallelism is sufficient, use 3 consumers.

3. **Planning:** Set partition count at topic creation based on expected throughput. Rule of thumb: 1 partition handles ~10MB/s. For 100MB/s target throughput, create 10 partitions.

**Consumer rebalancing:** If a consumer dies, Kafka reassigns its partition(s) to a remaining consumer. With 10 consumers and 3 partitions, 7 idle consumers serve as **hot standbys** — instant failover.

---

### Q3. Your Kafka topic receives 100K messages/second. The consumer is processing at only 50K messages/second and the consumer lag is growing. How do you scale?

**Answer:**

**Step 1 — Measure the bottleneck:**
```bash
# Check consumer lag
kafka-consumer-groups.sh --bootstrap-server broker:9092 --group my-group --describe
# Shows: CURRENT-OFFSET, LOG-END-OFFSET, LAG per partition
```

**Step 2 — Scale horizontally (add more consumers + partitions):**

If the topic has 10 partitions and 10 consumers but lag still grows, each consumer processes 5K msg/sec but receives 10K msg/sec:

```bash
# Increase partitions (allows more consumers)
kafka-topics.sh --alter --topic events --partitions 20

# Deploy 20 consumers (1 per partition)
# Each consumer now handles 5K msg/sec (100K / 20), which is within capacity
```

**Step 3 — Optimize consumer processing:**

1. **Batch processing:**

   ```python
   # Instead of processing one message at a time:
   consumer.poll(max_records=500, timeout_ms=1000)
   # Process 500 messages as a batch (bulk insert, batch API call)
   ```

2. **Async processing:**

   ```python
   # Consume → put in local queue → process asynchronously
   # Commit offsets after processing completes
   ```

3. **Reduce per-message overhead:**
   - If each message triggers a database query, batch the queries.
   - If calling an external API, batch API calls.

**Step 4 — Backpressure handling:**
If you can't scale consumers fast enough, implement backpressure:
- Pause consumption: `consumer.pause(partitions)` when internal queue is full.
- Resume when caught up: `consumer.resume(partitions)`.

**Long-term:** Auto-scale consumers based on lag using Kubernetes HPA with custom Kafka lag metrics.

---

### Q4. You're designing a Kafka-based event streaming platform. The team debates message format: JSON vs. Avro vs. Protobuf. What do you recommend and why?

**Answer:**

| Feature | JSON | Avro | Protobuf |
|---------|------|------|----------|
| **Serialization speed** | Slow (text parsing) | Fast (binary) | Fastest (binary, compiled) |
| **Message size** | Large (field names in every message) | Small (schema separate, no field names in data) | Smallest (most compact binary) |
| **Schema evolution** | No schema enforcement | Excellent (forward/backward compat with Schema Registry) | Good (numbered fields, additive) |
| **Human readability** | Yes (debug-friendly) | No (binary) | No (binary) |
| **Schema Registry** | N/A | Native support (Confluent) | Supported (Confluent 5.5+) |
| **Language support** | Universal | Best with JVM languages | Excellent across all languages (compiled codegen) |
| **Dynamic schema** | Yes (no pre-definition) | Requires schema definition | Requires .proto file + compilation |

**My recommendation by use case:**
- **Internal microservice events (recommended: Avro):**
  - Schema Registry enforces compatibility — a producer can't deploy a breaking change.
  - Compact binary format reduces Kafka storage and network costs.
  - Schema evolution is seamless (add optional fields, deprecate old ones).
  
- **Cross-team API events (recommended: Protobuf):**
  - Compiled code generation provides strong typing in every language.
  - Smallest message size for high-throughput scenarios.
  - gRPC integration if services also use gRPC.

- **Debug/development / low-volume (acceptable: JSON):**
  - Easy to debug with `kafka-console-consumer`.
  - No schema registry needed for prototyping.
  - **Never for production high-throughput** — 5-10x larger messages than Avro/Protobuf.

**Schema Registry setup (Avro):**
```python
from confluent_kafka.avro import AvroProducer

schema_str = '{"type":"record","name":"Order","fields":[{"name":"order_id","type":"string"},{"name":"amount","type":"double"}]}'

producer = AvroProducer({
    'bootstrap.servers': 'broker:9092',
    'schema.registry.url': 'http://schema-registry:8081'
}, default_value_schema=avro.loads(schema_str))

producer.produce(topic='orders', value={"order_id": "123", "amount": 99.99})
```

---

### Q5. Your Spark job reads from a Delta Lake table, performs aggregations, and writes results. The job fails with "OutOfMemoryError: Java heap space" on the driver. The executors are fine. What's wrong?

**Answer:** The **driver** is running out of memory, not the executors. This means data is being collected to the driver instead of staying distributed.

**Common causes:**

1. **`collect()` or `toPandas()` pulling all data to the driver:**

   ```python
   # Bad — pulls entire DataFrame to driver memory
   result = df.collect()  # 100M rows → driver OOM
   all_data = df.toPandas()  # Same problem
   
   # Fix — keep data distributed, write results directly
   df.write.parquet("s3://output/results")
   # Or collect only aggregated (small) results
   summary = df.groupBy("region").agg(count("*")).collect()  # 50 rows → fine
   ```

2. **`broadcast()` a large table:**

   ```python
   # Bad — broadcasts 10GB table to the driver, then to all executors
   result = df.join(broadcast(large_dim), "key")
   
   # Fix — only broadcast small tables (< 100MB)
   spark.conf.set("spark.sql.autoBroadcastJoinThreshold", "100m")  # Auto-broadcast only tables < 100MB
   ```

3. **Too many partitions causing driver overhead:**
   If the DataFrame has 100,000 partitions, the driver tracks metadata for each. Reduce: `df.coalesce(1000)`.

4. **Large accumulator or broadcast variable:**
   Custom accumulators that accumulate millions of values consume driver memory.

**Fix driver memory:**
```python
# Increase driver memory (but also fix the root cause!)
spark.conf.set("spark.driver.memory", "8g")
spark.conf.set("spark.driver.maxResultSize", "4g")  # Limit how much data can be collected
```

**Key principle:** The driver should never hold large datasets. It coordinates work; executors do the work.

---

### Q6. You need to join a 500GB fact table with a 50MB dimension table in Spark. What join strategy should Spark use, and how do you ensure it?

**Answer:** **Broadcast hash join** — broadcast the small 50MB dimension table to all executors.

**How it works:**
1. The driver reads the 50MB dimension table.
2. It broadcasts (sends) a copy to every executor.
3. Each executor joins its partition of the 500GB fact table with the local copy of the dimension — no shuffle needed.

**Ensuring broadcast join:**
```python
from pyspark.sql.functions import broadcast

# Explicit broadcast
result = fact_df.join(broadcast(dim_df), "customer_id")

# Or configure auto-broadcast threshold
spark.conf.set("spark.sql.autoBroadcastJoinThreshold", "100m")  # Auto-broadcast tables < 100MB
```

**Join strategies by table size (Spark chooses automatically based on statistics):**

| Small Table Size | Strategy | Shuffle? |
|------------------|----------|----------|
| < 10MB (default threshold) | Broadcast Hash Join | No shuffle |
| 10MB – 1GB | Shuffle Hash Join | Shuffle the smaller table |
| > 1GB both tables | Sort Merge Join | Shuffle both tables, then merge |

**Why broadcast is fastest:**
- No shuffle (network transfer) of the 500GB table.
- Each task does a hash lookup — O(1) per row.
- The 50MB table fits easily in executor memory.

**When NOT to broadcast:**
- If the "small" table is actually 5GB (too large to broadcast — causes driver/executor OOM).
- If the dimension table is used in a `LEFT ANTI JOIN` or `CROSS JOIN` (different optimization).
- If executors have limited memory and the broadcast copy competes with shuffle buffers.

---

### Q7. Your Kafka cluster has 3 brokers. A broker goes down during a write-heavy period. Some producers report errors. What happens to the data, and how does Kafka handle this?

**Answer:**

**What happens depends on the replication configuration:**

1. **Topic replication factor = 3 (recommended):** Each partition has 3 replicas across the 3 brokers. When one broker dies:
   - Partitions where the dead broker was the **leader** failover to an in-sync replica (ISR) on another broker. This takes seconds.
   - Partitions where the dead broker was a **follower** continue normally — the leader is on a live broker.
   - **No data loss** as long as ISR has ≥ 1 replica besides the dead one.

2. **Producer configuration determines error handling:**

   ```python
   # acks=all (safest): Wait for all ISR replicas to acknowledge
   producer = KafkaProducer(
       acks='all',  # Wait for all ISRs
       retries=5,
       retry_backoff_ms=100,
       enable_idempotence=True,  # Exactly-once producer semantics
   )
   ```
   - `acks=all` + `min.insync.replicas=2`: A write succeeds only if at least 2 replicas confirm. If the dead broker reduces ISR to 1, writes are rejected (safety over availability).
   - `acks=1`: Only the leader confirms. If the leader dies after acking but before replication, **data loss** is possible.
   - `acks=0`: Fire and forget. Fastest but data loss guaranteed during failures.

3. **Consumer impact:**
   - Consumers automatically reconnect to the new partition leaders.
   - Brief pause (seconds) during leader election.
   - No data loss from the consumer side (offsets are committed to `__consumer_offsets` topic, which is also replicated).

**Recovery:** When the dead broker comes back online, it rejoins as a follower and catches up from the current leader. No manual intervention needed.

**Best practice configuration:**
```
replication.factor=3
min.insync.replicas=2
acks=all
unclean.leader.election.enable=false  # Never elect an out-of-sync replica as leader
```

---

### Q8. You need to process a Kafka stream where each event must be processed exactly once and the result written to a database. How do you achieve exactly-once semantics end-to-end?

**Answer:** True end-to-end exactly-once requires coordination between Kafka and the external system:

**Kafka-to-Kafka exactly-once (built-in):**
```python
# Kafka Streams or Transactional Producer
producer = KafkaProducer(
    transactional_id="my-app-1",
    enable_idempotence=True,
    acks='all',
)
producer.init_transactions()

producer.begin_transaction()
producer.produce("output-topic", key, value)
producer.send_offsets_to_transaction(offsets, consumer_group_id)
producer.commit_transaction()
```
This atomically writes the output AND commits the consumer offset — if either fails, both roll back.

**Kafka-to-Database exactly-once (application-level):**
```python
def process_event(event):
    db_conn = get_connection()
    try:
        db_conn.begin()
        
        # 1. Check if already processed (idempotency check)
        exists = db_conn.execute(
            "SELECT 1 FROM processed_offsets WHERE topic=:t AND partition=:p AND offset=:o",
            t=event.topic, p=event.partition, o=event.offset
        )
        if exists:
            return  # Already processed, skip
        
        # 2. Process and write result
        result = transform(event.value)
        db_conn.execute("INSERT INTO results VALUES (:result)", result=result)
        
        # 3. Record the offset in the SAME transaction
        db_conn.execute(
            "INSERT INTO processed_offsets (topic, partition, offset) VALUES (:t, :p, :o)",
            t=event.topic, p=event.partition, o=event.offset
        )
        
        db_conn.commit()
    except:
        db_conn.rollback()
        raise
```

**Key insight:** The offset and the result are written in the same database transaction. If the transaction fails, neither is committed — the consumer re-reads the event and retries. If it succeeds, the idempotency check prevents reprocessing.

**Spark Structured Streaming approach:**
```python
df.writeStream \
    .format("delta") \
    .outputMode("append") \
    .option("checkpointLocation", "s3://checkpoints/my-stream") \
    .start()
```
Spark + Delta Lake provides exactly-once via checkpointing + idempotent writes.

---

### Q9. Your Spark job writes output to S3 but sometimes produces corrupt/partial files when the job fails mid-write. How do you ensure atomic writes?

**Answer:**

**Problem:** S3 is an object store — there's no "append" or "partial write." But Spark writes multiple files concurrently, and if a task fails mid-write, some output files exist and some don't (inconsistent state).

**Solution 1 — Use Delta Lake/Iceberg (best):**
```python
df.write.format("delta").mode("overwrite").save("s3://output/table")
```
Delta Lake provides **atomic commits** — either all files are written and the transaction log is updated, or none are visible. A failed write leaves the table in its previous state.

**Solution 2 — Spark's FileCommitProtocol:**
Spark uses a staging directory + rename pattern:
```python
# Configure the commit protocol
spark.conf.set("spark.sql.sources.commitProtocolClass", 
    "org.apache.spark.internal.io.cloud.PathOutputCommitProtocol")
spark.conf.set("spark.hadoop.mapreduce.outputcommitter.factory.scheme.s3a",
    "org.apache.hadoop.fs.s3a.commit.S3ACommitterFactory")
spark.conf.set("spark.hadoop.fs.s3a.committer.name", "magic")  # or "staging"
```

**How the S3A Committer works:**
- **Magic committer:** Tasks write to a temporary location within S3. On commit, S3 "completes" pending multipart uploads — atomic at the file level. If a task fails, the incomplete uploads are aborted.
- **Staging committer:** Tasks write to local disk first, then upload on commit. Safer but slower.

**Solution 3 — Write-audit-publish pattern:**
```python
# 1. Write to a staging location
df.write.parquet("s3://staging/output_20240315/")

# 2. Validate the output
count = spark.read.parquet("s3://staging/output_20240315/").count()
assert count == expected_count

# 3. "Publish" by updating a pointer/manifest (not moving files)
update_manifest("s3://staging/output_20240315/")  # Or rename/symlink
```

---

### Q10. Your company receives clickstream data at 500K events/second. You need to compute real-time metrics (page views per minute, unique visitors per hour) and also store raw events for batch analytics. Design the architecture.

**Answer:**

**Architecture: Lambda with Kafka as the backbone:**

```
Clickstream → Kafka (events topic, 50 partitions)
                ├── Flink/Spark Streaming → Real-time metrics → Redis → Dashboard
                └── S3 Sink Connector → S3 (Parquet) → Delta Lake → Batch analytics
```

**Real-time path (Flink):**
```java
// Flink: Page views per minute (tumbling window)
DataStream<Event> events = env.addSource(new FlinkKafkaConsumer<>("clicks", schema, props));

events
    .keyBy(e -> e.getPageUrl())
    .window(TumblingEventTimeWindows.of(Time.minutes(1)))
    .aggregate(new CountAggregate())
    .addSink(new RedisSink<>(redisConfig, new PageViewMapper()));

// Unique visitors per hour (session window + HyperLogLog)
events
    .keyBy(e -> "global")
    .window(TumblingEventTimeWindows.of(Time.hours(1)))
    .aggregate(new HyperLogLogAggregate("visitor_id"))
    .addSink(new RedisSink<>(redisConfig, new UniqueVisitorMapper()));
```

**Batch path (Kafka Connect → S3):**
```json
{
    "connector.class": "io.confluent.connect.s3.S3SinkConnector",
    "topics": "clicks",
    "s3.bucket.name": "data-lake",
    "s3.region": "us-east-1",
    "topics.dir": "bronze/clickstream",
    "flush.size": 100000,
    "rotate.interval.ms": 300000,
    "format.class": "io.confluent.connect.s3.format.parquet.ParquetFormat",
    "partitioner.class": "io.confluent.connect.storage.partitioner.TimeBasedPartitioner",
    "partition.duration.ms": 3600000,
    "path.format": "'year'=YYYY/'month'=MM/'day'=dd/'hour'=HH"
}
```

**Dashboard layer:**
- Redis stores pre-computed metrics (page views/min, unique visitors/hour).
- Grafana reads from Redis for real-time dashboards (< 1s refresh).
- Batch analytics in Snowflake/Databricks for historical analysis (daily aggregates, funnel analysis).

**Scale considerations at 500K events/sec:**
- Kafka: 50 partitions, 3x replication = ~1.5TB/hour. Retention: 7 days = ~250TB.
- S3 storage: ~500GB/hour compressed Parquet. Use lifecycle policies for old data.
- Flink: 20-30 task managers, checkpointing every 30 seconds.

---

### Q11. Your Spark job has 200 partitions but the cluster has 400 cores. Is this a problem? What about 10,000 partitions?

**Answer:**

**200 partitions with 400 cores:**
- **Underutilized cluster** — only 200 tasks run at a time, 200 cores idle.
- Each core processes one partition (task). With 200 partitions, you're using 50% of available parallelism.
- **Fix:** Repartition to ~400 (1 partition per core) or 800-1200 (2-3x cores for better load balancing):

  ```python
  df = df.repartition(800)
  ```

**10,000 partitions with 400 cores:**
- **Too many partitions** — causes overhead:
  - The driver manages 10,000 tasks (scheduling overhead, memory for task metadata).
  - Shuffle with 10,000 partitions creates 10,000 output files per stage — massive small file problem.
  - Each partition may have very little data (overhead exceeds processing time).
- **Fix:** Coalesce to reduce partitions:

  ```python
  df = df.coalesce(400)  # Reduce without shuffle
  # Or use repartition if data is skewed
  df = df.repartition(400)  # Reduces with shuffle (more even distribution)
  ```

**Partition sizing guidelines:**
- Target: **128MB–256MB per partition** for optimal performance.
- Formula: `num_partitions = total_data_size / 128MB`
- For 200GB data: 200,000 MB / 128 MB ≈ 1,600 partitions.
- Also consider: 2-4x the number of total cores for good parallelism.

**Spark 3.0+ Adaptive Query Execution (AQE):**
```python
spark.conf.set("spark.sql.adaptive.enabled", "true")
spark.conf.set("spark.sql.adaptive.coalescePartitions.enabled", "true")
spark.conf.set("spark.sql.adaptive.coalescePartitions.minPartitionSize", "64m")
```
AQE automatically coalesces small partitions after shuffle — you don't need to manually tune partition counts.

---

### Q12. You're processing event data with Spark Structured Streaming using event-time windows. Some events arrive 2 hours late. How do you handle late data without losing it or holding state forever?

**Answer:**

**Watermarking — the solution for late data:**
```python
from pyspark.sql.functions import window, col

df = spark.readStream \
    .format("kafka") \
    .load() \
    .selectExpr("CAST(value AS STRING)", "CAST(timestamp AS TIMESTAMP) AS event_time")

# Define watermark: allow data up to 2 hours late
result = df \
    .withWatermark("event_time", "2 hours") \
    .groupBy(window("event_time", "10 minutes")) \
    .count()
```

**How watermarking works:**
1. Spark tracks the maximum event time seen so far.
2. **Watermark = max_event_time - threshold (2 hours).**
3. Any event with event_time < watermark is dropped (too late to include in any window).
4. Windows are finalized and emitted when the watermark passes the window end time + threshold.
5. State for finalized windows is cleaned up — prevents unbounded state growth.

**Trade-offs:**
- **Large watermark (e.g., 24 hours):** Accepts very late data but holds state for all open windows for 24 hours. More memory, higher latency for window results.
- **Small watermark (e.g., 5 minutes):** Tight state, fast window finalization, but drops data arriving > 5 minutes late.

**What happens to dropped late data?**
- By default, silently dropped. Monitor `numRowsDroppedByWatermark` in the streaming query progress.
- To handle them: write late events to a separate "dead letter" stream for later batch reprocessing.

**Output modes:**
- `append` (default): Emit results only when windows are finalized (after watermark passes). Most efficient.
- `update`: Emit updated results as data arrives. More real-time but can emit many updates per window.
- `complete`: Re-emit the entire result table on every trigger. Only for small aggregations.

---

### Q13. Your Flink job processes payment transactions. It must guarantee that every payment is processed exactly once — even if the job crashes and restarts. How does Flink achieve this?

**Answer:** Flink provides **exactly-once processing guarantees** through **checkpointing + the Chandy-Lamport algorithm:**

**How checkpointing works:**

1. **Checkpoint barrier injection:** The Job Manager periodically injects "barrier" markers into the source streams.

2. **Barrier alignment:** When an operator receives barriers from all input channels:
   - It snapshots its state (e.g., current window contents, aggregation accumulators).
   - It forwards the barrier downstream.
   - All operators snapshot at the same logical point in the stream.

3. **State persistence:** Snapshots are stored in a durable backend (S3, HDFS):

   ```java
   env.setStateBackend(new EmbeddedRocksDBStateBackend());
   env.getCheckpointConfig().setCheckpointStorage("s3://checkpoints/payments/");
   env.enableCheckpointing(30000); // Every 30 seconds
   ```

4. **Recovery:** If the job crashes:
   - Restart from the last completed checkpoint.
   - Source (Kafka) rewinds to the offset stored in the checkpoint.
   - All operator states are restored from the snapshot.
   - Processing resumes as if the crash never happened — no duplicates, no data loss.

**For exactly-once output to external sinks (e.g., database):**
```java
// Two-Phase Commit Sink
FlinkKafkaProducer<String> producer = new FlinkKafkaProducer<>(
    "output-topic",
    new SimpleStringSchema(),
    properties,
    FlinkKafkaProducer.Semantic.EXACTLY_ONCE  // Uses Kafka transactions
);
```

**For database sinks without 2PC:** Use idempotent writes (UPSERT based on transaction ID). The checkpoint guarantees the job reprocesses from the right point; idempotent writes guarantee no duplicates in the database.

**Checkpoint tuning:**
- `checkpointInterval`: 30s (balance between recovery time and overhead).
- `minPauseBetweenCheckpoints`: 10s (prevent checkpoint storms).
- `checkpointTimeout`: 60s (fail if checkpoint takes too long).
- `unalignedCheckpoints`: true (Flink 1.11+ — reduces latency during backpressure).

---

### Q14. You're running a Spark job on EMR that reads from S3 and writes to S3. The job uses `groupByKey()` extensively. A senior engineer says this is a red flag. Why?

**Answer:** `groupByKey()` is one of the most expensive and dangerous operations in Spark:

**What `groupByKey()` does:**
```python
# Shuffles ALL data across the network, then groups
rdd.groupByKey()  # Returns (key, [list of all values])
```

**Why it's bad:**
1. **Full shuffle:** All values for each key are transferred across the network to a single executor. For a key with 1M values, all 1M values are sent to one node.
2. **Memory danger:** All values for a key must fit in memory at once. Large groups cause OOM.
3. **No local pre-aggregation:** Unlike `reduceByKey`, `groupByKey` doesn't combine values on the mapper side before shuffling.

**Example — counting words:**
```python
# BAD: groupByKey — shuffles every word occurrence across the network
rdd.map(lambda w: (w, 1)).groupByKey().mapValues(sum)
# For word "the" appearing 10M times: all 10M (the, 1) tuples are shuffled to one node

# GOOD: reduceByKey — pre-aggregates locally, then shuffles only partial sums
rdd.map(lambda w: (w, 1)).reduceByKey(lambda a, b: a + b)
# Each executor sums locally first: (the, 50000), then shuffles only one tuple per executor
```

**Data transferred comparison (10 executors, word "the" appears 10M times):**
- `groupByKey`: 10M tuples shuffled → 1 node.
- `reduceByKey`: 10 tuples (partial sums) shuffled → 1 node.
- **1,000,000x less data shuffled!**

**Alternatives to `groupByKey`:**
| Use Case | Instead of groupByKey | Use |
|----------|----------------------|-----|
| Sum values | `groupByKey().mapValues(sum)` | `reduceByKey(lambda a,b: a+b)` |
| Combine values | `groupByKey().mapValues(combine)` | `combineByKey()` |
| Aggregate | `groupByKey().mapValues(agg)` | `aggregateByKey()` |
| DataFrame equivalent | - | `df.groupBy("key").agg(sum("val"))` |

**When `groupByKey` IS okay:** When you genuinely need all values (e.g., collecting a list of items per user) AND the groups are small.

---

### Q15. Your Kafka topic has 100 partitions and you need to ensure that all events for the same customer are processed in order. How do you guarantee this?

**Answer:** **Use the customer_id as the Kafka message key.**

```python
producer.produce(
    topic='customer-events',
    key=customer_id.encode('utf-8'),  # Key determines partition
    value=event_data
)
```

**How it guarantees order:**
1. Kafka hashes the key and maps it to a partition: `partition = hash(key) % num_partitions`.
2. All events with the same customer_id go to the **same partition**.
3. Within a partition, Kafka guarantees **strict ordering** (FIFO).
4. Each partition is consumed by exactly one consumer in the group → events are processed in order.

**Caveats:**

1. **Partition count must not change:** If you increase partitions from 100 to 200, the hash mapping changes. Customer "C001" might move from partition 5 to partition 73. During the transition, events may be out of order. **Mitigation:** Plan partition count upfront; if you must change, drain the old topic first.

2. **Hot partitions:** If one customer has 1000x more events than others, their partition becomes a hotspot. **Mitigation:** 
   - Accept it (if the hot customer is a known entity).
   - Or use a sub-key: `key = customer_id + "_" + event_type` — distributes a customer's events across partitions but loses global customer ordering (order preserved only within each event_type).

3. **Consumer processing:** The consumer must process events sequentially within each partition (default behavior). If the consumer processes events in parallel (multi-threaded), order is NOT guaranteed. Process each partition's events single-threaded.

4. **Retries and ordering:** If a producer retries a failed send, it might reorder messages. Fix:

   ```python
   producer = KafkaProducer(
       enable_idempotence=True,
       max_in_flight_requests_per_connection=5  # With idempotence, order is preserved even with retries
   )
   ```

---

### Q16. Your Spark Structured Streaming job needs to join a real-time event stream with a slowly changing dimension table. How do you implement this?

**Answer:**

**Stream-static join (most common for slowly changing dimensions):**
```python
# Stream: Real-time events from Kafka
events_stream = spark.readStream.format("kafka") \
    .option("subscribe", "orders") \
    .load() \
    .selectExpr("CAST(value AS STRING)").select(from_json("value", schema).alias("data")).select("data.*")

# Static: Dimension table (updated daily in Delta Lake)
customers_dim = spark.read.format("delta").load("s3://warehouse/dim_customers")

# Join: Stream events with static dimension
enriched = events_stream.join(customers_dim, "customer_id", "left")
```

**Important behavior:**
- The dimension table is read **once at job start** and cached. If the dimension changes while the job is running, the join uses stale data.

**For refreshing the dimension periodically:**
```python
# Option 1: Restart the job periodically (simplest but causes downtime)
# Option 2: Use foreachBatch to re-read the dimension each micro-batch
def process_batch(batch_df, batch_id):
    # Re-read dimension table each micro-batch
    customers = spark.read.format("delta").load("s3://warehouse/dim_customers")
    enriched = batch_df.join(customers, "customer_id", "left")
    enriched.write.format("delta").mode("append").save("s3://warehouse/enriched_orders")

events_stream.writeStream.foreachBatch(process_batch).start()
```

**Option 3: Stream-stream join (for real-time dimension updates):**
```python
# Both are streams — dimension changes are also streamed
dim_stream = spark.readStream.format("delta").load("s3://warehouse/dim_customers")
enriched = events_stream.join(dim_stream, "customer_id", "left")
```
Requires a watermark on both streams and maintains state for the join window.

**Recommendation:** For dimensions that change daily or less: stream-static join with `foreachBatch` refresh. For dimensions that change in real-time: stream-stream join.

---

### Q17. Your organization is processing log files with Spark. The logs are in text format (10TB/day). An engineer suggests converting them to Parquet first. Is the conversion worth it?

**Answer:** **Absolutely yes.** The conversion pays for itself within 1-2 queries:

**Text (CSV/JSON) vs. Parquet comparison for 10TB:**

| Aspect | Raw Text (10TB) | Parquet |
|--------|----------------|---------|
| **Storage size** | 10 TB | ~1-2 TB (5-10x compression) |
| **Read 3 columns from 100** | Read all 10TB (no column projection) | Read ~200 GB (only 3 columns) |
| **Predicate pushdown** | No — read everything, filter after | Yes — skip row groups with statistics |
| **Schema** | Inferred at read (slow, error-prone) | Embedded in file (instant) |
| **Splittable** | JSON: no (hard to split). CSV: yes. | Yes (row groups) |
| **Typical query time** | 45 minutes | 2 minutes |
| **S3 scan cost ($5/TB)** | $50/query (full scan) | $1/query (column projection) |

**Conversion approach:**
```python
# One-time conversion job
raw_logs = spark.read.text("s3://logs/raw/2024-03-15/")
parsed = raw_logs.select(
    regexp_extract("value", r'(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})', 1).alias("timestamp"),
    regexp_extract("value", r'(INFO|WARN|ERROR)', 1).alias("level"),
    regexp_extract("value", r'(\S+\.java:\d+)', 1).alias("source"),
    regexp_extract("value", r'- (.+)$', 1).alias("message")
)

parsed.repartition("level").write \
    .partitionBy("level") \
    .parquet("s3://logs/parquet/2024-03-15/")
```

**ROI calculation:**
- Conversion cost: ~30 minutes of Spark cluster time ($10-20).
- Savings per query: $49 ($50 - $1) in S3 scan costs alone.
- If analysts run 10 queries/day: $490/day savings. Conversion pays for itself in the first query.

**Even better: Convert to Delta Lake/Iceberg** for ACID guarantees, time travel, and Z-ordering on frequently filtered columns.

---

### Q18. You have a Flink job that computes running averages over a 24-hour sliding window. The state size is growing to hundreds of GBs. How do you manage this?

**Answer:** Sliding windows maintain state for every element within the window — a 24-hour window with 100K events/sec = 8.64B events in state.

**State management strategies:**

1. **Use RocksDB state backend (not heap):**

   ```java
   env.setStateBackend(new EmbeddedRocksDBStateBackend(true));  // Incremental checkpoints
   ```
   - RocksDB stores state on local SSD, not JVM heap. Can handle TBs of state.
   - Heap state backend is limited to available JVM memory (typically < 16GB).

2. **Reduce state with pre-aggregation:**
   Instead of storing every raw event, maintain running statistics:

   ```java
   // Bad: Store all 8.64B events in the window
   // Good: Maintain count + sum, compute average on output
   public class RunningAverageFunction extends AggregateFunction<Event, Accumulator, Double> {
       public Accumulator add(Event event, Accumulator acc) {
           acc.sum += event.getValue();
           acc.count += 1;
           return acc;
       }
       public Double getResult(Accumulator acc) {
           return acc.sum / acc.count;
       }
   }
   ```
   State per key: 16 bytes (one sum + one count) instead of millions of events.

3. **Use session windows or tumbling windows instead of sliding:**
   - Sliding window of 24 hours with 1-minute slide = 1,440 overlapping windows per key.
   - Tumbling window of 1 hour = 24 non-overlapping windows. Compute 24-hour average by aggregating the last 24 tumbling windows. **Dramatically less state.**

4. **State TTL:**

   ```java
   StateTtlConfig ttlConfig = StateTtlConfig
       .newBuilder(Time.hours(25))  // Clean up state after 25 hours
       .setUpdateType(StateTtlConfig.UpdateType.OnCreateAndWrite)
       .cleanupInRocksdbCompactFilter(1000)
       .build();
   ```

5. **Incremental checkpoints:** Only checkpoint the delta (changed state) instead of full state snapshot:

   ```java
   env.setStateBackend(new EmbeddedRocksDBStateBackend(true));  // true = incremental
   ```

---

### Q19. Your company wants to migrate from batch processing (daily Spark jobs) to real-time streaming. The CTO asks: "Can we just switch everything to streaming?" What's your response?

**Answer:** **No — not everything should be streamed.** The right answer is a hybrid architecture where each workload uses the appropriate processing paradigm.

**What SHOULD be streaming:**
- Real-time dashboards and monitoring (page views, error rates, system health).
- Alerting and anomaly detection (fraud detection, SLA violations).
- Operational use cases (order tracking, inventory updates, real-time personalization).
- Event-driven microservice communication.

**What should STAY batch:**
- Historical aggregations (monthly revenue reports, quarterly trends).
- ML model training (needs full dataset, not incremental).
- Complex multi-table joins across large datasets (warehouse-optimized).
- Backfills and data corrections.
- Regulatory/compliance reports (point-in-time accuracy matters more than speed).

**Trade-offs of streaming:**

| Factor | Batch | Streaming |
|--------|-------|-----------|
| **Complexity** | Simple (read file, process, write) | Complex (state management, ordering, exactly-once, watermarks) |
| **Cost** | Pay only when running | Always running (24/7 infrastructure) |
| **Debugging** | Easy (rerun the batch, inspect intermediate files) | Hard (state is ephemeral, hard to replay) |
| **Correctness** | Full data available, deterministic | Late data, out-of-order events, approximate results |
| **Team skills** | SQL/Spark (common) | Flink/Kafka expertise (rare, expensive to hire) |

**My recommendation to the CTO:**
1. Keep batch for analytical workloads (dbt + warehouse).
2. Add streaming for 3-5 high-value real-time use cases (start small).
3. Use Kafka as the backbone — it serves both: streaming consumers process in real-time, batch consumers read from Kafka to S3 for warehouse loading.
4. Staff for it: streaming requires 2-3 senior engineers with Kafka/Flink experience.

---

### Q20. Your Spark job processes a 1TB dataset. You set `spark.sql.shuffle.partitions = 200` (default). After a shuffle stage, the job is slow. What should you change?

**Answer:** 200 shuffle partitions for 1TB of data means each partition is ~5GB — way too large.

**Problem:** 
- 200 partitions × 5GB = each task processes 5GB. Tasks take too long, risk OOM.
- With 400 cores, only 200 tasks can run — 200 cores idle after the first batch.
- If any partition is skewed, one task might have 20GB while others have 1GB.

**Fix:**
```python
# Increase shuffle partitions
spark.conf.set("spark.sql.shuffle.partitions", "2000")
# Target: 128-256MB per partition → 1TB / 200MB ≈ 5,000 partitions
# But also consider core count: at least 2x cores for good utilization
```

**Better — use Adaptive Query Execution (Spark 3.0+):**
```python
spark.conf.set("spark.sql.adaptive.enabled", "true")
spark.conf.set("spark.sql.adaptive.coalescePartitions.enabled", "true")
spark.conf.set("spark.sql.adaptive.coalescePartitions.initialPartitionNum", "10000")
spark.conf.set("spark.sql.adaptive.advisoryPartitionSizeInBytes", "128m")
```
AQE starts with many partitions (10,000) and automatically coalesces small ones to reach the 128MB target. It also handles skew by splitting large partitions.

**Tuning formula:**
```
shuffle_partitions = max(
    total_shuffle_data_size / target_partition_size,  # 1TB / 200MB = 5,000
    total_cores * 2  # 400 * 2 = 800
)
# Use the larger value: 5,000 in this case
```

---

### Q21. You need to implement a dead letter queue (DLQ) pattern for your Kafka streaming pipeline. When and how should messages be routed to the DLQ?

**Answer:**

**When to route to DLQ:**
- **Deserialization failure:** Message can't be parsed (corrupt, wrong schema).
- **Validation failure:** Message parsed but fails business rules (negative amount, invalid customer_id).
- **Processing failure after retries:** External API unavailable after 3 retries.
- **Poison pill:** A message that consistently crashes the consumer.

**Implementation:**
```python
from confluent_kafka import Consumer, Producer

consumer = Consumer({'group.id': 'order-processor', 'auto.offset.reset': 'earliest'})
producer = Producer({'bootstrap.servers': 'broker:9092'})

DLQ_TOPIC = 'orders.dlq'
MAX_RETRIES = 3

def process_message(msg):
    try:
        event = deserialize(msg.value())
        validate(event)
        process(event)
    except DeserializationError as e:
        send_to_dlq(msg, error=str(e), retry=False)  # Don't retry — will always fail
    except ValidationError as e:
        send_to_dlq(msg, error=str(e), retry=False)  # Don't retry — data issue
    except ProcessingError as e:
        if msg.headers().get('retry_count', 0) < MAX_RETRIES:
            retry(msg)  # Re-enqueue with incremented retry count
        else:
            send_to_dlq(msg, error=str(e), retry=True)  # Exhausted retries

def send_to_dlq(original_msg, error, retry):
    dlq_message = {
        'original_topic': original_msg.topic(),
        'original_partition': original_msg.partition(),
        'original_offset': original_msg.offset(),
        'original_key': original_msg.key(),
        'original_value': original_msg.value(),  # Preserve the original message
        'error': error,
        'timestamp': datetime.utcnow().isoformat(),
        'retryable': retry
    }
    producer.produce(DLQ_TOPIC, key=original_msg.key(), value=json.dumps(dlq_message))
```

**DLQ monitoring and reprocessing:**
```python
# Dashboard: monitor DLQ message count per error type
# Alert: if DLQ messages/minute > threshold

# Reprocessing tool: replay DLQ messages back to the original topic
def replay_dlq(filter_criteria=None):
    dlq_consumer = Consumer({'group.id': 'dlq-replay'})
    dlq_consumer.subscribe([DLQ_TOPIC])
    for msg in dlq_consumer:
        dlq_event = json.loads(msg.value())
        if filter_criteria and not matches(dlq_event, filter_criteria):
            continue
        producer.produce(dlq_event['original_topic'], 
                        key=dlq_event['original_key'], 
                        value=dlq_event['original_value'])
```

---

### Q22. Your Spark job takes 1 hour to read 2TB from S3. You suspect the bottleneck is S3 read throughput, not Spark processing. How do you verify and optimize?

**Answer:**

**Verify the bottleneck:**
1. Check Spark UI → **Stage details** → **Input Size / Records**: Is the first stage (read) taking most of the time?
2. Check **Task metrics**: If "Shuffle Read Blocked Time" is low but "Input Read Time" is high, S3 is the bottleneck.
3. Check executor logs for S3 throttling: `503 Slow Down` errors.

**Optimizations:**

1. **Increase parallelism (more concurrent S3 readers):**

   ```python
   spark.conf.set("spark.sql.files.maxPartitionBytes", "128m")  # Smaller partitions = more tasks = more parallel reads
   # 2TB / 128MB = ~16,000 parallel read tasks
   ```

2. **Optimize S3 connection settings:**

   ```python
   spark.conf.set("spark.hadoop.fs.s3a.connection.maximum", "200")  # Max S3 connections per executor (default: 15)
   spark.conf.set("spark.hadoop.fs.s3a.threads.max", "100")  # Concurrent S3 operations
   spark.conf.set("spark.hadoop.fs.s3a.readahead.range", "256K")  # Read-ahead buffer size
   spark.conf.set("spark.hadoop.fs.s3a.experimental.input.fadvise", "random")  # For Parquet (columnar, random access)
   ```

3. **Use Parquet with column pruning:**

   ```python
   # Only read needed columns
   df = spark.read.parquet("s3://data/").select("col1", "col2", "col3")
   # If the table has 50 columns and you need 3, you read ~6% of the data
   ```

4. **Enable S3 Select pushdown (for CSV/JSON):**

   ```python
   spark.conf.set("spark.hadoop.fs.s3a.select.enabled", "true")
   # S3 filters rows server-side before returning data to Spark
   ```

5. **Distribute files across S3 prefixes** to avoid per-prefix throttling (5,500 GET/s per prefix).

6. **Use S3 Express One Zone** for hot data — 10x higher throughput and lower latency.

7. **Cache frequently read data:** If the same dataset is read by multiple jobs:

   ```python
   df.cache()  # Keep in executor memory for subsequent actions
   # Or persist to local SSD:
   df.persist(StorageLevel.DISK_ONLY)
   ```

---

### Q23. You need to implement a Kafka consumer that processes events and updates a PostgreSQL database. The consumer must handle rebalances gracefully. What's your approach?

**Answer:** Consumer rebalance happens when consumers join/leave the group. During rebalance, partitions are redistributed. The risk: **duplicate processing** if offsets aren't committed before the partition is revoked.

**Graceful rebalance handling:**
```python
from confluent_kafka import Consumer, TopicPartition

class GracefulConsumer:
    def __init__(self):
        self.consumer = Consumer({
            'group.id': 'order-processor',
            'enable.auto.commit': False,  # Manual offset management
            'partition.assignment.strategy': 'cooperative-sticky',  # Incremental rebalance
        })
        self.pending_offsets = {}
        self.consumer.subscribe(['orders'], on_assign=self.on_assign, on_revoke=self.on_revoke)
    
    def on_revoke(self, consumer, partitions):
        """Called BEFORE partitions are revoked during rebalance."""
        # Flush any pending work and commit offsets
        self.flush_pending_work()
        self.commit_offsets(partitions)
        print(f"Partitions revoked: {partitions}")
    
    def on_assign(self, consumer, partitions):
        """Called AFTER new partitions are assigned."""
        print(f"Partitions assigned: {partitions}")
        # Optionally: read committed offsets from the database (for exactly-once)
        for p in partitions:
            stored_offset = self.get_offset_from_db(p.topic, p.partition)
            if stored_offset:
                p.offset = stored_offset
        consumer.assign(partitions)
    
    def process(self):
        while True:
            msg = self.consumer.poll(1.0)
            if msg is None:
                continue
            
            # Process the message
            result = transform(msg.value())
            
            # Write to DB + store offset in same transaction
            with db.transaction():
                db.execute("INSERT INTO results VALUES (:result)", result=result)
                db.execute(
                    "INSERT INTO consumer_offsets (topic, partition, offset) VALUES (:t, :p, :o) "
                    "ON CONFLICT (topic, partition) DO UPDATE SET offset = :o",
                    t=msg.topic(), p=msg.partition(), o=msg.offset() + 1
                )
            
            # Track for commit on rebalance
            self.pending_offsets[(msg.topic(), msg.partition())] = msg.offset() + 1
```

**Key design decisions:**
1. **`enable.auto.commit = False`**: Manual offset management prevents committing before processing completes.
2. **`partition.assignment.strategy = cooperative-sticky`**: Only revokes the partitions that need to move (not all partitions). Reduces rebalance disruption.
3. **Offset stored in DB**: The offset and the result are in the same transaction — exactly-once semantics.
4. **`on_revoke` callback**: Flush pending work before partitions are taken away — no lost work.

---

### Q24. You're asked to compare Apache Spark and Apache Flink for a new real-time analytics platform. The platform needs both batch and streaming capabilities. What do you recommend?

**Answer:**

| Aspect | Apache Spark | Apache Flink |
|--------|-------------|-------------|
| **Streaming model** | Micro-batch (Structured Streaming) — processes data in small batches (100ms–seconds) | True event-by-event processing — sub-second latency |
| **Latency** | 100ms – seconds (micro-batch interval) | Milliseconds (true streaming) |
| **Batch processing** | Excellent — mature, optimized, dominant in batch workloads | Good but less mature ecosystem for batch. Catching up. |
| **State management** | Limited (checkpoint-based, watermark) | Superior — first-class state (RocksDB), savepoints, state migration |
| **Exactly-once** | Via checkpoint + idempotent sinks | Built-in via Chandy-Lamport + 2-phase commit sinks |
| **Event time handling** | Good (watermarks, windows) | Excellent (watermarks, custom event-time, allowed lateness) |
| **Ecosystem** | Massive — MLlib, GraphX, SparkSQL, thousands of libraries | Growing — Flink SQL, Flink ML, but smaller ecosystem |
| **Managed offerings** | EMR, Databricks, Dataproc, HDInsight | Amazon Kinesis Data Analytics, Ververica, Confluent |
| **Hiring** | Easier — Spark is more widely known | Harder — fewer Flink engineers available |

**My recommendation:**

- **If batch is the primary workload + need some streaming:** → **Spark**. Structured Streaming handles most streaming use cases, and Spark's batch ecosystem is unmatched.

- **If streaming is the primary workload with strict latency requirements (<100ms):** → **Flink**. True event-at-a-time processing, superior state management, better for complex event processing.

- **If both are equally important:** → **Spark** (pragmatic choice for most teams). The hiring pool is larger, the ecosystem is broader, and Structured Streaming's micro-batch latency (100ms–1s) is acceptable for 95% of use cases.

- **If building a fraud detection / real-time alerting system:** → **Flink**. The stateful computation model, event-time processing, and low latency are critical for these use cases.

---

### Q25. Your Kafka cluster processes 1 million messages per second. You need to add a new consumer that replays all historical data (2TB on the topic) while live data continues flowing. How do you do this without impacting existing consumers?

**Answer:**

**Create a new consumer group for the replay consumer:**
```python
# New consumer group — completely independent from existing consumers
replay_consumer = Consumer({
    'group.id': 'replay-consumer-2024-03',  # New group, doesn't affect existing groups
    'auto.offset.reset': 'earliest',  # Start from the beginning
    'fetch.max.bytes': 52428800,  # 50MB — larger fetches for replay efficiency
    'max.poll.records': 10000,  # Process in larger batches
})
```

**Why this doesn't impact existing consumers:**
- Consumer groups are independent — each group maintains its own offsets.
- Kafka brokers serve reads from the OS page cache. The current data (recent writes) is hot in cache. Historical data reads will go to disk, but Kafka handles this efficiently with sequential reads.
- The existing consumer group continues at its current offsets unaffected.

**Potential impact and mitigation:**

1. **Broker disk I/O:** Reading 2TB of historical data generates significant disk reads. If brokers have slow disks, this can impact live consumers.
   **Mitigation:** 
   - Use follower fetching (Kafka 2.4+): `consumer.config.set("client.rack", "rack-a")`. The replay consumer reads from follower replicas instead of the leader, reducing leader load.
   - Throttle the replay consumer: add `sleep()` between poll calls or limit fetch rate.

2. **Network bandwidth:** 2TB of replay data competes with live traffic.
   **Mitigation:** Run replay during off-peak hours. Or use a separate set of brokers (a follower-based cluster for reads).

3. **Page cache pollution:** Historical reads may evict hot (live) data from the OS page cache.
   **Mitigation:** Use tiered storage (Kafka 3.6+): hot data on local SSDs, cold data on S3. Replay reads go to S3, not local disk.

---

### Q26. Your Spark job joins two large tables (500GB each). The join takes 2 hours because of a massive shuffle. Neither table fits in memory for a broadcast join. How do you optimize?

**Answer:**

**Optimization strategies for large-large joins:**

1. **Bucketing (pre-shuffle join):**

   ```python
   # Pre-bucket both tables by join key (one-time operation)
   df_orders.write.bucketBy(256, "customer_id").sortBy("customer_id").saveAsTable("orders_bucketed")
   df_customers.write.bucketBy(256, "customer_id").sortBy("customer_id").saveAsTable("customers_bucketed")
   
   # Now join is shuffle-free — matching buckets are co-located
   spark.sql("""
       SELECT * FROM orders_bucketed o JOIN customers_bucketed c ON o.customer_id = c.customer_id
   """)
   ```
   **How it works:** Both tables are pre-partitioned by the same key into the same number of buckets. Spark recognizes this and performs a sort-merge join without any shuffle.

2. **Repartition before join:**

   ```python
   # If bucketing isn't pre-computed, repartition on the join key
   orders_repartitioned = df_orders.repartition(500, "customer_id")
   customers_repartitioned = df_customers.repartition(500, "customer_id")
   result = orders_repartitioned.join(customers_repartitioned, "customer_id")
   ```
   Still shuffles, but once — and the join is then local (no second shuffle).

3. **Filter before join (reduce data volume):**

   ```python
   # Push down filters to reduce data before the expensive join
   df_orders_filtered = df_orders.filter(col("order_date") >= "2024-01-01")
   # 500GB → 50GB, join is 10x faster
   ```

4. **AQE skew handling:**

   ```python
   spark.conf.set("spark.sql.adaptive.enabled", "true")
   spark.conf.set("spark.sql.adaptive.skewJoin.enabled", "true")
   ```

5. **Map-side join with bloom filter:**

   ```python
   # Build a bloom filter from the smaller table's join keys
   # Use it to pre-filter the larger table before the join
   bloom = df_customers.select("customer_id").distinct()
   df_orders_filtered = df_orders.join(broadcast(bloom), "customer_id", "semi")
   # Now join the filtered orders with the full customer table
   result = df_orders_filtered.join(df_customers, "customer_id")
   ```

---

### Q27. You're running Kafka Connect with a JDBC source connector to replicate data from PostgreSQL. The connector is falling behind (increasing lag). What do you tune?

**Answer:**

**Diagnosis:**
```bash
# Check connector status and lag
curl http://connect:8083/connectors/pg-source/status
# Check tasks
curl http://connect:8083/connectors/pg-source/tasks/0/status
```

**Tuning strategies:**

1. **Increase tasks (parallelism):**

   ```json
   {
     "tasks.max": "10",
     "table.whitelist": "orders,customers,products,payments,..."
   }
   ```
   Each task handles a subset of tables. More tasks = more parallel reads. **But:** JDBC source distributes tables across tasks, not rows. If one table is huge, increasing tasks doesn't help for that table.

2. **Increase batch size:**

   ```json
   {
     "batch.max.rows": "5000",
     "poll.interval.ms": "1000",
     "timestamp.delay.interval.ms": "0"
   }
   ```
   Larger batches reduce overhead per row.

3. **Use query mode for large tables:**

   ```json
   {
     "mode": "timestamp+incrementing",
     "incrementing.column.name": "id",
     "timestamp.column.name": "updated_at",
     "query": "SELECT id, name, amount, updated_at FROM orders WHERE amount > 0"
   }
   ```
   Push filtering to the database — don't transfer rows you don't need.

4. **Switch to CDC (Debezium) instead of JDBC polling:**

   ```json
   {
     "connector.class": "io.debezium.connector.postgresql.PostgresConnector",
     "slot.name": "debezium",
     "plugin.name": "pgoutput"
   }
   ```
   JDBC polling queries the database repeatedly, increasing load. CDC reads the WAL — minimal database impact, captures all changes instantly.

5. **Optimize Kafka Connect workers:**

   ```properties
   # Connect worker config
   offset.flush.interval.ms=10000  # Flush offsets every 10s instead of 60s
   consumer.max.poll.records=5000
   producer.batch.size=131072
   producer.linger.ms=10
   ```

---

### Q28. Your data team runs nightly Spark batch jobs on EMR. The jobs process 5TB and cost $500/night. Management asks you to reduce costs by 40%. What strategies do you use?

**Answer:**

**Cost reduction strategies (targeting $200/night savings):**

1. **Use Spot instances for executors (30-70% savings on compute):**

   ```json
   {
     "InstanceFleets": [{
       "InstanceFleetType": "CORE",
       "TargetSpotCapacity": 80,
       "TargetOnDemandCapacity": 20,
       "InstanceTypeConfigs": [
         {"InstanceType": "r5.4xlarge", "BidPriceAsPercentageOfOnDemandPrice": 60},
         {"InstanceType": "r5a.4xlarge", "BidPriceAsPercentageOfOnDemandPrice": 60},
         {"InstanceType": "r5d.4xlarge", "BidPriceAsPercentageOfOnDemandPrice": 60}
       ]
     }]
   }
   ```
   Use diverse instance types to reduce Spot interruption risk. Keep the driver and 20% of executors on-demand.

2. **Right-size the cluster:**
   - Check Spark UI: if executors have <50% CPU utilization, the cluster is oversized.
   - Check memory: if GC time is <5%, reduce executor memory.
   - Use Spark's dynamic allocation:

     ```python
     spark.conf.set("spark.dynamicAllocation.enabled", "true")
     spark.conf.set("spark.dynamicAllocation.minExecutors", "10")
     spark.conf.set("spark.dynamicAllocation.maxExecutors", "100")
     ```

3. **Optimize data format (reduce I/O):**
   - Convert CSV/JSON to Parquet/Delta Lake (5-10x less data to read).
   - Enable column pruning: `SELECT col1, col2` instead of `SELECT *`.
   - Enable predicate pushdown: filter at the file level.

4. **Use Graviton instances (20% cheaper, 40% better performance):**
   Switch from x86 (r5.4xlarge) to ARM (r6g.4xlarge).

5. **Auto-terminate idle clusters:** Set EMR to auto-terminate after the last step completes:

   ```
   --auto-terminate
   ```
   Don't leave clusters running overnight waiting for the next batch.

6. **Cache intermediate results:** If multiple downstream jobs read the same transformed dataset, write it once and share — don't recompute.

**Expected savings:**
- Spot instances: 50% compute savings → ~$150/night
- Right-sizing: 20% reduction → ~$60/night
- Graviton: 20% savings → ~$40/night
- Total potential: $250/night (50% reduction) — exceeds the 40% target.

---

### Q29. You have a streaming pipeline (Kafka → Flink → PostgreSQL) that works perfectly at 10K events/sec. Traffic suddenly spikes to 500K events/sec (50x increase). The pipeline starts dropping events. How do you handle this?

**Answer:**

**Immediate response (handle the spike):**

1. **Add backpressure (don't drop events):**
   Flink has built-in backpressure — when a downstream operator is slow, upstream operators slow down automatically. But the source (Kafka) keeps producing, so consumer lag grows.

2. **Scale Flink horizontally:**

   ```bash
   # Increase parallelism from 10 to 50 task slots
   flink modify <job-id> -p 50
   # Or restart with savepoint:
   flink stop --savepointPath s3://savepoints/ <job-id>
   flink run -s s3://savepoints/<savepoint-id> -p 50 job.jar
   ```

3. **Scale the PostgreSQL sink (bottleneck):**
   - Batch writes: instead of one INSERT per event, batch 1000 INSERTs per transaction.
   - Use `COPY` for bulk inserts (10x faster than INSERT).
   - Use connection pooling (PgBouncer) to handle more concurrent writes.

**Architecture improvements for future spikes:**

1. **Kafka as a buffer:** Kafka absorbs the spike (500K/sec is within Kafka's capability). Consumers process at their own pace. Set topic retention to handle hours of lag.

2. **Auto-scaling Flink on Kubernetes:**

   ```yaml
   apiVersion: flink.apache.org/v1beta1
   kind: FlinkDeployment
   spec:
     job:
       parallelism: 10
     taskManager:
       replicas: 10
       resource:
         memory: "4096m"
         cpu: 2
   ```
   Use reactive mode (Flink 1.13+) or Kubernetes HPA with custom Kafka lag metrics.

3. **Buffered writes:** Instead of writing directly to PostgreSQL during spikes, write to a fast buffer (Redis or local write-ahead log) and drain to PostgreSQL at a controlled rate.

4. **Shedding vs. processing:** If some events are less critical, implement priority-based processing — process critical events immediately, queue lower-priority events.

---

### Q30. Your team has been asked to evaluate whether to use Kafka or a cloud-native messaging service (AWS Kinesis, Google Pub/Sub, Azure Event Hubs). What factors drive the decision?

**Answer:**

| Factor | Self-managed Kafka | Cloud-native (Kinesis/Pub-Sub/Event Hubs) |
|--------|-------------------|------------------------------------------|
| **Operational burden** | High — manage brokers, ZooKeeper/KRaft, monitoring, upgrades, disk, replication | Near-zero — fully managed, auto-scaling |
| **Cost at low scale** | Expensive (minimum 3 brokers 24/7) | Cheap (pay per message/shard) |
| **Cost at high scale** | Cheaper per GB (amortized infrastructure) | Expensive (per-message pricing adds up) |
| **Latency** | Sub-millisecond (same datacenter) | 10-100ms (managed service overhead) |
| **Throughput** | Unlimited (add brokers) | Throttled per shard/partition (request limit increases) |
| **Retention** | Unlimited (configurable, disk-bound) | Limited (Kinesis: 7 days max, Pub/Sub: 7 days) |
| **Ecosystem** | Rich — Kafka Connect, Streams, Schema Registry, KSQL | Limited connectors, vendor-specific APIs |
| **Multi-cloud** | Yes (runs anywhere) | Vendor lock-in |
| **Exactly-once** | Yes (transactional producer + consumer) | Varies (Kinesis: at-least-once, Pub/Sub: at-least-once) |
| **Ordering** | Per-partition (strong) | Per-shard (Kinesis), per-key (Pub/Sub) |

**Decision framework:**

- **< 10 engineers, startup, AWS-native:** → **Kinesis** or **MSK Serverless** (managed Kafka). Focus on product, not infrastructure.
- **Large engineering team, multi-cloud, high throughput:** → **Self-managed Kafka** or **Confluent Cloud**. Full control, best ecosystem, portable.
- **Google Cloud shop:** → **Pub/Sub** (serverless, auto-scaling, no shard management).
- **Need long retention (months/years):** → **Kafka** (tiered storage to S3) or Kafka + S3 sink connector.
- **Need Kafka Connect ecosystem:** → **Kafka** (MSK or Confluent Cloud). Cloud-native services have limited connector ecosystems.

**Hybrid option:** Use **Confluent Cloud** or **AWS MSK Serverless** — get the Kafka API and ecosystem without the operational burden. Best of both worlds for most teams.

## Review questions

**1. Why can the merge tree change safely?**

Integer addition of sums and counts is associative. Floating-point addition may introduce small rounding differences.

**2. How should empty partitions contribute?**

Send zero sum and count. Handle a zero global count as an undefined average.

**3. Can you combine medians this way?**

Two numbers cannot generally reconstruct the distribution. Retain observations or a suitable mergeable summary.
