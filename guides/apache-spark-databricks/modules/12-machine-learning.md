# Module 12 — Machine Learning with Spark and Databricks

> From Spark MLlib pipelines to distributed deep learning, MLflow tracking and registry, Feature Engineering in Unity Catalog, AutoML, Model Serving, pandas API on Spark, and scaling scikit-learn/XGBoost with Pandas UDFs.

## What you'll be able to do

- Build leak-free MLlib pipelines (indexers, encoders, assemblers, estimators) and tune them with `CrossValidator` / `TrainValidationSplit`, understanding the cost model.
- Explain how MLlib distributes training (tree-based, linear/L-BFGS, ALS) and where it stops scaling.
- Choose among Horovod, `TorchDistributor`, and TensorFlow strategies for distributed deep learning on Spark clusters, and explain barrier execution.
- Use MLflow tracking (params, metrics, artifacts, autologging, nested runs), model flavors and signatures, and the Unity Catalog model registry (aliases, not stages).
- Build point-in-time-correct training sets with feature tables, and publish features for online lookup.
- Use AutoML as a baseline generator and as a source of editable notebooks.
- Deploy models to Model Serving endpoints and reason about latency, scale-to-zero, and payload formats.
- Migrate pandas code with the pandas API on Spark and know its pitfalls (ordering, `default index`, shuffles).
- Train many models in parallel with `applyInPandas`, and score at scale with `mapInPandas` / `pandas_udf`.

**Prerequisites:** Modules 02-05 (DataFrames, SQL, UDFs, performance), 06 (Delta), 08 (Databricks platform). Working knowledge of scikit-learn and basic ML evaluation.

---

## Table of contents

1. [Spark MLlib Overview](#1-spark-mllib-overview)
2. [Feature Engineering with Spark](#2-feature-engineering-with-spark)
3. [ML Pipelines, CrossValidator, TrainValidationSplit](#3-ml-pipelines)
4. [Distributed Training](#4-distributed-training)
5. [MLflow Overview](#5-mlflow-overview)
6. [MLflow Tracking](#6-mlflow-tracking)
7. [MLflow Model Registry](#7-mlflow-model-registry)
8. [Feature Store](#8-feature-store)
9. [AutoML](#9-automl)
10. [Model Serving](#10-model-serving)
11. [Pandas API on Spark](#11-pandas-api-on-spark)
12. [scikit-learn and XGBoost via Pandas UDFs](#12-scikit-learn-and-xgboost-via-pandas-udfs)
13. [Deep-dive Q&A](#deep-dive-qa)
14. [Worked examples](#worked-examples)
15. [Cheat sheet](#cheat-sheet)
16. [Quiz](#quiz)
17. [Scenario-based problems](#scenario-based-problems)
18. [References](#references)

> Maintenance caveat: MLflow, the Databricks feature engineering client, AutoML and Model Serving all change quickly. Names that I am not certain about are marked (verify). In particular, the Databricks "Feature Store" is now documented as "Feature Engineering in Unity Catalog" (package `databricks-feature-engineering`, class `FeatureEngineeringClient`); the old `databricks.feature_store.FeatureStoreClient` is the legacy workspace feature store.

---

## Core concepts

### 1. Spark MLlib Overview

MLlib is Spark's machine learning library. Two APIs exist:

| API | Package | Status |
|---|---|---|
| DataFrame-based (**Spark ML**) | `pyspark.ml` | Primary, actively maintained |
| RDD-based | `pyspark.mllib` | Maintenance mode since Spark 2.0; deprecated in favour of `pyspark.ml` (removal is planned in a future major release; check release notes) |

Use `pyspark.ml` only for new work. Spark 3.4+ added **Spark Connect** support for `pyspark.ml` (a subset of algorithms, and Spark 4.0 expanded it), and `pyspark.ml.connect` provides a Connect-native module with a few estimators and distributed evaluation. Standard clusters with shared access mode on Databricks restrict some `pyspark.ml` functionality (it uses JVM-side objects); check the compute-mode compatibility table (verify) before choosing dedicated vs. standard access mode for ML.

#### Abstractions

```
 DataFrame ──► Transformer.transform(df) ──► DataFrame (+ columns)
 DataFrame ──► Estimator.fit(df)          ──► Model (is a Transformer)
 Pipeline (Estimator) = [Stage, Stage, ...]     .fit() ──► PipelineModel (Transformer)
 Params: every stage has a ParamMap (explicit via setters/kwargs, defaults, copy(extra))
 Evaluator: DataFrame(predictions) ──► metric (float)
```

- **Transformer**: `transform(DataFrame) -> DataFrame` (e.g., `VectorAssembler`, `Bucketizer`, fitted `StringIndexerModel`).
- **Estimator**: `fit(DataFrame) -> Model` (e.g., `StringIndexer`, `LogisticRegression`, `RandomForestClassifier`).
- **Features column** convention: a single `Vector` column (`featuresCol`, default `"features"`), label in `labelCol` (default `"label"`), outputs `prediction`, `rawPrediction`, `probability`.
- Vectors: `DenseVector` and `SparseVector` (`pyspark.ml.linalg`). Sparse is critical for one-hot and text features.

#### Algorithm families (selected)

| Task | Estimators |
|---|---|
| Classification | `LogisticRegression`, `DecisionTreeClassifier`, `RandomForestClassifier`, `GBTClassifier`, `LinearSVC`, `NaiveBayes`, `MultilayerPerceptronClassifier`, `FMClassifier`, `OneVsRest` |
| Regression | `LinearRegression`, `GeneralizedLinearRegression`, `DecisionTreeRegressor`, `RandomForestRegressor`, `GBTRegressor`, `IsotonicRegression`, `AFTSurvivalRegression`, `FMRegressor` |
| Clustering | `KMeans`, `BisectingKMeans`, `GaussianMixture`, `LDA`, `PowerIterationClustering` |
| Recommendation | `ALS` |
| Frequent patterns | `FPGrowth`, `PrefixSpan` |
| Dimensionality reduction | `PCA`, `SVD` (RDD API / `RowMatrix`) |

Not in MLlib: XGBoost (separate `xgboost.spark`), LightGBM (SynapseML `LightGBMClassifier`), deep learning (use TorchDistributor etc.).

#### How MLlib distributes training (internals)

| Algorithm | Distribution strategy | Scaling limit |
|---|---|---|
| Linear/logistic regression | Data parallel: each iteration computes gradient partial sums per partition and `treeAggregate`s to the driver; solver L-BFGS (default for L2/none) or OWL-QN (L1) or normal equations (`solver="normal"` for linear regression with few features, <= 4096 features) | Driver memory for the coefficient vector (`numFeatures x numClasses`); aggregation depth (`aggregationDepth`, default 2) |
| Decision tree / RF / GBT | Data parallel with histogram-based split finding: features are binned (`maxBins`, default 32), per-node per-feature-bin statistics aggregated across partitions | Depth (`maxDepth` <= 30), `maxMemoryInMB` (256) limits nodes per iteration; GBT is sequential across trees |
| KMeans | Broadcast centres, partial sums per partition, driver update; init `k-means||` | k x dims on driver |
| ALS | Block-partitioned factor matrices; users/items in blocks, shuffle in/out links per iteration (`numUserBlocks`, `numItemBlocks`, default 10) | Shuffle volume, factor size (`rank`) |
| Naive Bayes | One aggregation pass | Trivial |

Key implication: training cost is dominated by **iterations x full passes** over (usually cached) data. Always `cache()` the training DataFrame for iterative algorithms (logistic regression, GBT, KMeans, ALS), else every iteration recomputes the lineage. MLlib's `LogisticRegression.fit` logs a warning "The input data was not directly cached" when the input is not persisted.

#### Minimal example

```python
from pyspark.ml.feature import VectorAssembler
from pyspark.ml.classification import LogisticRegression
from pyspark.ml.evaluation import BinaryClassificationEvaluator

df = spark.table("main.ml.churn_features")          # label (0/1), tenure, monthly_charges, ...
train, test = df.randomSplit([0.8, 0.2], seed=42)
train.cache()

assembler = VectorAssembler(inputCols=["tenure", "monthly_charges", "num_tickets"],
                            outputCol="features", handleInvalid="skip")
lr = LogisticRegression(featuresCol="features", labelCol="label",
                        maxIter=50, regParam=0.01, elasticNetParam=0.0)
model = lr.fit(assembler.transform(train))

pred = model.transform(assembler.transform(test))
auc = BinaryClassificationEvaluator(metricName="areaUnderROC").evaluate(pred)
print(f"AUC={auc:.4f}", model.coefficients[:5], model.intercept)
```

Gotchas:

- `randomSplit` is deterministic only if the input DataFrame is deterministic *and cached/ordered consistently*; with non-deterministic upstream (e.g., unordered reads, non-deterministic UDFs) splits can overlap or lose rows across recomputation. Cache or persist the DataFrame (or write it to a table) before splitting, or split on a hash of a stable key (`F.abs(F.hash("id")) % 100`).
- `LogisticRegression` has `family="auto"` (binomial vs. multinomial from the label cardinality), `standardization=True` by default (internally standardises features, coefficients reported on original scale), `threshold` (0.5) / `thresholds`, `weightCol` for class weights.
- Labels must be `double` in `[0, numClasses)`; use `StringIndexer` for categorical labels.
- `rawPrediction` for tree ensembles is not a probability; use `probability`.
- Model persistence: `model.write().overwrite().save(path)`; `PipelineModel.load(path)`. Persistence format is Parquet + JSON metadata and is Spark-version-sensitive across major versions.
- MLlib models are JVM objects: serving them outside Spark needs MLeap-like exporters (largely unmaintained) or batch scoring in Spark; for low-latency serving prefer sklearn/XGBoost or ONNX. On Databricks, `mlflow.spark.log_model` supports Spark ML pipelines and serving them on Model Serving is limited (verify), so batch inference via `mlflow.pyfunc.spark_udf` or `PipelineModel.transform` is the norm.

---

### 2. Feature Engineering with Spark

#### Transformer catalogue

| Need | Stage | Notes |
|---|---|---|
| Categorical string to index | `StringIndexer` | `stringOrderType` (default `frequencyDesc`), `handleInvalid` = `error` (default) / `skip` / `keep`; multi-column via `inputCols`/`outputCols` |
| Index to one-hot | `OneHotEncoder` | Estimator since 3.0; `dropLast=True` default; `handleInvalid` |
| Numeric to bins | `Bucketizer` (explicit splits), `QuantileDiscretizer` (estimator; learns quantile splits; `relativeError`) | Splits must be strictly increasing; include `-inf`/`+inf` |
| Combine columns to vector | `VectorAssembler` | `handleInvalid`: `error` (default) / `skip` / `keep` (NaN kept as NaN in the vector) |
| Scaling | `StandardScaler` (`withMean=False` default!), `MinMaxScaler`, `MaxAbsScaler`, `RobustScaler` | `withMean=True` densifies sparse vectors: memory blow-up |
| Missing numerics | `Imputer` (`strategy`: `mean` / `median` / `mode`), `missingValue` default NaN | Nulls are treated as missing too |
| Text | `Tokenizer`, `RegexTokenizer`, `StopWordsRemover`, `NGram`, `HashingTF`, `CountVectorizer`, `IDF`, `Word2Vec` | `HashingTF.numFeatures` default 262144 |
| Selection | `ChiSqSelector`, `UnivariateFeatureSelector`, `VarianceThresholdSelector` | |
| Dim. reduction | `PCA` | |
| Interactions | `Interaction`, `PolynomialExpansion`, `RFormula` | `RFormula` = R-style `y ~ a + b` shortcut (indexes + encodes + assembles) |
| SQL expression | `SQLTransformer` | Use `__THIS__` as the table name |
| Target/other | `TargetEncoder` (Spark 4.0 / 3.5 (verify)) | Check availability |
| Vector slicing | `VectorSlicer`, `ElementwiseProduct`, `Normalizer` | |
| Hashing categorical | `FeatureHasher` | High-cardinality without a dictionary |

#### Correct ordering and leakage

Estimators that **learn from data** (`StringIndexer`, `StandardScaler`, `Imputer`, `QuantileDiscretizer`, `CountVectorizer`, `IDF`) must be fit **only on the training split**. Putting them inside a `Pipeline` and fitting the pipeline on `train` guarantees this: the fitted `PipelineModel` applies train-learned parameters to test/new data. Fitting a scaler on the full dataset before splitting leaks test statistics.

```python
from pyspark.ml import Pipeline
from pyspark.ml.feature import (StringIndexer, OneHotEncoder, Imputer, VectorAssembler,
                                StandardScaler, Bucketizer)

cat_cols = ["plan", "region", "device"]
num_cols = ["tenure", "monthly_charges", "num_tickets"]

indexers = StringIndexer(inputCols=cat_cols, outputCols=[c + "_idx" for c in cat_cols],
                         handleInvalid="keep")                    # unseen category -> extra index
encoder  = OneHotEncoder(inputCols=[c + "_idx" for c in cat_cols],
                         outputCols=[c + "_ohe" for c in cat_cols], dropLast=True, handleInvalid="keep")
imputer  = Imputer(inputCols=num_cols, outputCols=[c + "_imp" for c in num_cols], strategy="median")
age_bins = Bucketizer(splits=[float("-inf"), 6, 24, 60, float("inf")],
                      inputCol="tenure_imp", outputCol="tenure_bucket", handleInvalid="keep")
assembler = VectorAssembler(
    inputCols=[c + "_ohe" for c in cat_cols] + [c + "_imp" for c in num_cols] + ["tenure_bucket"],
    outputCol="features_raw", handleInvalid="keep")
scaler = StandardScaler(inputCol="features_raw", outputCol="features", withMean=False, withStd=True)

prep = Pipeline(stages=[indexers, encoder, imputer, age_bins, assembler, scaler])
prep_model = prep.fit(train)                    # learns indexes, medians, std from TRAIN only
train_f, test_f = prep_model.transform(train), prep_model.transform(test)
```

#### Internals and pitfalls

- **StringIndexer** computes a global frequency count (a `groupBy` + collect to the driver). Very high cardinality (millions) makes the label dictionary huge on the driver and inside every model copy; use `FeatureHasher`, hashing, or target encoding for such columns. `StringIndexer` ordering ties are broken alphabetically since Spark 3.0 (deterministic).
- **handleInvalid="keep"** for `StringIndexer` maps unseen categories to index `numLabels` (one extra bucket); the one-hot encoder must also use `handleInvalid="keep"` or it throws for that index.
- **OneHotEncoder `dropLast=True`** yields a sparse vector with `n-1` slots; fine for linear models (avoids the dummy variable trap) but tree models do not need one-hot at all: feed the index and tell the tree the column is categorical via vector column metadata (`StringIndexer` attaches `nominal` metadata automatically, and `VectorAssembler` preserves it so `DecisionTree`/`RandomForest`/`GBT` treat those slots as categorical splits, limited by `maxBins >= max cardinality`).
- **VectorAssembler** with `handleInvalid="error"` (default) throws on null/NaN. `skip` drops those rows silently (a data-loss risk; count before/after). `keep` passes NaN through, and most estimators then fail or mis-handle, so impute first.
- **Scaling** sparse vectors with `withMean=True` creates dense vectors; keep `False` for one-hot heavy data.
- **Bucketizer** is stateless: given `splits` you control exactly; `QuantileDiscretizer` learns approximate quantiles (`relativeError` default 0.001) and may produce fewer buckets than requested on skewed data.
- **Vector size**: very wide sparse vectors (millions of slots) make linear models' coefficient vectors dense on the driver (`numFeatures x numClasses` doubles).
- **Custom transformers**: subclass `Transformer` with `HasInputCol` etc. and `DefaultParamsReadable/Writable` (Python) to make them persistable: `pyspark.ml.util.DefaultParamsReadable, DefaultParamsWritable`.

```python
from pyspark import keyword_only
from pyspark.ml import Transformer
from pyspark.ml.param.shared import HasInputCol, HasOutputCol
from pyspark.ml.util import DefaultParamsReadable, DefaultParamsWritable
from pyspark.sql import functions as F

class LogTransformer(Transformer, HasInputCol, HasOutputCol, DefaultParamsReadable, DefaultParamsWritable):
    @keyword_only
    def __init__(self, inputCol=None, outputCol=None):
        super().__init__()
        self._set(**self._input_kwargs)

    def _transform(self, df):
        return df.withColumn(self.getOutputCol(), F.log1p(F.col(self.getInputCol())))

LogTransformer(inputCol="amount", outputCol="log_amount").transform(df)
```

Persistence of Python-only custom stages requires importability of the class at load time (put it in a package on the cluster, not just a notebook cell), a common cause of load failures in serving.

#### Features outside MLlib stages

Many production features are best computed with plain Spark SQL/DataFrame logic into a **feature table** (windows, aggregates over time, joins), and MLlib stages are used only for model-specific encodings. Time-based aggregates must respect point-in-time correctness (section 8).

---

### 3. ML Pipelines

#### Pipeline and PipelineModel

`Pipeline(stages=[...])` is an Estimator: `fit(df)` runs through stages in order; for Estimator stages it fits and uses the resulting model to transform the data for the next stage; Transformer stages just transform. It returns a `PipelineModel` containing only Transformers (fitted models). The last stage may be an estimator (predictor) or a transformer.

```python
from pyspark.ml import Pipeline
from pyspark.ml.classification import GBTClassifier

gbt = GBTClassifier(featuresCol="features", labelCol="label", maxIter=100, maxDepth=5, stepSize=0.1, seed=7)
pipe = Pipeline(stages=[indexers, encoder, imputer, assembler, gbt])
pm = pipe.fit(train)
pm.write().overwrite().save("/Volumes/main/ml/models/churn_gbt_v1")
```

Pipeline internals to know:

- `Pipeline.fit` does **not** cache intermediate DataFrames; the DAG is recomputed lazily, so an iterative final estimator triggers recomputation of earlier transformations unless you cache the transformed data. Pattern: fit the preprocessing sub-pipeline, `transform` + `cache()` the result, then fit the model stage separately (or accept recompute in CrossValidator, see below).
- Only stages up to the last Estimator are fit; subsequent Transformers are copied.
- Params addressed by stage: `ParamGridBuilder().addGrid(gbt.maxDepth, [3, 5, 7])` references the param of a specific stage instance inside the pipeline.

#### Cross validation and train-validation split

```python
from pyspark.ml.tuning import ParamGridBuilder, CrossValidator, TrainValidationSplit
from pyspark.ml.evaluation import BinaryClassificationEvaluator

grid = (ParamGridBuilder()
        .addGrid(gbt.maxDepth, [3, 5, 7])
        .addGrid(gbt.stepSize, [0.05, 0.1])
        .addGrid(gbt.maxIter, [50, 100])
        .build())                                     # 3*2*2 = 12 combinations

evaluator = BinaryClassificationEvaluator(metricName="areaUnderPR")

cv = CrossValidator(estimator=pipe, estimatorParamMaps=grid, evaluator=evaluator,
                    numFolds=3, parallelism=4, seed=42, collectSubModels=False)
cv_model = cv.fit(train)                       # trains 12 * 3 = 36 models + 1 final refit on all of train
print(cv_model.avgMetrics)
best = cv_model.bestModel                      # PipelineModel

tvs = TrainValidationSplit(estimator=pipe, estimatorParamMaps=grid, evaluator=evaluator,
                           trainRatio=0.8, parallelism=4, seed=42)   # 12 models + 1 refit
```

| | CrossValidator | TrainValidationSplit |
|---|---|---|
| Models trained | `numFolds x |grid|` (+1 refit) | `|grid|` (+1 refit) |
| Metric variance | Lower (averaged) | Higher (one split) |
| Cost | k times higher | Cheap; good for large data |
| Splitting | Random k folds (`foldCol` allows user-defined groups; Spark 3.1+) | Random split (no stratification) |

Details:

- **`parallelism`** (default 1) controls how many models are trained concurrently by the driver (thread pool submitting Spark jobs). Total concurrency is bounded by cluster slots; set parallelism so that concurrent jobs fill but don't oversubscribe the cluster (e.g., 2-4). Too high parallelism with large cached data causes memory pressure. For `GBT`, which is sequential in trees, parallelism across grid points helps utilise the cluster.
- **Nested pipeline problem**: when the estimator is the whole pipeline (including `StringIndexer`, scalers), CV refits those preprocessing stages inside each fold: correct (no leakage) but costs extra. Putting preprocessing outside the CV (fitting on all of `train`) is faster but leaks validation-fold statistics into preprocessing; the effect is usually small for indexers/imputers but real for target-dependent preprocessing.
- **No stratification** in `CrossValidator`: for rare positives use a `foldCol` you build with stratified assignment (e.g., random fold id per label stratum) or oversample/weight.
- **Time series**: random folds leak the future: use `foldCol` built from time blocks or custom sequential validation.
- `avgMetrics` is ordered like the param grid. Evaluator `isLargerBetter` decides argmax/argmin.
- `collectSubModels=True` stores all models: memory heavy.
- **Sample the grid**: a full grid explodes combinatorially; use a coarse-to-fine search or random search by sampling `ParamMap`s manually. For serious tuning use Hyperopt/Optuna (`SparkTrials` in Hyperopt was the Databricks approach; it is deprecated in newer DBR ML in favour of Optuna + joblib-spark or Ray; verify) with sklearn/XGBoost models.
- Set `seed` everywhere (`randomSplit`, estimators, CV) for reproducibility. Even so, floating-point summation order and partitioning can make results differ across cluster sizes.

#### Evaluators

`BinaryClassificationEvaluator` (`areaUnderROC`, `areaUnderPR`), `MulticlassClassificationEvaluator` (`f1`, `accuracy`, `weightedPrecision`, `weightedRecall`, `logLoss`, ...), `RegressionEvaluator` (`rmse`, `mae`, `r2`, `var`), `ClusteringEvaluator` (silhouette), `RankingEvaluator`. Note `BinaryClassificationEvaluator` reads `rawPredictionCol` (default `rawPrediction`), not hard labels.

#### Practice on Databricks

Log every CV run with MLflow (autologging for `pyspark.ml` logs each CV candidate as a child run when `mlflow.pyspark.ml.autolog()` is enabled; it logs tuned parameter maps and metrics; see section 6).

---

### 4. Distributed Training

Spark was designed for data-parallel dataflow; deep learning needs tightly coupled, communicating workers (all-reduce). Three issues: **gang scheduling** (all workers must start together), **inter-worker communication** (NCCL/MPI/gRPC), and **data loading** (feeding GPUs from Delta/Parquet).

#### Barrier execution mode

`rdd.barrier().mapPartitions(fn)` marks a stage as a **barrier stage**: all tasks launch simultaneously (or none do) and `BarrierTaskContext` provides `barrier()` (global sync), `allGather(message)`, and `getTaskInfos()` (addresses of peers). If any task fails the whole stage restarts. The cluster must have enough free slots for all tasks at once, else the job waits (and a `spark.scheduler.barrier.maxConcurrentTasksCheck.*` check can fail the job with "not enough slots"). Dynamic allocation is not compatible with barrier stages in all cases; adaptive execution does not change barrier stage task counts. All distributed DL launchers on Spark build on this (covered further in Module 15).

#### TorchDistributor (PyTorch)

`pyspark.ml.torch.distributor.TorchDistributor` (Spark 3.4+) runs a PyTorch training function with `torch.distributed` (NCCL backend for GPUs, Gloo for CPUs), launching via `torchrun`-like semantics.

```python
from pyspark.ml.torch.distributor import TorchDistributor

def train(lr, epochs):
    import os, torch, torch.distributed as dist
    from torch.nn.parallel import DistributedDataParallel as DDP
    dist.init_process_group("nccl")
    local_rank = int(os.environ["LOCAL_RANK"])
    torch.cuda.set_device(local_rank)
    model = build_model().cuda(local_rank)
    ddp = DDP(model, device_ids=[local_rank])
    opt = torch.optim.AdamW(ddp.parameters(), lr=lr)
    for epoch in range(epochs):
        for batch in make_loader(shard=dist.get_rank(), world_size=dist.get_world_size()):
            ...
    if dist.get_rank() == 0:
        torch.save(ddp.module.state_dict(), "/Volumes/main/ml/ckpt/model.pt")
    dist.destroy_process_group()
    return "done"

# Single node, 4 GPUs (local_mode=True) vs. multi-node (local_mode=False, num_processes = total GPUs)
TorchDistributor(num_processes=4, local_mode=True, use_gpu=True).run(train, 1e-4, 3)
TorchDistributor(num_processes=16, local_mode=False, use_gpu=True).run(train, 1e-4, 3)
```

Key points: `num_processes` is the number of training processes (with `use_gpu=True` one per GPU); in distributed mode it needs that many *task slots with GPUs*, which depends on `spark.task.resource.gpu.amount` (set to 1 so one task holds one GPU) and Spark GPU-aware scheduling (`spark.executor.resource.gpu.amount`). Your function should import libs inside it (it is pickled and shipped); data loading must shard per rank (e.g., Mosaic Streaming `StreamingDataset`, Petastorm, or `datasets` with `shard`). The driver gets the function's return value from rank 0 only.

#### Horovod (HorovodRunner)

`sparkdl.HorovodRunner` (Databricks Runtime ML) wraps Horovod's ring all-reduce on barrier stages: `HorovodRunner(np=N).run(train_fn)`; `np < 0` runs on the driver with `abs(np)` processes (local). Works for PyTorch, TensorFlow/Keras, MXNet. Horovod is in maintenance; for new PyTorch work use `TorchDistributor`/native DDP/FSDP or DeepSpeed; Horovod remains for legacy TF code. Data loading was classically Petastorm via `spark-converter`:

```python
from petastorm.spark import SparkDatasetConverter, make_spark_converter
spark.conf.set(SparkDatasetConverter.PARENT_CACHE_DIR_URL_CONF, "file:///dbfs/tmp/petastorm/cache")
converter = make_spark_converter(train_df)          # materialises df to Parquet cache
with converter.make_torch_dataloader(batch_size=256, cur_shard=hvd.rank(), shard_count=hvd.size()) as loader: ...
```

#### spark-tensorflow-distributor

`spark_tensorflow_distributor.MirroredStrategyRunner(num_slots=N, local_mode=False, use_gpu=True).run(train_fn)` runs TF `MultiWorkerMirroredStrategy` across barrier-mode tasks (OSS project, `spark-tensorflow-distributor` on PyPI; relatively low activity; verify maintenance status). On Databricks, TF multi-node jobs also use HorovodRunner or the `TorchDistributor` analogue is absent, so most new work has moved to PyTorch.

#### Other distributed options

| Option | Use | Notes |
|---|---|---|
| `xgboost.spark.SparkXGBClassifier/Regressor` (XGBoost 1.7+) | Distributed GBDT on Spark DataFrames; `num_workers`, `use_gpu` | Barrier mode; each worker holds its partition in memory; data must fit across workers |
| SynapseML LightGBM | Distributed LightGBM | Third-party library |
| `pyspark.ml` | CPU linear/tree/ALS at scale | See section 1 |
| Ray on Spark (`ray.util.spark.setup_ray_cluster`) | Ray Train/Tune/Data on Databricks | Alternative to Spark-native launchers |
| DeepSpeed / FSDP via TorchDistributor | LLM-scale training | Mosaic AI Training for managed LLM fine-tuning (Module 18) |
| Single-node multi-GPU | Often sufficient | Avoid cluster complexity if the model fits on one 8-GPU node |

#### Choosing

1. Can it fit on one machine (even with sampling)? Train single-node (bigger instance), and parallelise **hyperparameter search** or **per-group models** with Spark instead (cheap, embarrassingly parallel).
2. Tabular GBDT at scale: `SparkXGB*`, LightGBM on Spark or MLlib GBT.
3. Deep learning data-parallel: `TorchDistributor` (+DDP/FSDP/DeepSpeed), data via Mosaic Streaming/Petastorm.
4. Always pre-materialise training data to Delta/Parquet and shard by rank; do not `collect` to the driver.

#### Failure modes

- Not enough GPU task slots: job hangs pending resources.
- Different library versions on workers: install via cluster libraries/init scripts, not `%pip` on driver only (`%pip` in notebooks installs on all nodes of the cluster for Databricks notebooks, but not into already running barrier tasks' process unless restarted; verify).
- NCCL network configuration: set `NCCL_SOCKET_IFNAME`; ensure intra-cluster ports are open.
- Checkpointing: write checkpoints from rank 0 to a UC volume / cloud storage; plan for gang-restart on any task failure (barrier semantics) with resume-from-checkpoint logic.
- Data skew across ranks causes hangs at all-reduce barriers (ranks with fewer batches finish early while others wait): ensure equal steps per epoch (drop last / pad).

---

### 5. MLflow Overview

MLflow is an open-source platform (Databricks is its primary steward; MLflow is also an Apache-licensed Linux Foundation project) for the ML lifecycle. Managed MLflow on Databricks adds a hosted tracking server, Unity Catalog model registry, auto-logging integration with notebooks (experiments auto-created per notebook), and access control.

| Component | Purpose | Key API |
|---|---|---|
| **Tracking** | Log params, metrics, artifacts, tags, source; compare runs | `mlflow.start_run`, `log_param`, `log_metric`, `log_artifact`, `autolog` |
| **Models** | Standard packaging format with *flavors* (sklearn, pytorch, spark, xgboost, transformers, pyfunc...) | `mlflow.<flavor>.log_model`, `mlflow.pyfunc.load_model` |
| **Model Registry** | Versioned model store with lineage, aliases, tags | `mlflow.register_model`, `MlflowClient` |
| **Projects** | Reproducible packaging (`MLproject` file, conda/docker env) | `mlflow run` (little used on Databricks; Workflows + Asset Bundles replace it) |
| **Evaluate** | `mlflow.evaluate` / `mlflow.models.evaluate` standardised metrics and plots; GenAI evaluation (Module 18) | |
| **Tracing / GenAI** | LLM traces, prompt registry (Module 18) | |
| **Deployments** | Deployment targets/client (`mlflow.deployments`) | |

```
 training code ──log──► Tracking server (backend store: runs/params/metrics; artifact store: S3/ADLS/UC volume)
       │                         │
       └──log_model──► Run artifact `model/` (MLmodel YAML + env + weights)
                                   │ register_model
                                   ▼
                      UC Registry: catalog.schema.model  v1, v2, ...   aliases: champion, challenger
                                   │
                  batch (spark_udf) / Model Serving endpoint / UC function
```

#### The MLmodel format

A logged model directory contains:

```
model/
  MLmodel            # YAML: flavors, signature, input_example ref, mlflow_version, run_id, model_uuid
  model.pkl          # flavor-specific artifact(s)
  conda.yaml / python_env.yaml / requirements.txt
  input_example.json
```

`MLmodel` lists multiple flavors (e.g. `sklearn` and `python_function`); `pyfunc` is the universal interface: `predict(model_input) -> predictions`, enabling serving and `spark_udf` regardless of the underlying library. A **signature** (input/output schema, optionally params) enables validation at inference; infer it with `mlflow.models.infer_signature(X, y_pred)`. Strongly typed signatures are required for Unity Catalog registration (registering a model to UC without a signature fails).

#### Databricks specifics

- Workspace tracking URI is `databricks`; registry URI for UC is `databricks-uc` (`mlflow.set_registry_uri("databricks-uc")`). In recent MLflow 3.x versions UC is the default registry on Databricks (verify per runtime).
- Experiments live in the workspace path (`/Users/<user>/<name>`) or are notebook-scoped; since MLflow 2.x/3.x experiments can also be linked to Git folders and notebooks.
- Artifacts default to a Databricks-managed location (DBFS root/ workspace storage) for legacy; Unity Catalog volumes can host artifacts for experiments (`artifact_location` set at experiment creation, verify).
- MLflow 3 introduced the **LoggedModel** entity (models as first-class objects tracked across environments, linked to runs, deployments) and `name=` instead of `artifact_path` in `log_model`; `artifact_path` is deprecated in 3.x (verify). Code in this module uses `artifact_path`/`name` style that works with MLflow 2.x, noting the newer spelling.

---

### 6. MLflow Tracking

#### Concepts

- **Experiment**: a named collection of runs. **Run**: one execution (code version, start/end, params (immutable per key), metrics (time series with step), tags, artifacts).
- Params are strings (written once per run; re-logging a different value raises an error), metrics are floats (can be logged repeatedly with `step`/`timestamp`), tags are mutable.

```python
import mlflow, mlflow.sklearn
from mlflow.models import infer_signature
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import roc_auc_score, average_precision_score

mlflow.set_registry_uri("databricks-uc")
mlflow.set_experiment("/Shared/churn/experiments")        # on Databricks: absolute workspace path

with mlflow.start_run(run_name="rf_baseline") as run:
    params = {"n_estimators": 300, "max_depth": 12, "min_samples_leaf": 5, "random_state": 7}
    mlflow.log_params(params)
    mlflow.set_tags({"team": "growth", "data_version": "delta_v412", "git_sha": "ab12cd3"})

    clf = RandomForestClassifier(**params, n_jobs=-1).fit(X_train, y_train)
    proba = clf.predict_proba(X_val)[:, 1]
    mlflow.log_metrics({"val_auc": roc_auc_score(y_val, proba),
                        "val_ap": average_precision_score(y_val, proba)})

    sig = infer_signature(X_train, clf.predict_proba(X_train))
    mlflow.sklearn.log_model(clf, artifact_path="model", signature=sig,
                             input_example=X_train.head(5),
                             registered_model_name="main.ml.churn_rf")   # UC three-level name
    mlflow.log_artifact("confusion_matrix.png")
    print(run.info.run_id)
```

#### Autologging

`mlflow.autolog()` enables library-specific autologging for installed supported libraries (sklearn, xgboost, lightgbm, pytorch lightning, keras/tensorflow, statsmodels, spark, transformers, ...). On Databricks Runtime ML, autologging is **on by default for notebooks** (`mlflow.autolog` behaviour configured by the runtime; verify exact defaults). What it logs: params (estimator constructor params, all defaults included), training metrics, post-training metrics for `score`/`predict` calls on sklearn, model artifact + signature (`log_models=True`; `log_input_examples=False`, `log_model_signatures=True` defaults), feature importance plots for tree models, and **child runs for `GridSearchCV`/`RandomizedSearchCV`/`CrossValidator`** (the best model parent run + children).

```python
mlflow.sklearn.autolog(log_input_examples=True, log_models=True, silent=True, max_tuning_runs=20)
mlflow.pyspark.ml.autolog()                  # MLlib: only logs when a CV/TVS is run or estimator.fit with supported params (verify)
mlflow.xgboost.autolog(log_datasets=True)
```

Autologging caveats: a stray `fit` creates runs you did not intend (noise, cost in the tracking store); it can be disabled with `mlflow.autolog(disable=True)`; models are logged with data-independent defaults; hyperparameter tuning with many trials can create thousands of child runs (`max_tuning_runs`). Autolog logs *post-training metrics* for evaluation calls inside the run context (e.g., `score` on a dataset gets name `<prefix>_score`).

#### Nested runs and parallel runs from Spark

```python
with mlflow.start_run(run_name="hpo_parent") as parent:
    for depth in [4, 8, 12]:
        with mlflow.start_run(run_name=f"depth_{depth}", nested=True):
            mlflow.log_param("max_depth", depth)
            ...
```

When tuning in parallel with Spark tasks (e.g. `pandas_udf`/`mapInPandas` or Hyperopt `SparkTrials`), worker processes don't share the driver's active run context: pass `parent_run_id` and `experiment_id` explicitly and create runs on workers with `mlflow.start_run(run_id=..., nested=True)` or `MlflowClient().create_run(experiment_id, tags={"mlflow.parentRunId": parent_id})`. On Databricks workers need the tracking URI and credentials: use `mlflow.set_tracking_uri("databricks")` and ensure the host/token env is propagated (in notebooks, `dbutils`-derived context env vars are set on the driver only; for workers pass `DATABRICKS_HOST` / `DATABRICKS_TOKEN` via the function closure (from secrets) or use `mlflow.utils.databricks_utils` context helpers; verify).

#### Search and comparison

```python
runs = mlflow.search_runs(experiment_names=["/Shared/churn/experiments"],
                          filter_string="metrics.val_auc > 0.85 and params.max_depth = '12' and tags.team = 'growth'",
                          order_by=["metrics.val_auc DESC"], max_results=20)       # returns pandas DataFrame
best_run_id = runs.loc[0, "run_id"]
```

Note that `params.*` comparisons are string comparisons. Use the client for lower-level access: `MlflowClient().get_metric_history(run_id, "loss")`.

#### Datasets and lineage

`mlflow.log_input(mlflow.data.from_spark(df, table_name="main.ml.churn_features", version="412"), context="training")` records the dataset (source, schema, digest) and, on Databricks with Unity Catalog, lineage between the table and the run/model (verify). Autolog can capture datasets when `log_datasets=True`.

#### Operational details

- **Throughput**: logging metrics per step at high frequency to the hosted server adds latency: batch with `log_metrics(step=...)` or `mlflow.log_batch`; the client auto-batches async in newer versions (`synchronous=False` in `log_metric(s)`, MLflow >= 2.8 (verify)).
- **Reproducibility**: log code version (Databricks logs notebook/Git commit automatically in tags `mlflow.source.git.commit`), environment (`pip_requirements` in log_model), seeds, data version (Delta table version / `DESCRIBE HISTORY` version, or `mlflow.data` digest).
- **Artifacts**: for large artifacts use the volume/artifact store directly; `log_artifacts(local_dir)` uploads serially.
- **Permissions**: experiments have `CAN READ/EDIT/MANAGE`; artifacts inherit.
- **Model signature with params and `pyfunc` custom models**: use `mlflow.pyfunc.PythonModel` for pre/post-processing wrappers:

```python
import mlflow.pyfunc

class ChurnWrapper(mlflow.pyfunc.PythonModel):
    def load_context(self, context):
        import joblib
        self.model = joblib.load(context.artifacts["model_path"])
        self.threshold = 0.5
    def predict(self, context, model_input, params=None):
        thr = (params or {}).get("threshold", self.threshold)
        p = self.model.predict_proba(model_input)[:, 1]
        return (p >= thr).astype(int)

mlflow.pyfunc.log_model(
    artifact_path="model", python_model=ChurnWrapper(),
    artifacts={"model_path": "/tmp/model.joblib"},
    pip_requirements=["scikit-learn==1.4.2", "joblib"],
    signature=infer_signature(X_train, [0], params={"threshold": 0.5}))
```

---

### 7. MLflow Model Registry

Two registries exist on Databricks:

| | Workspace Model Registry (legacy) | **Unity Catalog models** (recommended) |
|---|---|---|
| Naming | Flat name | `catalog.schema.model` |
| Lifecycle | **Stages**: None / Staging / Production / Archived (deprecated) | **Aliases** (e.g. `champion`, `challenger`) + tags |
| Governance | Workspace ACLs | UC privileges (`EXECUTE`, `APPLY TAG`, `CREATE MODEL`...), cross-workspace access, lineage, audit |
| Scope | Single workspace | Account-wide metastore, across workspaces |
| Status | Legacy; stages deprecated since MLflow 2.9 | Current |

Because stages are deprecated, "promote to Production" is now: **copy/alias**. Use aliases for deployment pointers and tags for metadata/status (e.g., `validation_status=passed`).

```python
import mlflow
from mlflow import MlflowClient

mlflow.set_registry_uri("databricks-uc")
client = MlflowClient()
name = "main.ml.churn_rf"

# 1. register a logged model (or use registered_model_name in log_model)
mv = mlflow.register_model(f"runs:/{run_id}/model", name)       # creates version N
print(mv.version)

# 2. metadata
client.set_model_version_tag(name, mv.version, "validation_status", "pending")
client.update_model_version(name, mv.version, description="RF baseline, train snapshot v412")

# 3. validation gate, then alias
metrics = client.get_run(mv.run_id).data.metrics
if metrics["val_auc"] >= 0.85:
    client.set_model_version_tag(name, mv.version, "validation_status", "passed")
    client.set_registered_model_alias(name, "challenger", mv.version)

# 4. promote challenger -> champion after shadow/AB test
ver = client.get_model_version_by_alias(name, "challenger").version
client.set_registered_model_alias(name, "champion", ver)           # atomic repoint; previous champion is simply no longer aliased

# 5. consumers load by alias (no code change when promoting/rolling back)
model = mlflow.pyfunc.load_model(f"models:/{name}@champion")
```

Notes:

- Alias updates are **atomic pointer moves**; rollback = re-point `champion` to the previous version. An alias points to exactly one version; a version can have many aliases.
- Reserved alias naming: avoid names like `v1` (aliases cannot be of the form `v<number>` (verify)).
- `models:/name/3` (version), `models:/name@alias`. The old `models:/name/Production` stage URI only works with the workspace registry.
- Registering requires a **signature**, and model artifacts live in UC-managed storage (`MANAGED` location of the schema/catalog).
- Permissions: `CREATE MODEL` on schema to register; `EXECUTE` on model to load/serve; ownership for alias/tag edits (`APPLY TAG`, owner or `MANAGE`).
- **CI/CD pattern** (deploy-code, not deploy-models): promote the *training code* across dev/staging/prod catalogs and retrain in each environment (Databricks MLOps Stacks recommendation), or copy model versions between catalogs: `client.copy_model_version(src_uri, dst_name)`.
- **Webhooks** of the legacy registry are replaced by Databricks Jobs triggered by model-version events (UC "model version created" triggers via Workflows or Lakehouse events, verify) and by system tables / audit logs.
- Lineage: UC tracks table -> run -> model version -> endpoint where logged with dataset/feature-engineering metadata.
- Model validation job: load candidate, evaluate on holdout with `mlflow.evaluate`, compare vs. champion on the same data, check latency/size, fairness metrics, then set alias.

```python
import mlflow
result = mlflow.evaluate(
    model=f"models:/{name}/{mv.version}", data=holdout_pdf, targets="label",
    model_type="classifier", evaluators=["default"])
champ = mlflow.evaluate(model=f"models:/{name}@champion", data=holdout_pdf, targets="label", model_type="classifier")
assert result.metrics["roc_auc"] >= champ.metrics["roc_auc"] - 0.002
```

(Metric key names such as `roc_auc` come from MLflow's default classifier evaluator; confirm with `result.metrics.keys()`.)

---

### 8. Feature Store

Databricks Feature Engineering in Unity Catalog treats **any Delta table with a primary key** (declared via `PRIMARY KEY` constraint; time-series tables add a `TIMESERIES` key) as a **feature table**. Benefits: reuse and discovery (UC search/lineage), consistent feature computation between training and inference, **point-in-time-correct joins**, automatic feature lookup at serving time, and online stores for low-latency retrieval.

```
 raw/silver ──compute──► feature table(s) (Delta, PK = entity key [+ TIMESERIES ts])
                           │                       │ publish
              create_training_set(label_df, feature_lookups)    ▼ online table / online store (low-latency key-value)
                           │                              
                           ▼
          training DataFrame ──► model trained ──► log_model via fe.log_model (packages feature lookup spec)
                                                          │
                          Model Serving / batch score_batch: looks up features by key automatically
```

#### Create a feature table

```python
from databricks.feature_engineering import FeatureEngineeringClient, FeatureLookup
fe = FeatureEngineeringClient()

features_df = (spark.table("main.silver.transactions")
    .groupBy("customer_id", F.window("txn_ts", "1 day").alias("w"))
    .agg(F.sum("amount").alias("spend_1d"), F.count("*").alias("txn_cnt_1d"))
    .select("customer_id", F.col("w.end").alias("feature_ts"), "spend_1d", "txn_cnt_1d"))

fe.create_table(
    name="main.ml.customer_daily_features",
    primary_keys=["customer_id", "feature_ts"],
    timeseries_columns="feature_ts",              # marks a time-series feature table (point-in-time lookups)
    df=features_df,
    description="Daily spend/txn features")

# upsert new feature values (merge on primary key)
fe.write_table(name="main.ml.customer_daily_features", df=new_features_df, mode="merge")
```

Equivalent SQL: `CREATE TABLE ... (customer_id BIGINT NOT NULL, feature_ts TIMESTAMP NOT NULL, ..., CONSTRAINT pk PRIMARY KEY (customer_id, feature_ts TIMESERIES))`. Arguments (`timeseries_columns`) and the `TIMESERIES` keyword reflect current documentation (older versions used `timestamp_keys`: verify).

#### Point-in-time lookups

For each label row `(customer_id, event_ts)`, the lookup returns the **latest feature value with `feature_ts <= event_ts`** (optionally within `lookback_window`). This prevents label leakage from future features.

```python
from datetime import timedelta
labels = spark.table("main.ml.churn_labels")        # customer_id, event_ts, churned

lookups = [
    FeatureLookup(table_name="main.ml.customer_daily_features",
                  feature_names=["spend_1d", "txn_cnt_1d"],
                  lookup_key="customer_id",
                  timestamp_lookup_key="event_ts",
                  lookback_window=timedelta(days=7)),     # stale features older than 7d become NULL
    FeatureLookup(table_name="main.ml.customer_profile",   # non-time-series (latest) table
                  feature_names=["tenure_months", "plan"],
                  lookup_key="customer_id"),
]

ts = fe.create_training_set(df=labels, feature_lookups=lookups, label="churned",
                            exclude_columns=["event_ts"])
train_df = ts.load_df()

with mlflow.start_run():
    model = train(train_df.toPandas())
    fe.log_model(model=model, artifact_path="model", flavor=mlflow.sklearn,
                 training_set=ts, registered_model_name="main.ml.churn_fe")
```

`fe.log_model` embeds the **feature spec** (which tables/keys/features) into the model package. At inference (`fe.score_batch(model_uri=..., df=df_with_keys)` or serving), features are looked up automatically, so the caller only supplies the lookup keys (and timestamp for PIT).

Under the hood the PIT join is an **as-of join**: for each label row find the max `feature_ts <= event_ts` per key. In Spark this is implemented as a range/windowed join (with optimisations such as bucketing by key), which is expensive for very large label sets: keep feature tables clustered by key, and set a `lookback_window` to bound the search.

#### Training/serving skew

The main failure mode in ML systems: features computed differently offline vs. online. Mitigations: define transformations once (feature table logic or **on-demand feature functions** as UC Python UDFs via `FeatureFunction(udf_name=..., output_name=..., input_bindings={...})`, computed at request time from request inputs and looked-up features), register them in UC, and use the packaged feature spec in the model.

#### Online serving

To serve features at low latency, publish the offline table to an **online store**: originally *online tables* (managed, synced from Delta with snapshot/triggered/continuous modes, require Change Data Feed on the source) and, in newer releases, Lakebase-based online feature stores (verify current product naming). Model Serving endpoints with feature-spec models do the lookup automatically against the online table (using the endpoint's service principal credentials). Feature freshness is determined by sync mode and your pipeline schedule; **streaming features** can be computed by a Structured Streaming job writing to the feature table with `fe.write_table(..., mode="merge")` (via `foreachBatch`).

#### Practices

- Primary keys must be `NOT NULL` and unique per key (+ timestamp); duplicates cause nondeterministic joins.
- Version features by adding new columns/tables instead of mutating semantics; breaking a feature's meaning silently corrupts production models that depend on it.
- Backfill with historical `feature_ts` values; the lookback window must match the feature refresh cadence.
- Record `feature_ts` semantic: *availability time* (when the data was known), not event time of the underlying data, to avoid leakage (e.g., a daily aggregate is "available" at the end of the day).
- Governance: UC permissions on feature tables; lineage ties features to models and endpoints.

---

### 9. AutoML

Databricks AutoML (Python API `databricks.automl`, or UI "Experiments > Create AutoML experiment") automates baseline modelling for **classification, regression, forecasting** (and, via separate offerings, LLM-oriented tasks).

```python
from databricks import automl

summary = automl.classify(
    dataset=spark.table("main.ml.churn_features"),   # Spark/pandas DataFrame or table
    target_col="churned",
    primary_metric="f1",                 # e.g. f1, log_loss, precision, accuracy, roc_auc
    timeout_minutes=30,
    max_trials=None,
    exclude_cols=["customer_id"],
    data_dir="/Volumes/main/ml/automl_tmp",
    time_col=None)                       # set to use time-based split (train/val/test in chronological order)

print(summary.best_trial.model_path, summary.best_trial.metrics)
print(summary.best_trial.notebook_url)
```

What it does (the "glass box" approach):

1. **Data prep & exploration**: profiles the data (generates a data exploration notebook using ydata-profiling), detects column semantic types, imputes missing values, handles categoricals, drops high-cardinality/ID-like columns heuristically, detects and warns about leakage-prone columns (verify), splits into train/validation/test (stratified for classification; chronological if `time_col`).
2. **Trials**: trains models from sklearn (`decision tree`, `random forest`, `logistic regression`, `LightGBM`, `XGBoost`; for forecasting `Prophet`, `ARIMA`/auto-ARIMA, `DeepAR` in newer versions (verify)), with hyperparameter search (Hyperopt/TPE, run in parallel on a single node's cores or distributed trials on cluster).
3. **Each trial is logged to MLflow** with its own **generated, editable notebook** (source code to reproduce) and the model artifact.
4. Returns `AutoMLSummary` with `best_trial`, `trials`, `output_table_name` (forecasting), `experiment`.

When to use: fast baselines, a sanity check of data signal/leakage, bootstrap code for engineers, citizen data scientists. Limitations: tabular/time series only, single-node sklearn-family models for training (data must fit in driver/worker memory; AutoML samples large datasets, check the sampling note in the output), limited feature engineering (no custom transformations except via the generated notebook edits), no deep learning, limited control of CV, cost of exploring trials. Treat results as a baseline; adopt the best trial's notebook, then add domain features, proper PIT-correct features, and robust evaluation.

Run AutoML on **ML Runtime** clusters (not on Standard access mode (verify)); serverless AutoML availability varies by release (verify).

---

### 10. Model Serving

**Mosaic AI Model Serving** (Databricks Model Serving) deploys MLflow models, foundation models, external models and agents behind a REST endpoint with managed autoscaling, serverless compute, monitoring, and UC governance.

#### Endpoint types

| Type | What |
|---|---|
| Custom model endpoints | Your MLflow pyfunc/sklearn/XGBoost/PyTorch/etc. models, CPU or GPU |
| Foundation Model APIs | Pay-per-token or provisioned throughput LLM endpoints (Module 18) |
| External models | Proxy to OpenAI/Anthropic/etc. with governance |
| Feature serving | Serve feature lookups/functions without a model |
| Agents | Mosaic AI Agent Framework deployments (Module 18) |

#### Create and call an endpoint

```python
from databricks.sdk import WorkspaceClient
from databricks.sdk.service.serving import EndpointCoreConfigInput, ServedEntityInput

w = WorkspaceClient()
w.serving_endpoints.create_and_wait(
    name="churn-champion",
    config=EndpointCoreConfigInput(served_entities=[
        ServedEntityInput(
            entity_name="main.ml.churn_fe",
            entity_version="7",                  # versions, not aliases, in the endpoint config
            workload_size="Small",               # Small / Medium / Large (concurrency tiers)
            scale_to_zero_enabled=True)]))
```

Query:

```python
import requests, os
r = requests.post(
    f"https://{os.environ['DBX_HOST']}/serving-endpoints/churn-champion/invocations",
    headers={"Authorization": f"Bearer {os.environ['DBX_TOKEN']}", "Content-Type": "application/json"},
    json={"dataframe_split": {"columns": ["customer_id", "event_ts"],
                              "data": [[1001, "2025-03-14T10:00:00"]]}})
print(r.json())            # {"predictions": [...]}
```

Accepted JSON payloads follow MLflow's scoring protocol: `dataframe_split`, `dataframe_records`, `instances`, `inputs` (tensor). SQL: `SELECT ai_query('churn-champion', request => named_struct(...))` or `ai_query` over a table for batch (Module 18); UI/SDK `w.serving_endpoints.query(name=..., dataframe_records=[...])`.

#### Behaviour and tuning

- **Workload size** = provisioned concurrency range (Small = 0-4 concurrent requests, Medium 8-16, Large 16-64 as I recall; verify); autoscaling adjusts concurrency within the size range based on traffic. **Scale to zero** removes compute after ~30 min of idleness: first request pays a cold start (tens of seconds to minutes depending on environment build and model size). Disable it for latency-critical paths.
- **Cold-start composition**: container build (the first deployment builds an environment from the model's `requirements`, can take minutes), model load, optional warm-up. Keep dependencies minimal; pin versions; large models inflate load time.
- **Limits** (check current docs): request payload ~16 MB, response limits, timeout ~297 s, queries-per-second limits per workspace/endpoint (default 200 QPS per endpoint, adjustable via support (verify)), model size limits (CPU 1 GB-class memory options ... verify).
- **Deployment changes** are **zero-downtime**: a new config creates a new served version, shifts traffic when healthy, retires the old. `traffic_config` supports **A/B or canary splits** between served entities (`TrafficConfig(routes=[Route(served_model_name="v7", traffic_percentage=90), ...)])`.
- **Inference tables** (AI Gateway inference tables): log request/response payloads to a UC Delta table for monitoring, auditing, and retraining; used by Lakehouse Monitoring for drift/quality (Module 13).
- **Auth**: OAuth/PAT bearer, service principals; for feature lookups, the endpoint needs access to online tables (`EXECUTE`/`SELECT` privileges on the feature spec's tables).
- **Custom code**: `mlflow.pyfunc.PythonModel` for pre/post-processing; custom pip/conda; secrets via environment variables referencing secret scopes (`{{secrets/scope/key}}`).
- **GPU endpoints** for deep models; **provisioned throughput** for LLMs (Module 18).
- **Batch vs. real-time**: for scoring millions of rows use batch inference (below) not an endpoint; endpoint per-request overhead and cost per concurrency-hour make it inefficient for bulk.

```python
# Batch inference with the same registered model
import mlflow
model_uri = "models:/main.ml.churn_rf@champion"
score_udf = mlflow.pyfunc.spark_udf(spark, model_uri=model_uri, result_type="double", env_manager="virtualenv")   # or "local"/"conda"
scored = spark.table("main.ml.customers_today").withColumn("churn_prob", score_udf(*feature_cols))
scored.write.mode("overwrite").saveAsTable("main.ml.churn_scores")
```

`env_manager="virtualenv"` (or `"uv"`, newer) builds the model's declared environment on each executor for dependency fidelity; `"local"` assumes the cluster already has compatible libraries (faster, riskier). `spark_udf` loads the model once per Python worker (per task process) and predicts in Arrow batches; setting `spark.sql.execution.arrow.maxRecordsPerBatch` (default 10000) bounds batch size.

#### Monitoring and operations

- Endpoint metrics: latency percentiles, QPS, error rates, provisioned concurrency, CPU/memory (UI / `system.serving.*` tables / Prometheus-compatible metrics export (verify)).
- Logs: build logs (environment), serve logs (stdout/stderr).
- Rollback: re-point the served entity to the previous version (config update) or move the alias if the endpoint resolves aliases via your deployment job.
- Model drift: Lakehouse Monitoring on inference tables with ground-truth join.

---

### 11. Pandas API on Spark

Formerly **Koalas** (merged into PySpark 3.2 as `pyspark.pandas`): a pandas-like API (`DataFrame`, `Series`, `Index`) executing on Spark.

```python
import pyspark.pandas as ps

psdf = ps.read_delta("/Volumes/main/ml/data/events")       # or ps.read_parquet / ps.read_csv / ps.sql("SELECT ...")
psdf["amount_usd"] = psdf["amount"] * psdf["fx_rate"]
daily = (psdf[psdf["status"] == "ok"]
         .groupby(["country", psdf["ts"].dt.date])["amount_usd"].sum()
         .sort_index())
sdf = daily.reset_index().to_spark()                         # to Spark DataFrame
pdf = daily.head(1000).to_pandas()                           # bring to local pandas (collect)
```

#### Interoperability

| From | To | Call |
|---|---|---|
| Spark DF | pandas-on-Spark | `sdf.pandas_api()` (3.3+; `to_pandas_on_spark()` older/deprecated) |
| pandas-on-Spark | Spark DF | `psdf.to_spark()` (`index_col=` to keep index) |
| pandas-on-Spark | pandas | `psdf.to_pandas()` (collects: memory!) |
| pandas | pandas-on-Spark | `ps.from_pandas(pdf)` |

#### Internals that matter

- **Lazy**: operations build a Spark plan; execution happens on actions (`.head()`, `.to_pandas()`, `repr`, `.to_*`).
- **Index**: pandas semantics require an index. Spark has none. The **default index** (`compute.default_index_type`) is created when you don't specify an index column:
  - `sequence` (default in OSS): global row number via a window with no partitioning, which **moves all data to a single partition** (a single node bottleneck / OOM at scale).
  - `distributed-sequence`: computes sequence with a two-pass approach, distributed; **default on Databricks** (and recommended).
  - `distributed`: monotonically increasing ids, no consecutiveness guarantee, cheapest, ordering not meaningful.
  Set with `ps.set_option("compute.default_index_type", "distributed")` or use `index_col` when reading to avoid generation entirely. Avoid operations needing the index to be materialised (alignment on default index).
- **Ordering**: Spark doesn't guarantee order; pandas-on-Spark preserves order for operations like `sort_values`/`head` by sorting; unordered `head()` is typically from the first partitions (cheap). `sort_values` triggers a global sort/shuffle.
- **Operations on different DataFrames** (`psdf1["a"] + psdf2["b"]`) require **joins on the index**: disabled by default to prevent accidental huge joins: `ps.set_option("compute.ops_on_diff_frames", True)` enables (expensive).
- **`compute.max_rows`** (default 1000): limits what `repr`/`head`-like display operations compute; `compute.shortcut_limit` (1000) lets some ops compute on a sample/first rows in pandas; both options trade speed for exactness. Configure via `ps.options`.
- **Not supported / differences**: row-wise Python loops (`iterrows` works but pulls rows to the driver), `apply` with Python functions (row-wise lambdas become UDFs; `ps.DataFrame.apply(func, axis=1)` infers the output type by running on first rows (`compute.shortcut_limit`) unless you give a **return type hint**: slow without it), in-place semantic differences, mutable views (no `SettingWithCopy`), `inplace` on slices, certain index types (`MultiIndex` partially), full `groupby.apply` (supported with type hints; internally `applyInPandas`), `rolling` windows use Spark windows requiring ordering, sparse types.
- **Type mapping**: pandas `object` strings become Spark `StringType`; nullable ints use `Int64` semantics vs NaN (Spark has null and NaN distinct: pandas-on-Spark `isnull()` handles both).

```python
# Always give return type hints to apply for large data
def to_bucket(s: ps.Series[int]) -> ps.Series[str]:       # type hints avoid the schema inference pass
    return s.map(lambda x: "hi" if x > 100 else "lo")
psdf["bucket"] = to_bucket(psdf["amount"])

# Prefer vectorised column ops (translate to Spark SQL expressions) over apply
psdf["capped"] = psdf["amount"].where(psdf["amount"] <= 100, other=100)
```

#### Migration guidance

1. Start with pandas code; replace `import pandas as pd` with `import pyspark.pandas as ps` and run on a sample; expect gaps.
2. Replace row-wise operations by vectorised expressions; add return-type hints.
3. Avoid `to_pandas()` on large frames; check `psdf.spark.explain()` to see the Spark plan (`psdf.spark.explain()`), `psdf.spark.cache()`, `psdf.spark.persist()`, `psdf.spark.frame()` returns the underlying DataFrame.
4. For performance-critical sections, drop to Spark DataFrame (`to_spark()`), use native functions or `applyInPandas`.
5. Be aware of ANSI mode differences: `pandas-on-Spark` historically expects non-ANSI semantics; with ANSI on (Spark 4 default) some ops (e.g., invalid casts) raise errors. Spark 4.0 added an option `compute.ansi_mode_support` (verify) to control this.
6. Plotting uses plotly by default (`plotting.backend`), and **sampling** for plots (`plotting.sample_ratio`, `plotting.max_rows`).

When *not* to use: tiny data (pandas is faster), heavy custom Python per-row logic (`applyInPandas` is better), complex ML (use MLlib/sklearn). It's primarily a **migration bridge**, rather than a long-term API: new pipelines typically use Spark DataFrames/SQL.

---

### 12. scikit-learn and XGBoost via Pandas UDFs

Single-node ML libraries (sklearn, XGBoost, statsmodels, Prophet) can still exploit Spark when the parallelism is across **groups / partitions / hyperparameters / rows to score**, using Arrow-based pandas functions.

#### Choosing the right API

| API | Signature | Use |
|---|---|---|
| Scalar `pandas_udf` | `Series -> Series` (same length) | Row-wise scoring with a loaded model |
| Iterator of Series `pandas_udf` | `Iterator[Series] -> Iterator[Series]` | **Scoring**: load the model once per task/process, not per batch |
| `groupBy().applyInPandas(fn, schema)` | `pd.DataFrame (group) -> pd.DataFrame` | **Train a model per group** (per store/sku/device); all rows of a group in memory in one worker |
| `mapInPandas(fn, schema)` | `Iterator[pd.DataFrame] -> Iterator[pd.DataFrame]` | Partition-wise batch scoring with arbitrary output schema |
| `cogroup().applyInPandas` | Two groups -> DF | Joins by group with custom logic |
| `applyInPandasWithState` | Streaming stateful pandas | Per-key state in streaming |
| `mapInArrow`/`applyInArrow` (3.3+/4.0) | Arrow tables | Zero-copy-ish, avoids pandas conversion (verify version) |

#### Distributed scoring with a broadcast model

```python
import pandas as pd, joblib, mlflow
from typing import Iterator
from pyspark.sql import functions as F
from pyspark.sql.functions import pandas_udf

model = mlflow.sklearn.load_model("models:/main.ml.churn_rf@champion")
bc_model = spark.sparkContext.broadcast(model)           # pickled once per executor, not per task closure

feature_cols = ["tenure", "monthly_charges", "num_tickets"]

@pandas_udf("double")
def predict_udf(batches: Iterator[pd.DataFrame]) -> Iterator[pd.Series]:    # struct input -> DataFrame
    m = bc_model.value                       # deserialised once per Python worker process (iterator form)
    for pdf in batches:
        yield pd.Series(m.predict_proba(pdf[feature_cols])[:, 1])

scored = df.withColumn("churn_prob", predict_udf(F.struct(*feature_cols)))
```

Why the iterator variant: with the scalar variant the setup code runs for every batch; the iterator pattern amortises model load. `spark.sql.execution.arrow.maxRecordsPerBatch` (default 10000) sets batch size; bigger batches are faster for vectorised models but increase memory. Python worker reuse is on (`spark.python.worker.reuse=true`). For big models (>100s MB) `broadcast` is OK but each Python worker process unpickles its own copy: memory = workers per executor x model size; `spark.executor.cores` (tasks per executor) controls this. Alternatively use `mlflow.pyfunc.spark_udf` which handles loading, environment, and Arrow.

#### Per-group models with `applyInPandas`

```python
from pyspark.sql.types import StructType, StructField, StringType, DoubleType, IntegerType
import numpy as np

result_schema = StructType([
    StructField("store_id", StringType()), StructField("n_rows", IntegerType()),
    StructField("rmse", DoubleType()), StructField("coef_price", DoubleType())])

def train_store_model(pdf: pd.DataFrame) -> pd.DataFrame:
    import mlflow
    from sklearn.linear_model import Ridge
    from sklearn.model_selection import train_test_split
    from sklearn.metrics import mean_squared_error
    store = pdf["store_id"].iloc[0]
    X, y = pdf[["price", "promo", "dow"]], pdf["units"]
    if len(pdf) < 50:
        return pd.DataFrame([{"store_id": store, "n_rows": len(pdf), "rmse": np.nan, "coef_price": np.nan}])
    Xtr, Xva, ytr, yva = train_test_split(X, y, test_size=0.2, random_state=0)
    m = Ridge(alpha=1.0).fit(Xtr, ytr)
    rmse = float(np.sqrt(mean_squared_error(yva, m.predict(Xva))))
    # persist per-group model somewhere shared (volume / MLflow with explicit run/exp ids) if needed
    return pd.DataFrame([{"store_id": store, "n_rows": len(pdf), "rmse": rmse, "coef_price": float(m.coef_[0])}])

res = (spark.table("main.ml.store_sales")
       .repartition("store_id")                       # optional: control parallelism; AQE/shuffle partitions otherwise
       .groupBy("store_id")
       .applyInPandas(train_store_model, schema=result_schema))
res.write.mode("overwrite").saveAsTable("main.ml.store_model_metrics")
```

Considerations:

- **Skew**: one huge group becomes one giant task and may OOM; consider splitting (time slices) or training that group separately on a bigger node. Check the distribution first: `groupBy("store_id").count().describe()`.
- **Parallelism** = min(#groups, shuffle partitions, total cores). Many tiny groups -> per-group overhead (Python function call) is small relative to sklearn overhead; thousands to millions of groups feasible, but write one model per group carefully (use a model-store layout or log aggregated results; thousands of MLflow runs from workers are heavy).
- **CPU thread oversubscription**: sklearn/XGBoost use multiple threads (`n_jobs`, `nthread`); with `spark.executor.cores` tasks per executor each spawning N threads, you oversubscribe. Set `n_jobs=1` / `nthread=1` inside `applyInPandas`, or limit tasks per executor via `spark.task.cpus`.
- **Memory**: Python workers are outside the JVM heap: configure `spark.executor.memoryOverhead` and `spark.executor.pyspark.memory` (unset by default) for pandas-heavy tasks. OOM kills appear as "Container killed by YARN/Container exited... exit code 137" or "Python worker exited unexpectedly (crashed)".
- **Schema contract**: the returned pandas DataFrame must match the declared schema (column names, castable types), otherwise errors like `ValueError: Length of values does not match` or type mismatches (Arrow conversion).
- **Determinism**: set seeds; group order is non-deterministic.

#### Distributed XGBoost

```python
from xgboost.spark import SparkXGBClassifier
from pyspark.ml.feature import VectorAssembler

xgb = SparkXGBClassifier(
    features_col="features", label_col="label",
    num_workers=8,                    # barrier-mode tasks, one XGBoost worker each
    use_gpu=False, n_estimators=400, max_depth=6, learning_rate=0.05,
    eval_metric="aucpr", missing=float("nan"))
model = xgb.fit(VectorAssembler(inputCols=feature_cols, outputCol="features").transform(train))
pred = model.transform(test)
```

Notes: it is MLlib-compatible (can sit in a `Pipeline`, `CrossValidator`), uses barrier execution and Rabit/collective communication; `num_workers` should be <= available task slots; the data is repartitioned to `num_workers`; each worker loads its partition into memory (DMatrix) so memory per worker matters; early stopping needs `validation_indicator_col`. For datasets that fit on one node, single-node XGBoost on a big machine (+ GPU) is often faster and simpler than a distributed fit; and tune hyperparameters in parallel with Optuna/Hyperopt across Spark tasks, each training a single-node model on broadcast data.

#### Parallel hyperparameter search (single-node models)

```python
# joblib-spark backend: scikit-learn's search parallelised as Spark tasks (one fit per task)
from joblibspark import register_spark
from joblib import parallel_backend
from sklearn.model_selection import RandomizedSearchCV
from sklearn.ensemble import GradientBoostingClassifier
from scipy.stats import randint, uniform

register_spark()
search = RandomizedSearchCV(
    GradientBoostingClassifier(random_state=0),
    {"n_estimators": randint(100, 600), "max_depth": randint(2, 8), "learning_rate": uniform(0.01, 0.2)},
    n_iter=64, cv=3, scoring="roc_auc", random_state=0)
with parallel_backend("spark", n_jobs=16):
    search.fit(X_train, y_train)          # X_train is pickled to each task: keep it modest in size
print(search.best_params_, search.best_score_)
```

The recommended tuning tooling on Databricks is evolving (Hyperopt `SparkTrials` is being deprecated in newer runtimes in favour of Optuna/Ray Tune; verify the current docs): the principle is one trial per Spark task with training data broadcast or read from a shared volume.

---

## Deep-dive Q&A

**Q1. (Intermediate) Why must `StringIndexer` and `StandardScaler` be fit on the training split only, and how does a `Pipeline` enforce that?**
They learn statistics (category frequencies, mean/std). Fitting on the full dataset lets test-set information influence preprocessing (leakage), inflating offline metrics. `Pipeline.fit(train)` fits each estimator stage on `train` (transformed by prior stages) and returns a `PipelineModel` of fitted transformers; calling `pm.transform(test)` only applies learned parameters. Inside `CrossValidator` with the full pipeline as estimator, preprocessing is refit per fold, which is correct but costs more.

**Q2. (Advanced) Your MLlib `LogisticRegression` on a 500M-row, 2M-feature sparse dataset runs out of driver memory. Why?**
Coefficients are `numFeatures x numClasses` doubles (2M x 1 = 16 MB for binary, fine), but L-BFGS keeps `m` correction pairs (default 10) of that size and each iteration `treeAggregate`s gradient vectors of that size from every partition, with dense aggregation buffers per task. For multinomial with 100 classes that is 200M doubles = 1.6 GB per buffer. Remedies: increase `aggregationDepth` (deeper tree aggregation reduces driver fan-in), raise `spark.driver.memory` and `spark.driver.maxResultSize`, use feature hashing to cut dimensionality, L1 regularisation / feature selection, or use another algorithm (GBT on selected features).

**Q3. (Intermediate) `CrossValidator` with 3 folds and a 12-point grid: how many models and how do you speed it up?**
36 fold-models plus one refit of the best params on the whole training set (37 fits). Speed up: `parallelism` > 1 (2-4), `TrainValidationSplit` instead (13 fits), cache the training DataFrame, move preprocessing outside the CV if leakage risk is negligible, shrink the grid (coarse then fine), reduce data with sampling for search, or use Optuna/Hyperopt with early stopping on single-node models.

**Q4. (Advanced) What is barrier execution mode and why do distributed DL launchers need it?**
A barrier stage schedules all its tasks simultaneously (gang scheduling) and gives them `BarrierTaskContext` (`barrier()`, `allGather`) to coordinate. Collective libraries (NCCL/MPI/Gloo) require all ranks to be alive and know each other's addresses; standard Spark would run tasks in waves and retry them independently, which would deadlock all-reduce. If one barrier task fails, the whole stage is relaunched. Consequences: you need enough free slots for all tasks at once, no speculative execution for these tasks, and checkpoint/resume logic since failure restarts all ranks.

**Q5. (Intermediate) `TorchDistributor(num_processes=8, local_mode=False, use_gpu=True)` hangs at start. What do you check?**
Cluster has fewer than 8 GPU task slots free (check `spark.task.resource.gpu.amount`, executor GPU count; a single-GPU-per-task setting is needed so each task owns one GPU); another job occupies the GPUs; workers cannot reach each other (security group/NCCL interface selection `NCCL_SOCKET_IFNAME`); libraries differ between driver and workers; or the training function blocks before `init_process_group` on some ranks (e.g., rank-specific data loading failing silently). Also verify `local_mode=False` expectations: processes are spread across executors.

**Q6. (Intermediate) Explain the MLflow concepts of experiment, run, params, metrics, tags, artifacts. What errors occur if you log a param twice?**
Experiment groups runs; a run records one execution. Params are immutable string key-values: re-logging the same key with a *different* value raises `MlflowException` (`Changing param values is not allowed`); same value is accepted. Metrics are float time series (key, value, step, timestamp), repeatable. Tags are mutable strings. Artifacts are files (models, plots) in the artifact store.

**Q7. (Advanced) How would you track hyperparameter trials executed on Spark workers in a single parent run?**
Create the parent run on the driver and pass `experiment_id` and `parent_run_id` into the worker function. On the worker, set the tracking URI and auth (host/token via closure or secrets), then create a child run with `MlflowClient().create_run(experiment_id, tags={"mlflow.parentRunId": parent_id})` (or `mlflow.start_run(experiment_id=..., nested=True)` with the parent tag), log params/metrics against that `run_id`, and terminate it. Workers do not inherit the driver's active run, so `mlflow.log_*` without explicit run context would create stray runs. Aggregate by returning metrics to the driver and also logging the best on the parent.

**Q8. (Intermediate) Stages are deprecated in the model registry. How do you implement dev -> staging -> prod promotion in Unity Catalog?**
Option 1: one UC model with **aliases** (`challenger`, `champion`) and tags (`validation_status`), promoted by a job after automated validation. Option 2: environment-per-catalog (`dev.ml.churn`, `prod.ml.churn`) and `copy_model_version` across catalogs, with permissions separating who can write to prod. Consumers load `models:/catalog.schema.model@champion`; rollback is re-pointing the alias. The "deploy code" pattern retrains in each environment using the same code instead of copying models.

**Q9. (Advanced) What is point-in-time correctness and how does `FeatureLookup(timestamp_lookup_key=...)` provide it?**
For each training row at event time `t`, only feature values that were available at or before `t` may be used; otherwise future information leaks into the model (inflated offline accuracy, poor production performance). With a time-series feature table (`TIMESERIES` key), the lookup does an as-of join: latest `feature_ts <= t` per key, bounded by `lookback_window`. The correctness depends on `feature_ts` meaning *availability time*; a daily aggregate stamped at 00:00 of the day it covers but computed at 23:59 leaks unless stamped at the end of day.

**Q10. (Intermediate) Why does a model logged with `fe.log_model` need only keys at inference time?**
The packaged feature spec (tables, features, lookup keys, timestamp key, feature functions) is stored with the model. `fe.score_batch` or a Model Serving endpoint reads that spec, joins the features from the offline/online store, applies on-demand functions, then calls the underlying model. This eliminates training/serving skew from re-implemented feature logic in clients.

**Q11. (Advanced) AutoML returned a model with 0.99 AUC. What do you do before celebrating?**
Suspect leakage or a trivial target proxy: inspect the generated data exploration notebook and feature importances; look for columns derived from the label (status codes set after the outcome, cancellation timestamps), IDs with temporal ordering, and duplicates across train/validation (AutoML random splits leak for time-dependent or grouped data; use `time_col`). Re-run with suspicious columns excluded and a time-based split, then rebuild features with point-in-time lookups. High AUC on random split but low on a future time window confirms leakage/drift.

**Q12. (Intermediate) A Model Serving endpoint with scale-to-zero has a 90 s first-request latency. Options?**
Disable scale-to-zero for latency-sensitive paths (pay for minimum provisioned concurrency), keep the model environment light to speed container build and model load, send periodic warm-up pings (cost vs. disabling), prefer smaller models/artifacts, or put an async/batch fallback in front. Cold start includes environment provisioning on first deploy (longest) and replica startup afterwards.

**Q13. (Advanced) Why is the default `sequence` index type dangerous in pandas API on Spark and what does Databricks use?**
`sequence` generates consecutive ids with a global window that has no partitioning, funnelling all rows into one partition on one task (OOM / very slow on big data). `distributed-sequence` computes per-partition counts first and then assigns offsets (distributed, still consecutive), and is the Databricks default; `distributed` uses monotonically increasing ids with gaps (cheapest). Avoid creating the default index by passing `index_col` when reading or `to_spark(index_col=...)`/`pandas_api(index_col=...)`.

**Q14. (Intermediate) What is the difference between `applyInPandas` and `mapInPandas`, and when use each for ML?**
`applyInPandas` after `groupBy` hands your function *all rows of one group* as one pandas DataFrame: use it to train one model per group (needs each group to fit in memory). `mapInPandas` hands an iterator of batches of a partition regardless of keys: use it for scoring where output rows need not correspond 1:1 or the schema differs from the input, and where the model is loaded once per task before the loop.

**Q15. (Advanced) A per-store `applyInPandas` training job has 99% of tasks finish in 2 minutes but one runs 3 hours then OOMs. Diagnose and fix.**
One store holds a huge share of rows (group skew); `applyInPandas` materialises the entire group as a pandas DataFrame in one Python worker (Arrow batches concatenated), exceeding memory. Confirm with `groupBy("store_id").count()`. Fixes: sample/aggregate the giant group (e.g., weekly aggregation), split it by time or sub-key and train sub-models, train that group separately on a high-memory node, increase `spark.executor.memory`/`memoryOverhead`/`spark.executor.pyspark.memory`, and use more efficient dtypes. Remember AQE skew handling does not split `applyInPandas` groups because grouping semantic must be preserved.

**Q16. (Intermediate) `mlflow.pyfunc.spark_udf` is slower than your custom pandas UDF. Why might that be, and when is it still the right choice?**
`spark_udf` may build an isolated environment (`env_manager="virtualenv"/"uv"/"conda"`) per executor, which adds startup cost, and uses a generic wrapper with schema handling. A custom Iterator pandas UDF with a broadcast model on a pre-prepared cluster avoids both. `spark_udf` is right when the model has pinned dependencies that differ from the cluster, when you want exactly the serving environment, or for flavors where loading is non-trivial; use `env_manager="local"` to skip environment creation when the cluster already matches.

**Q17. (Advanced) Why can `randomSplit` produce overlapping or missing rows between train and test?**
`randomSplit` samples with a seeded per-partition RNG after sorting rows within each partition for determinism; if the upstream DataFrame is recomputed and yields rows in a different partitioning/order (non-deterministic sources, `repartition` by round-robin, UDFs with randomness, changing data), each of the split DataFrames can be evaluated against different row sets, so a row can land in both or neither. Fix: `cache()`/materialise the DataFrame first, write it to a table, or split on a deterministic hash of a stable key (e.g., `F.abs(F.hash("customer_id")) % 100 < 80`), which also keeps all rows of an entity on one side (group leakage prevention).

**Q18. (Intermediate) How does `OneHotEncoder` interact with tree models and why might you skip it?**
Trees can split directly on categorical indices if the vector slot has nominal metadata (from `StringIndexer` + `VectorAssembler`) and `maxBins` >= max cardinality; one-hot would fragment a category into many sparse binary features, slowing training and diluting splits (and creating deep trees). For linear models and neural nets one-hot (or embeddings) is needed.

**Q19. (Advanced) Compare MLlib GBT, XGBoost-on-Spark, and single-node XGBoost with Spark-parallel HPO for a 200M-row x 100-feature tabular problem.**
200M x 100 doubles is roughly 160 GB raw: too big for most single nodes, borderline for a large one after dtype tightening (float32 = 80 GB). MLlib `GBTClassifier` is CPU-only, histogram-based, slower per tree and limited (`maxDepth` <= 30, `maxBins`), but integrates with Pipelines and needs no extra libraries. `SparkXGBClassifier` is typically much faster per iteration (native C++ hist/GPU), scales with `num_workers`, needs all partitions in worker memory and barrier scheduling. Single-node XGBoost on a sampled or downcast dataset with Spark-parallel HPO is often the best accuracy-per-dollar if a representative sample suffices (learning curves tell you). Decide using a learning curve over sample size.

**Q20. (Intermediate) What problem do MLflow *signatures* solve and what fails without one in Unity Catalog?**
A signature declares the input/output schema (column names, types, optionally tensor shapes and params). Serving and `pyfunc` validate payloads against it, catching schema drift at inference time. Registering to a UC model requires a signature (with both inputs and outputs); `log_model` without it results in a registration error. Infer with `infer_signature(X, model.predict(X))`.

---

## Worked examples

### Example A — Leak-free MLlib pipeline with tuning and MLflow

```python
import mlflow, mlflow.spark
from pyspark.ml import Pipeline
from pyspark.ml.feature import StringIndexer, OneHotEncoder, VectorAssembler, Imputer
from pyspark.ml.classification import GBTClassifier
from pyspark.ml.evaluation import BinaryClassificationEvaluator
from pyspark.ml.tuning import ParamGridBuilder, CrossValidator
from pyspark.sql import functions as F

mlflow.set_registry_uri("databricks-uc")
mlflow.set_experiment("/Shared/churn/mllib")

df = spark.table("main.ml.churn_features")
# deterministic, group-safe split: all rows of a customer land on the same side
split = F.abs(F.hash("customer_id")) % 100
train = df.where(split < 80).cache()
test  = df.where(split >= 80)

cats = ["plan", "region"]; nums = ["tenure", "monthly_charges", "num_tickets"]
stages = [
    StringIndexer(inputCols=cats, outputCols=[c + "_i" for c in cats], handleInvalid="keep"),
    OneHotEncoder(inputCols=[c + "_i" for c in cats], outputCols=[c + "_o" for c in cats], handleInvalid="keep"),
    Imputer(inputCols=nums, outputCols=[c + "_n" for c in nums], strategy="median"),
    VectorAssembler(inputCols=[c + "_o" for c in cats] + [c + "_n" for c in nums], outputCol="features"),
]
gbt = GBTClassifier(labelCol="churned", featuresCol="features", seed=1)
pipe = Pipeline(stages=stages + [gbt])

grid = (ParamGridBuilder().addGrid(gbt.maxDepth, [3, 5]).addGrid(gbt.maxIter, [50, 100]).build())
ev = BinaryClassificationEvaluator(labelCol="churned", metricName="areaUnderPR")
cv = CrossValidator(estimator=pipe, estimatorParamMaps=grid, evaluator=ev, numFolds=3, parallelism=2, seed=1)

with mlflow.start_run(run_name="gbt_cv"):
    cvm = cv.fit(train)
    mlflow.log_metric("cv_best_pr", max(cvm.avgMetrics))
    mlflow.log_metric("test_pr", ev.evaluate(cvm.bestModel.transform(test)))
    mlflow.log_params({"maxDepth": cvm.bestModel.stages[-1].getMaxDepth(),
                       "maxIter": cvm.bestModel.stages[-1].getMaxIter()})
    sample = train.limit(5).toPandas()
    mlflow.spark.log_model(cvm.bestModel, "model",
                           input_example=sample.drop(columns=["churned"]),
                           registered_model_name="main.ml.churn_gbt")
```

Under the hood:

1. The hash-based split is a deterministic filter (no shuffle) and prevents entity leakage; `cache()` avoids rereading Delta for each CV fold.
2. `CrossValidator.fit` creates 3 train/validation folds via random assignment (seeded), then for each fold submits `|grid|` fit jobs with `parallelism=2`; each `Pipeline.fit` refits indexers/imputer, then GBT. That is 12 pipeline fits + 1 refit = 13 pipeline fits where GBT dominates: each boosting iteration is a Spark job doing histogram aggregation, so Spark UI shows thousands of small jobs.
3. `mlflow.spark.log_model` writes the PipelineModel in Spark ML format plus an MLmodel with `spark` and `python_function` flavors; a signature is inferred from `input_example` only if provided with the output; for UC registration supply an explicit signature if inference fails (verify behaviour for Spark flavor).
4. Scoring later: `mlflow.spark.load_model(...)` returns the PipelineModel and `transform` runs on Spark; `spark_udf` also works.

### Example B — Point-in-time training set, UC model, batch scoring and alias promotion

```python
import mlflow, pandas as pd
from datetime import timedelta
from databricks.feature_engineering import FeatureEngineeringClient, FeatureLookup
from sklearn.ensemble import HistGradientBoostingClassifier
from sklearn.metrics import roc_auc_score
from mlflow import MlflowClient

mlflow.set_registry_uri("databricks-uc")
fe = FeatureEngineeringClient()
name = "main.ml.fraud_hgb"

labels = spark.table("main.ml.fraud_labels").select("account_id", "txn_ts", "is_fraud")
lookups = [
    FeatureLookup("main.ml.account_velocity", ["txn_cnt_1h", "amt_sum_24h"],
                  lookup_key="account_id", timestamp_lookup_key="txn_ts",
                  lookback_window=timedelta(hours=6)),
    FeatureLookup("main.ml.account_profile", ["age_days", "country"], lookup_key="account_id"),
]
ts = fe.create_training_set(labels, lookups, label="is_fraud")     # keep txn_ts to split chronologically
pdf = ts.load_df().toPandas().sort_values("txn_ts").drop(columns=["txn_ts", "account_id"])
pdf["country"] = pdf["country"].astype("category")

cut = int(len(pdf) * 0.8)                      # chronological split (pdf is sorted by txn_ts)
Xtr, ytr = pdf.drop(columns=["is_fraud"]).iloc[:cut], pdf["is_fraud"].iloc[:cut]
Xva, yva = pdf.drop(columns=["is_fraud"]).iloc[cut:], pdf["is_fraud"].iloc[cut:]

with mlflow.start_run() as run:
    m = HistGradientBoostingClassifier(categorical_features="from_dtype", max_iter=300).fit(Xtr, ytr)
    mlflow.log_metric("val_auc", roc_auc_score(yva, m.predict_proba(Xva)[:, 1]))
    fe.log_model(model=m, artifact_path="model", flavor=mlflow.sklearn,
                 training_set=ts, registered_model_name=name)

client = MlflowClient()
v = max(int(mv.version) for mv in client.search_model_versions(f"name='{name}'"))
client.set_registered_model_alias(name, "challenger", v)

# batch scoring with automatic feature lookup: caller supplies only keys (+ timestamp)
today = spark.table("main.ml.accounts_to_score").select("account_id", "txn_ts")
scored = fe.score_batch(model_uri=f"models:/{name}@challenger", df=today)
scored.write.mode("overwrite").saveAsTable("main.ml.fraud_scores")
```

Under the hood: `create_training_set` builds a Spark plan joining labels to each feature table; for the time-series table it adds an as-of join bounded by the lookback; `load_df()` triggers the join; `log_model` packages the sklearn model with a `feature_spec.yaml` (table names, feature names, keys); `score_batch` re-reads the spec and performs the same joins at scoring time, so features cannot drift from training logic. The split is chronological because the frame was sorted by `txn_ts` before dropping it (fraud data is temporal, so random splits overstate performance).

### Example C — Train one model per SKU with `applyInPandas`, track with MLflow, score with an iterator UDF

```python
import pandas as pd, numpy as np, mlflow, pickle
from pyspark.sql import functions as F, types as T

exp_id = mlflow.set_experiment("/Shared/forecast/per_sku").experiment_id
parent = mlflow.start_run(run_name="per_sku_training"); parent_id = parent.info.run_id; mlflow.end_run()

schema = T.StructType([T.StructField("sku", T.StringType()), T.StructField("mape", T.DoubleType()),
                       T.StructField("model_bytes", T.BinaryType())])

def fit_sku(pdf: pd.DataFrame) -> pd.DataFrame:
    from sklearn.ensemble import HistGradientBoostingRegressor
    sku = pdf["sku"].iloc[0]
    pdf = pdf.sort_values("week")
    feats = ["lag_1", "lag_4", "price", "promo", "woy"]
    cut = int(len(pdf) * 0.85)
    tr, va = pdf.iloc[:cut], pdf.iloc[cut:]               # chronological split
    m = HistGradientBoostingRegressor(max_iter=100, random_state=0).fit(tr[feats], tr["units"])
    pred = m.predict(va[feats])
    mape = float(np.mean(np.abs(pred - va["units"]) / np.maximum(va["units"], 1)))
    return pd.DataFrame([{"sku": sku, "mape": mape, "model_bytes": pickle.dumps(m)}])

models = (spark.table("main.ml.sku_weekly")
          .groupBy("sku").applyInPandas(fit_sku, schema))
models.write.mode("overwrite").saveAsTable("main.ml.sku_models")        # models stored as binary column

with mlflow.start_run(run_id=parent_id):
    mlflow.log_metric("median_mape", models.agg(F.percentile_approx("mape", 0.5)).first()[0])
    mlflow.log_metric("n_models", models.count())
```

Scoring joins features with models (small model table broadcast or co-grouped):

```python
from pyspark.sql.functions import pandas_udf

def score_group(pdf: pd.DataFrame) -> pd.DataFrame:
    m = pickle.loads(pdf["model_bytes"].iloc[0])
    feats = ["lag_1", "lag_4", "price", "promo", "woy"]
    out = pdf[["sku", "week"]].copy()
    out["forecast"] = m.predict(pdf[feats])
    return out

out_schema = "sku string, week date, forecast double"
scored = (spark.table("main.ml.sku_features_next")
          .join(spark.table("main.ml.sku_models").select("sku", "model_bytes"), "sku")
          .groupBy("sku").applyInPandas(score_group, out_schema))
```

Under the hood: `groupBy("sku")` shuffles by key (hash partitioning, default `spark.sql.shuffle.partitions`/AQE coalescing), each task receives its groups as Arrow record batches and the Python worker concatenates them into one pandas DataFrame per group; the output pandas DataFrame is converted back via Arrow. Storing pickled models in Delta is fine for thousands of small models, but pickles are version-sensitive (sklearn version must match at load time) and not safe to load from untrusted sources. For millions of groups avoid per-model MLflow runs, log aggregates only.

---

## Cheat sheet

| Area | Item | Detail |
|---|---|---|
| MLlib | API | Use `pyspark.ml` (DataFrame-based); `pyspark.mllib` is maintenance mode |
| MLlib | Defaults | `maxBins=32`, `maxDepth=5`, `LogisticRegression.maxIter=100`, `standardization=True`, `StandardScaler.withMean=False` |
| MLlib | `handleInvalid` | `error` (default), `skip`, `keep` for indexers/assembler |
| Tuning | Fits | CV: `folds x grid + 1`; TVS: `grid + 1`; `parallelism` default 1 |
| Tuning | Time series | Use `foldCol` or custom chronological split |
| Distributed DL | PyTorch | `TorchDistributor(num_processes, local_mode, use_gpu).run(fn, ...)` |
| Distributed DL | Horovod | `HorovodRunner(np=N).run(fn)` (legacy) |
| Distributed GBDT | XGBoost | `xgboost.spark.SparkXGBClassifier(num_workers=...)` |
| Barrier | API | `rdd.barrier().mapPartitions(...)`, `BarrierTaskContext.get().barrier()` |
| MLflow | Tracking | `mlflow.set_experiment`, `start_run`, `log_param(s)`, `log_metric(s)`, `log_artifact`, `autolog` |
| MLflow | Model | `mlflow.<flavor>.log_model(..., signature=, input_example=)`, `infer_signature` |
| MLflow | UC registry | `mlflow.set_registry_uri("databricks-uc")`, names `cat.schema.model` |
| MLflow | Aliases | `client.set_registered_model_alias(name, alias, version)`, URI `models:/name@alias` |
| MLflow | Search | `mlflow.search_runs(filter_string="metrics.x > 0.8")` |
| MLflow | Batch scoring | `mlflow.pyfunc.spark_udf(spark, model_uri, env_manager=...)` |
| Features | Client | `FeatureEngineeringClient` (`databricks-feature-engineering`) |
| Features | Table | `fe.create_table(name, primary_keys, timeseries_columns, df)`, `fe.write_table(mode="merge")` |
| Features | Training set | `FeatureLookup(table_name, feature_names, lookup_key, timestamp_lookup_key, lookback_window)` then `fe.create_training_set` |
| Features | Inference | `fe.log_model(... training_set=ts)`, `fe.score_batch(model_uri, df)` |
| AutoML | API | `databricks.automl.classify/regress/forecast(dataset, target_col, timeout_minutes, ...)` |
| Serving | Create | `w.serving_endpoints.create_and_wait(name, config=...)`, `scale_to_zero_enabled`, `workload_size` |
| Serving | Query | `POST /serving-endpoints/<name>/invocations` (`dataframe_split`/`dataframe_records`/`inputs`) |
| pandas API | Index | `compute.default_index_type`: `sequence` / `distributed-sequence` / `distributed` |
| pandas API | Diff frames | `compute.ops_on_diff_frames` (default False) |
| pandas API | Interop | `sdf.pandas_api()`, `psdf.to_spark()`, `psdf.to_pandas()` |
| Pandas UDF | Batch size | `spark.sql.execution.arrow.maxRecordsPerBatch` (10000) |
| Pandas UDF | Grouped train | `groupBy(k).applyInPandas(fn, schema)` |
| Pandas UDF | Memory | `spark.executor.memoryOverhead`, `spark.executor.pyspark.memory` |

---

## Quiz

**1.** Which is the correct way to avoid preprocessing leakage in MLlib?
A. Fit `StandardScaler` on all data, then split. B. Put preprocessing stages in a `Pipeline` and fit it on the training set only. C. Fit on test data. D. Use `handleInvalid="skip"`.

**2.** With `CrossValidator(numFolds=5)` and a grid of 8 combinations, how many model fits happen (including the final refit)?
A. 8 B. 13 C. 40 D. 41

**3.** In Unity Catalog, how do you mark the model version used in production?
A. Transition to the `Production` stage. B. Set an alias such as `champion`. C. Rename the model. D. Copy to DBFS.

**4.** What does a barrier stage guarantee?
A. Tasks run in order. B. All tasks are scheduled simultaneously, and a failure restarts the whole stage. C. Tasks run only on the driver. D. Tasks are speculatively executed.

**5.** A `FeatureLookup` with `timestamp_lookup_key` returns:
A. The latest feature value regardless of time. B. The latest feature value with `feature_ts <= label timestamp` (within any lookback window). C. A random historical value. D. The first ever value.

**6.** Which index type is Databricks' default for pandas API on Spark, avoiding single-partition bottlenecks?
A. `sequence` B. `distributed-sequence` C. `none` D. `local`

**7.** Best construct to train an independent sklearn model per store from a Spark DataFrame:
A. `pandas_udf` scalar B. `groupBy("store").applyInPandas(fn, schema)` C. `collect()` then loop D. `CrossValidator`

**8.** Why use the Iterator-of-batches `pandas_udf` form for model scoring?
A. It is required by Arrow. B. Model load happens once per task instead of once per batch. C. It disables Photon. D. It avoids serialisation.

**9.** Which statement about autologging is true?
A. It never creates runs on its own. B. It logs params, metrics and models for supported libraries and can create child runs for tuning. C. It only works for Spark. D. It deletes old runs.

**10.** A UC model registration fails with a missing-signature error. The fix is:
A. Register in the workspace registry. B. Log the model with a signature (`infer_signature`) and retry. C. Use a stage. D. Disable Unity Catalog.

<details markdown="1">
<summary>Answers</summary>

1. **B** - Pipeline fit on train learns parameters from training data only.
2. **D** - 5 x 8 = 40 fold fits plus 1 refit on full training data = 41.
3. **B** - UC uses aliases; stages are deprecated and not supported there.
4. **B** - Gang scheduling plus all-or-nothing retries; required for collective communication.
5. **B** - As-of join: latest value at or before the label time, bounded by the lookback.
6. **B** - `distributed-sequence` is distributed and consecutive; `sequence` uses a single partition.
7. **B** - `applyInPandas` gives each group's rows to one function call.
8. **B** - Amortises model loading across batches in a task.
9. **B** - Autolog records many artifacts and may create nested runs for CV/grid search.
10. **B** - UC requires input/output signatures on registered models.

</details>

---

## Scenario-based problems

### Scenario 1 — Offline AUC 0.93, production AUC 0.71 (Diagnosis)

**Symptoms:** A churn model built from a `customer_features` table (refreshed nightly, overwritten in place) scores AUC 0.93 on a random 80/20 split but 0.71 on live data one month later. The training set was created by joining labels (churn event in the next 30 days) to the *current* `customer_features` table. Data volume: 12M customers, monthly snapshots of labels.

<details markdown="1">
<summary>Solution</summary>

Diagnosis: label leakage through the join: features reflect the customer's state *now* (after churn: e.g., `days_since_last_login`, `plan = cancelled`) rather than at prediction time. Also, random split mixes the same customers across train/validation and ignores time.

Fix:
1. Keep feature history: make `customer_features` a time-series feature table (`PRIMARY KEY (customer_id, feature_ts TIMESERIES)`) written with `mode="merge"` per snapshot instead of overwriting.
2. Build the training set with `FeatureLookup(..., timestamp_lookup_key="prediction_ts")` so features are as of the prediction date.
3. Split chronologically (train on months 1-9, validate on 10, test on 11) and group by customer if the same customer appears in several snapshots.
4. Remove features unavailable at prediction time; review top feature importances for suspicious ones.
5. Add monitoring: compare offline vs. online feature distributions using inference tables and Lakehouse Monitoring.

Expected result: offline AUC drops to a realistic ~0.72-0.78 and aligns with production.
</details>

### Scenario 2 — Train 50,000 forecasting models nightly (Coding)

**Symptoms:** A retail forecaster trains one model per (store, sku) with a for loop on the driver (about 6 hours). The table `main.ml.sales_daily` has 900M rows, 50k series, series lengths vary 30 to 4,000 rows (one outlier of 40M rows from a data bug). Constraint: finish under 45 minutes on a 32-core cluster; store metrics in Delta. Starter:

```python
for (store, sku), pdf in spark.table("main.ml.sales_daily").toPandas().groupby(["store", "sku"]):
    m = fit(pdf)
    results.append(evaluate(m, pdf))
```

<details markdown="1">
<summary>Solution</summary>

Problems: `toPandas()` of 900M rows OOMs/serialises on the driver; training is sequential; outlier series.

```python
import pandas as pd, numpy as np
from pyspark.sql import functions as F

schema = "store string, sku string, n int, rmse double, status string"

def fit_series(pdf: pd.DataFrame) -> pd.DataFrame:
    from sklearn.linear_model import Ridge
    store, sku = pdf["store"].iloc[0], pdf["sku"].iloc[0]
    if len(pdf) < 60:
        return pd.DataFrame([(store, sku, len(pdf), np.nan, "too_short")], columns=["store","sku","n","rmse","status"])
    pdf = pdf.sort_values("ds")
    cut = int(len(pdf) * 0.85)
    feats = ["lag_7", "lag_28", "price", "promo", "dow"]
    m = Ridge(alpha=1.0).fit(pdf.iloc[:cut][feats], pdf.iloc[:cut]["y"])
    err = pdf.iloc[cut:]["y"] - m.predict(pdf.iloc[cut:][feats])
    return pd.DataFrame([(store, sku, len(pdf), float(np.sqrt((err ** 2).mean())), "ok")],
                        columns=["store","sku","n","rmse","status"])

src = spark.table("main.ml.sales_daily")
counts = src.groupBy("store", "sku").count()
# cap pathological series: keep the most recent 5000 rows per series
from pyspark.sql import Window
w = Window.partitionBy("store", "sku").orderBy(F.col("ds").desc())
bounded = src.withColumn("rn", F.row_number().over(w)).where("rn <= 5000").drop("rn")

res = (bounded.repartition(256, "store", "sku")
       .groupBy("store", "sku").applyInPandas(fit_series, schema))
res.write.mode("overwrite").saveAsTable("main.ml.series_metrics")
```

Reasoning: 50k groups across 256 partitions is ~200 groups per task; each group is small so total time ~ (50k x ~0.2 s)/32 cores = about 5 minutes plus shuffle. The window cap removes the 40M-row outlier (which would OOM one task); log it separately for data quality investigation (`counts.where("count > 100000")`). Use `n_jobs=1` in sklearn to avoid thread oversubscription. Persist the actual fitted models in a binary column or a volume if needed for scoring (see Worked Example C). Use `spark.sql.execution.arrow.maxRecordsPerBatch` defaults; raise executor memory overhead if Python workers die.
</details>

### Scenario 3 — Endpoint latency spikes after quiet periods (Operations)

**Symptoms:** A fraud scoring endpoint (Small workload size, scale-to-zero enabled) has p50 80 ms but the first requests after midnight lull take 70-100 s and time out in the payment gateway (3 s timeout). 99% of traffic occurs 07:00-22:00. SLA: p99 < 500 ms 24/7.

<details markdown="1">
<summary>Solution</summary>

Cold start after scale-to-zero. Because the SLA is 24/7, turn off `scale_to_zero_enabled` (accept minimum provisioned concurrency cost), and set workload size so min provisioned concurrency covers the night trickle. Additional steps: trim the model's dependencies and size to shorten any later replica startups during scale-out; add a gateway fallback (rule-based decision) on timeout; use traffic splitting for new versions to avoid cold-start of the new version in front of 100% traffic; monitor via inference tables and endpoint latency metrics with an alert (`p99 > 500 ms for 5 min`). If cost matters: keep two endpoints, a small always-on baseline and an autoscaling one, or schedule scale settings by time (job that updates the endpoint config) since traffic is predictable.
</details>

### Scenario 4 — CrossValidator takes 14 hours (Optimisation)

**Symptoms:** `CrossValidator(numFolds=5)` over a pipeline (StringIndexer x 12 columns, OneHotEncoder, VectorAssembler, RandomForestClassifier) with a 5x4x3 grid (60 combos) on 300M rows, 64-core cluster; `parallelism=1`. Spark UI shows many repeated scans of the Delta table. Constraint: < 2 hours, comparable accuracy.

<details markdown="1">
<summary>Solution</summary>

Cost: 5 x 60 = 300 fits + refit, each re-running preprocessing and re-reading data. Plan:

1. Fit preprocessing once on the training set (indexers, encoder, assembler), transform, and `cache()`/write the feature DataFrame (small leakage risk for indexers; acceptable since they aren't target-dependent; document it).
2. Tune only the estimator: `CrossValidator(estimator=rf, ...)` on the cached vector DataFrame, `parallelism=4`.
3. Reduce search cost: sample 10-20% of rows for the search (learning curve to confirm the ranking is stable), replace 5-fold with `TrainValidationSplit` (60 fits), use random search over 15-20 sampled `ParamMap`s, or successive halving (evaluate all on small data, keep top 25%).
4. Constrain expensive params (`maxDepth` > 12 and `numTrees` large) via a smaller grid.
5. Final fit of the best params on the full training data once.

Estimated: 20 candidate fits on a 15% sample with `parallelism=4` plus one full refit, hours down to well under 2 hours. Verify the chosen params with one full-data validation run. Consider SparkXGB or single-node XGBoost with Optuna if accuracy gain justifies.
</details>

### Scenario 5 — Promoting a model safely with registry aliases (Coding)

**Symptoms:** Your team currently updates the Production stage by hand; a bad model reached production last week. Requirement: automated pipeline in UC that registers a candidate, validates it against the champion on a holdout, and promotes only if non-inferior; rollback must take seconds. Starter:

```python
mv = mlflow.register_model(f"runs:/{run_id}/model", "main.ml.churn")
# TODO: validate, promote
```

<details markdown="1">
<summary>Solution</summary>

```python
import mlflow
from mlflow import MlflowClient
from sklearn.metrics import roc_auc_score

mlflow.set_registry_uri("databricks-uc")
client = MlflowClient()
NAME = "main.ml.churn"

mv = mlflow.register_model(f"runs:/{run_id}/model", NAME)
client.set_model_version_tag(NAME, mv.version, "validation_status", "pending")

holdout = spark.table("main.ml.churn_holdout").toPandas()
X, y = holdout.drop(columns=["churned"]), holdout["churned"]

def auc(uri):
    m = mlflow.pyfunc.load_model(uri)
    return roc_auc_score(y, m.predict(X))          # assumes predict returns scores; adapt if it returns labels

cand = auc(f"models:/{NAME}/{mv.version}")
try:
    champ_ver = client.get_model_version_by_alias(NAME, "champion").version
    champ = auc(f"models:/{NAME}/{champ_ver}")
except mlflow.exceptions.MlflowException:        # first deployment: no champion yet
    champ_ver, champ = None, float("-inf")

if cand >= champ - 0.002:
    client.set_model_version_tag(NAME, mv.version, "validation_status", "passed")
    if champ_ver:
        client.set_registered_model_alias(NAME, "previous_champion", champ_ver)   # rollback target
    client.set_registered_model_alias(NAME, "champion", mv.version)
else:
    client.set_model_version_tag(NAME, mv.version, "validation_status", "failed")
    raise RuntimeError(f"Candidate AUC {cand:.4f} worse than champion {champ:.4f}")
```

Rollback: `client.set_registered_model_alias(NAME, "champion", client.get_model_version_by_alias(NAME, "previous_champion").version)`: atomic and takes seconds, with no redeploy if consumers load `models:/main.ml.churn@champion` (for serving endpoints that pin versions, update the endpoint config to the new version in the same job). Run this as a Workflows task with a service principal that alone has permission to modify aliases; humans get read-only access to prod catalog models. Also add fairness and latency checks to the gate and log all comparisons as run metrics for audit.
</details>

---

## Catch training and serving skew

A feature lookup on the latest customer row can assign future information to old predictions. Rebuild the value as of the prediction time. For late updates, require that the feature was both effective and available by that time.

```python
history = [(1, 2, 10), (3, 8, 40), (6, 6, 20)]
def lookup(t):
    eligible = [r for r in history if max(r[:2]) <= t]
    return max(eligible, default=(None, None, None))[2]
print([lookup(t) for t in (1, 4, 7, 9)])
```

```text
[None, 10, 20, 20]
```

## Review questions

**1. Why is the value at time four still ten?**

The correction effective at three arrives at eight. Production could only see the older version.

**2. Why does forty never win here?**

A later effective value already exists when the correction arrives. Sorting by ingestion alone would regress the state.

**3. What must an experiment retain?**

Log feature definitions, source versions, cutoffs, model parameters and the evaluation split for a repeatable comparison.

## References

- Apache Spark MLlib guide: https://spark.apache.org/docs/latest/ml-guide.html
- Spark ML pipelines, tuning, features: https://spark.apache.org/docs/latest/ml-pipeline.html and https://spark.apache.org/docs/latest/ml-tuning.html
- Pandas API on Spark: https://spark.apache.org/docs/latest/api/python/user_guide/pandas_on_spark/index.html
- PySpark pandas UDFs guide: https://spark.apache.org/docs/latest/api/python/user_guide/sql/arrow_pandas.html
- MLflow documentation: https://mlflow.org/docs/latest/index.html
- Databricks documentation (machine learning, MLflow, Unity Catalog models, Feature Engineering, AutoML, Model Serving, distributed training): https://docs.databricks.com/
- XGBoost documentation (PySpark integration): https://xgboost.readthedocs.io/
- Horovod: https://horovod.readthedocs.io/
- PyTorch distributed documentation: https://pytorch.org/docs/stable/distributed.html
- Meng et al., "MLlib: Machine Learning in Apache Spark", Journal of Machine Learning Research 17(34), 2016.
- Zaharia et al., "Accelerating the Machine Learning Lifecycle with MLflow", IEEE Data Engineering Bulletin, 2018.
- Chen & Guestrin, "XGBoost: A Scalable Tree Boosting System", KDD 2016.
- Sergeev & Del Balso, "Horovod: fast and easy distributed deep learning in TensorFlow", 2018 (arXiv:1802.05799).
- Sculley et al., "Hidden Technical Debt in Machine Learning Systems", NeurIPS 2015.
- Chambers & Zaharia, *Spark: The Definitive Guide* (O'Reilly); Huyen, *Designing Machine Learning Systems* (O'Reilly); Géron, *Hands-On Machine Learning with Scikit-Learn, Keras and TensorFlow* (O'Reilly).
