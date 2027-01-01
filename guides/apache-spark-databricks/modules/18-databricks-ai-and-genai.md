# Module 18 — Databricks AI and Generative AI

> Verification note: Databricks AI product names, model catalogues, regions, quotas and pricing change frequently (Mosaic AI, Foundation Model APIs, Vector Search, Agent Framework, Agent Evaluation, `ai_query`, online feature serving, "Lakebase", etc.). This module teaches concepts and API shapes that have been stable, but **verify current model names, endpoint names, SQL/Python signatures, limits and pricing against https://docs.databricks.com/ before relying on them** (in an exam, in production, or in a cost model). Where a name is known to be in flux it is flagged.

## What you'll be able to do

- Position the Databricks AI stack (data + governance + training + serving + agents + evaluation) against SageMaker and Vertex AI, and explain what is genuinely different (UC governance of AI assets, data-local inference).
- Call hosted foundation models (pay-per-token and provisioned throughput), and use `ai_query` and task-specific AI functions for batch inference on millions of rows, with correct cost/throughput reasoning.
- Design and build RAG end-to-end: chunking, embeddings, Delta-sync Vector Search indexes, retrieval, grounding prompts, and evaluation.
- Build tool-calling agents with MLflow, log/trace/evaluate them (LLM-as-judge), register them in Unity Catalog and serve them.
- Reason about fine-tuning vs RAG vs prompting, GPU selection, responsible-AI controls (guardrails, bias, SHAP on Spark), and AI cost management.

## Prerequisites

- Module 08 (Databricks platform, Unity Catalog), Module 09 (Workflows), Module 12 (MLflow, Model Serving, Feature Store), Module 03 (SQL functions), Module 07 (streaming basics) helpful.
- Basic understanding of transformers, tokens, embeddings, and prompt/response patterns.

## Table of contents

1. [Databricks AI overview — Mosaic AI platform](#1-databricks-ai-overview--mosaic-ai-platform)
2. [Foundation Model APIs](#2-foundation-model-apis)
3. [Vector Search](#3-vector-search)
4. [Mosaic AI Model Serving](#4-mosaic-ai-model-serving)
5. [AI Playground](#5-ai-playground)
6. [LLM fine-tuning on Databricks](#6-llm-fine-tuning-on-databricks)
7. [RAG — end-to-end](#7-rag--end-to-end)
8. [AI Agent Framework](#8-ai-agent-framework)
9. [Agent Evaluation](#9-agent-evaluation)
10. [MLflow for LLMs](#10-mlflow-for-llms)
11. [Lakehouse AI pattern](#11-lakehouse-ai-pattern)
12. [Prompt engineering and templates — LangChain / LlamaIndex](#12-prompt-engineering-and-templates--langchain--llamaindex)
13. [Embedding models](#13-embedding-models)
14. [Batch inference at scale](#14-batch-inference-at-scale)
15. [ai_query() and built-in AI functions](#15-ai_query-and-built-in-ai-functions)
16. [Unity Catalog for AI](#16-unity-catalog-for-ai)
17. [Responsible AI](#17-responsible-ai--bias-monitoring-explainability)
18. [Cost management for AI workloads](#18-cost-management-for-ai-workloads)
19. [Deep-dive Q&A](#deep-dive-qa)
20. [Worked examples](#worked-examples)
21. [Cheat sheet](#cheat-sheet)
22. [Quiz](#quiz)
23. [Scenario-based problems](#scenario-based-problems)
24. [References](#references)

---

## Core concepts

### 1. Databricks AI overview — Mosaic AI platform

#### 1.1 What "Mosaic AI" is

"Mosaic AI" is the umbrella brand (after Databricks' 2023 acquisition of MosaicML) for AI/ML capabilities on the Data Intelligence Platform. It is not one product but a set of components that share Unity Catalog governance and the lakehouse data layer:

```
                         +------------------ Unity Catalog (governance, lineage, ACLs, audit) -------------------+
                         |                                                                                      |
 DATA            PREPARE/TRAIN                 SERVE                       BUILD APPS                    OBSERVE/EVALUATE
 Delta tables -> Spark / Feature Eng. ->  Model Serving endpoints  ->  Agent Framework (tools,   ->  MLflow Tracing, Agent Evaluation,
 Volumes (docs)   AutoML, GPU clusters,   (custom models, FMAPI       retrieval, chains)          Inference tables, Lakehouse Monitoring,
 Vector Search    Fine-tuning (FMT),      pay-per-token & PT,          AI Playground, Apps         AI Gateway (guardrails, rate limits,
 Feature tables   MLflow, AutoML          external model endpoints)    ai_query / AI Functions     usage tracking)
```

Capabilities by function (names indicative; verify current naming):

| Function | Component |
|---|---|
| Classical ML | MLlib, scikit-learn/XGBoost on clusters, AutoML, MLflow, Feature Engineering in UC |
| Foundation model access | Foundation Model APIs (pay-per-token, provisioned throughput), External models (proxy to OpenAI/Anthropic/etc. through Databricks endpoints) |
| Retrieval | Vector Search (managed ANN indexes synced to Delta tables) |
| Serving | Mosaic AI Model Serving (CPU/GPU, serverless, autoscale-to-zero, custom and foundation models) |
| Agents | Agent Framework (authoring + deploying agents; tool-calling with UC functions), Agent Evaluation, MLflow Tracing, Review App |
| Governance | UC registered models, functions, vector indexes, lineage, AI Gateway (permissions, rate limits, guardrails/PII filters, usage logging, fallbacks) |
| SQL/Batch | `ai_query` and task-specific AI Functions (`ai_classify`, `ai_extract`, `ai_summarize`, `ai_translate`, ...) in DBSQL/notebooks/workflows |
| Training | Mosaic AI training stack: LLM Foundry/Composer (open-source from MosaicML), Foundation Model Fine-tuning API, distributed training via TorchDistributor |
| Apps | Databricks Apps (host Streamlit/Gradio/Dash/FastAPI apps next to data) |

#### 1.2 Positioning vs SageMaker and Vertex AI

| Dimension | Databricks Mosaic AI | AWS SageMaker (+ Bedrock) | GCP Vertex AI |
|---|---|---|---|
| Center of gravity | The lakehouse: data engineering, SQL, governance and AI in one platform | Managed ML infra (training/hosting) tightly bound to AWS services; Bedrock for managed FMs | Managed ML + Model Garden + Gemini, tight BigQuery integration |
| Governance | One catalog (UC) for tables, features, models, vector indexes, functions, volumes; lineage across them | IAM + SageMaker Model Registry + Lake Formation/Glue (separate systems) | IAM + Vertex Model Registry + Dataplex/BigQuery policy tags |
| Data locality | Inference/training run next to Delta tables, `ai_query` in SQL | Data in S3/Redshift; integration via pipelines | BigQuery ML / Vertex pipelines |
| Multi-cloud | AWS, Azure, GCP with a consistent API surface (feature parity differs) | AWS only | GCP only |
| FM choice | Hosted open models (Llama, Mistral families, DBRX historically, embedding models), external models proxying closed models; custom models | Bedrock: multiple vendors (Anthropic, Meta, Amazon, etc.) | Gemini, Model Garden (Llama etc.) |
| Strength | Data+AI unification, Spark scale batch inference, governance | Mature MLOps primitives, broad infra control | Strong AutoML/BigQuery integration, TPU access |
| Typical weakness | Less raw-infra flexibility, feature availability varies by cloud/region | Data prep and governance live outside the ML service | Same, GCP-centric |

Interview framing: "Pick the platform where the data and governance already live; the differentiator for Databricks is that retrieval, features, evaluation data and models are all governed UC objects with lineage, and that batch LLM inference can be expressed as a SQL function over a Delta table."

#### 1.3 Architecture of a typical GenAI application on Databricks

```
 Source docs (PDF/HTML/wiki) -> Volume -> parse/chunk (Spark) -> Delta table (chunks, metadata, ACL tags)
                                                          |
                                                  Vector Search index (Delta Sync, managed embeddings)
                                                          |
 User --> App (Databricks Apps / web) --> Agent endpoint (Model Serving)
                                              |-- retriever tool --> Vector Search
                                              |-- UC function tools --> SQL/Python on tables (OBO or SP auth)
                                              |-- LLM (FMAPI / external model / provisioned throughput)
                                              '-- MLflow tracing -> inference table / experiment -> evaluation dataset
```

---

### 2. Foundation Model APIs

#### 2.1 Two consumption modes

| Mode | Billing | Latency/throughput | Use when |
|---|---|---|---|
| **Pay-per-token** | Per input/output token (DBU-denominated or $ per million tokens; check current pricing) | Shared multi-tenant capacity, rate limits (requests/tokens per minute), best effort | Prototyping, spiky/low volume, dev/test |
| **Provisioned throughput** | Per hour per "model unit" of reserved capacity (tokens/second guarantee), can scale to zero when idle in some configurations | Predictable latency, no noisy neighbour, supports fine-tuned and custom-served variants | Production, high or latency-sensitive traffic, fine-tuned models |

Which models are available as pay-per-token (Meta Llama family, Mistral/Mixtral, embedding models such as BGE and GTE, DBRX in earlier releases, and others) depends on region and changes quickly; some are retired on a published deprecation schedule. Always read the current "supported models" page and pin by endpoint name, with an upgrade plan.

#### 2.2 Endpoint API — OpenAI-compatible

Foundation Model endpoints are served through Model Serving and expose OpenAI-compatible chat/completions/embeddings schemas, so the OpenAI client works against the workspace URL.

```python
from openai import OpenAI
import os

client = OpenAI(
    api_key=os.environ["DATABRICKS_TOKEN"],                       # PAT or OAuth token
    base_url=f'{os.environ["DATABRICKS_HOST"]}/serving-endpoints',
)

resp = client.chat.completions.create(
    model="databricks-meta-llama-3-3-70b-instruct",               # endpoint name - VERIFY current names
    messages=[
        {"role": "system", "content": "You are a concise data engineering assistant."},
        {"role": "user", "content": "Explain Delta Lake deletion vectors in 3 bullets."},
    ],
    max_tokens=300,
    temperature=0.1,
)
print(resp.choices[0].message.content)
print(resp.usage)       # prompt_tokens, completion_tokens, total_tokens
```

Alternative inside a notebook with the MLflow deployments client (handles auth automatically):

```python
import mlflow.deployments

client = mlflow.deployments.get_deploy_client("databricks")
resp = client.predict(
    endpoint="databricks-meta-llama-3-3-70b-instruct",            # VERIFY
    inputs={"messages": [{"role": "user", "content": "Say hi in French"}],
            "max_tokens": 50, "temperature": 0.0},
)
print(resp["choices"][0]["message"]["content"])
```

REST shape (stable): `POST {host}/serving-endpoints/{name}/invocations` with the chat schema above (`messages`, `max_tokens`, `temperature`, `stop`, `n`, optionally `tools`/`tool_choice` and `response_format` for supported models).

#### 2.3 Structured output and tool calling

```python
resp = client.chat.completions.create(
    model="databricks-meta-llama-3-3-70b-instruct",               # VERIFY
    messages=[{"role": "user", "content": "Extract: 'Order 123 shipped to Berlin on 2026-02-01'"}],
    response_format={
        "type": "json_schema",
        "json_schema": {
            "name": "order",
            "schema": {"type": "object",
                       "properties": {"order_id": {"type": "integer"},
                                      "city": {"type": "string"},
                                      "date": {"type": "string"}},
                       "required": ["order_id", "city", "date"]},
            "strict": True,
        },
    },
)
```
Support for `json_schema`/`tools` is model-dependent; check each model's capability matrix. Even with schema-constrained decoding, validate outputs (Pydantic) and handle refusals/truncation (`finish_reason == "length"`).

#### 2.4 Operating considerations

| Concern | Detail |
|---|---|
| Rate limits | Pay-per-token endpoints enforce per-workspace QPM/TPM; clients must implement exponential backoff on HTTP 429/503 |
| Context window | Per-model; input + `max_tokens` must fit; chunk and truncate deliberately |
| Determinism | `temperature=0` reduces but doesn't guarantee identical outputs; pin `seed` where supported |
| Data privacy | FMAPI runs in Databricks-managed infrastructure ("Designated Services"); data residency and no-training-on-customer-data commitments are documented - verify for compliance regimes (HIPAA etc.) |
| Governance | AI Gateway on endpoints: permissions, rate limiting per user/endpoint, input/output guardrails (PII detection, safety filters, topic restrictions), usage tracking and payload logging to inference tables, traffic fallbacks |
| External models | Endpoints of type `external_model` proxy to third-party providers while Databricks manages credentials (secrets), ACLs and logging; useful for governance of closed models |
| Versioning | Model deprecations: use an alias/abstraction layer (config) rather than hard-coding endpoint names across code |

---

### 3. Vector Search

#### 3.1 Concepts

A Vector Search **endpoint** is the compute that hosts one or more **indexes**. An index stores embedding vectors plus metadata columns and supports approximate nearest neighbour (ANN) search; Databricks's implementation is a managed service (HNSW-style graph ANN under the hood; do not depend on the algorithm details), with:

- **Delta Sync Index**: automatically syncs from a Delta source table (requires Change Data Feed enabled on the source). Two embedding modes:
  - *Managed embeddings* - you point at a text column and an embedding model endpoint; Databricks computes embeddings on sync and for queries.
  - *Self-managed embeddings* - source table already has a vector column; you supply query vectors.
  Sync modes: **Triggered** (explicit sync via API/job) and **Continuous** (low-latency streaming sync).
- **Direct Vector Access Index**: you upsert/delete vectors via API; no Delta source. Use when you need programmatic control or the data doesn't live in Delta.
- Index types for search: ANN (default) and hybrid keyword + similarity search (BM25-style keyword combined with vector similarity via reciprocal rank fusion) - available as `query_type="HYBRID"`; verify current availability. Reranking options also exist in newer releases.
- Storage-optimised vs standard endpoint types exist in newer releases (trade-off: scale/cost vs latency) - verify.

```
Delta table (id PK, text, metadata..., CDF on)
        | sync (triggered/continuous)
        v
  [embed text -> vector]  (managed: calls embedding endpoint)
        v
  Vector index (HNSW) --- query(text or vector, filters, k) ---> top-k rows (+ score) 
        ^
   UC-governed object: catalog.schema.index_name
```

#### 3.2 Create an endpoint and a Delta Sync index

```python
from databricks.vector_search.client import VectorSearchClient

vsc = VectorSearchClient()      # uses notebook/CLI auth

vsc.create_endpoint(name="vs_endpoint_main", endpoint_type="STANDARD")   # idempotency: catch "already exists"

# Source table must have a primary key column and Change Data Feed enabled
spark.sql("""
CREATE TABLE IF NOT EXISTS main.rag.doc_chunks (
  chunk_id STRING NOT NULL,
  doc_id   STRING,
  title    STRING,
  text     STRING,
  department STRING,
  updated_at TIMESTAMP
) TBLPROPERTIES (delta.enableChangeDataFeed = true)
""")

index = vsc.create_delta_sync_index(
    endpoint_name="vs_endpoint_main",
    index_name="main.rag.doc_chunks_idx",
    source_table_name="main.rag.doc_chunks",
    pipeline_type="TRIGGERED",                      # or "CONTINUOUS"
    primary_key="chunk_id",
    embedding_source_column="text",
    embedding_model_endpoint_name="databricks-gte-large-en",    # VERIFY current embedding endpoint names
)
index.wait_until_ready()      # initial sync
```

Self-managed embeddings variant:

```python
index = vsc.create_delta_sync_index(
    endpoint_name="vs_endpoint_main",
    index_name="main.rag.doc_chunks_vec_idx",
    source_table_name="main.rag.doc_chunks_with_vectors",
    pipeline_type="TRIGGERED",
    primary_key="chunk_id",
    embedding_dimension=1024,
    embedding_vector_column="embedding",            # array<float> column
)
```

#### 3.3 Query

```python
idx = vsc.get_index("vs_endpoint_main", "main.rag.doc_chunks_idx")

res = idx.similarity_search(
    query_text="How do deletion vectors affect MERGE performance?",
    columns=["chunk_id", "doc_id", "title", "text"],
    filters={"department": "data-platform"},          # metadata filter (syntax varies by endpoint type; verify)
    num_results=5,
    # query_type="HYBRID",                            # keyword + vector, if supported
)
for row in res["result"]["data_array"]:
    print(row)         # [chunk_id, doc_id, title, text, score]
```

Trigger a sync after updating the source table (for TRIGGERED pipelines):

```python
idx.sync()
```

#### 3.4 Design and trade-offs

| Topic | Guidance |
|---|---|
| Chunk granularity | Index chunks (200-800 tokens with overlap), not documents; keep `doc_id`/`title`/`section` metadata to cite and to re-assemble context |
| Filtering and ACLs | Prefilter on metadata columns (department, tenant, language); for per-user entitlements either filter by group tags passed at query time or use separate indexes. UC governs *access to the index object*, not per-row entitlement inside it - design row-level security into the filters explicitly |
| Freshness | Continuous sync for near-real-time, triggered for batch; embedding cost applies to every changed row, so avoid rewriting unchanged rows (MERGE only real changes) |
| Dimensionality | Higher dims -> more memory/cost; many embedding models support truncation (Matryoshka-style) - verify per model |
| Recall vs latency | ANN is approximate; evaluate recall@k against exact search on a sample; hybrid search helps with identifiers/rare terms where pure dense retrieval fails |
| Capacity | Endpoints have limits on vectors per endpoint/index and QPS; storage-optimised endpoints target very large indexes - check limits docs |
| Deletes | Deleting source rows propagates through CDF; direct-access indexes need explicit `delete` calls |
| Scores | Similarity score scale depends on metric; do not hard-code absolute thresholds across embedding models |

#### 3.5 Failure modes

- Source table lacks CDF -> index creation fails or sync stalls.
- Primary key not unique -> overwritten vectors, wrong citations.
- Embedding model endpoint rate-limited (429) during initial sync of millions of chunks -> slow/failed sync; use provisioned throughput for the embedding endpoint for big backfills.
- Changing the embedding model requires a *new index* (vector spaces are incompatible); plan versioned index names (`..._v2`) and blue/green cutover.
- Query-time embedding model must equal index-time model (managed embeddings enforce this).

---

### 4. Mosaic AI Model Serving

#### 4.1 What it serves

A serving endpoint hosts one or more **served entities**:

| Served entity type | Examples |
|---|---|
| Custom model (MLflow pyfunc/flavors) from UC | sklearn/XGBoost, PyTorch/Transformers, LangChain/agent models |
| Foundation Model (pay-per-token or provisioned throughput) | Llama family, embedding models |
| External model | Proxy to OpenAI/Anthropic/Cohere/Google/Bedrock, with credentials stored as secrets |
| Feature/Function serving | Feature lookups, UC functions |

Endpoints are serverless (Databricks-managed compute), support autoscaling (including scale-to-zero on CPU/GPU workloads, with cold-start latency), traffic splitting between served entities (A/B, canary), and request/response logging to **inference tables** (Delta, UC) for monitoring and evaluation.

#### 4.2 Creating an endpoint (SDK)

```python
from databricks.sdk import WorkspaceClient
from databricks.sdk.service.serving import (
    EndpointCoreConfigInput, ServedEntityInput, AiGatewayConfig  # AiGatewayConfig availability varies by SDK version
)

w = WorkspaceClient()

w.serving_endpoints.create_and_wait(
    name="support-agent",
    config=EndpointCoreConfigInput(
        served_entities=[
            ServedEntityInput(
                entity_name="main.agents.support_agent",     # UC registered model
                entity_version="3",
                workload_size="Small",                        # concurrency tier: Small/Medium/Large
                scale_to_zero_enabled=True,
                environment_vars={"VS_INDEX": "main.rag.doc_chunks_idx"},
            )
        ],
    ),
)
```

Query it:

```python
resp = w.serving_endpoints.query(name="support-agent",
                                 messages=[{"role": "user", "content": "Reset my MFA?"}])
```

#### 4.3 Provisioned throughput and GPU serving

- **Provisioned throughput (PT)** for foundation or fine-tuned models: you provision in units of tokens-per-second bands ("model units"); price scales with the provisioned bands, not tokens. Min/max bands allow autoscaling between them. Used for latency SLAs and large throughput. Model must be a supported architecture (Llama/Mistral families etc.).
- **GPU serving** for custom models (Hugging Face pipelines, vLLM-style serving of custom LLMs): choose GPU workload types (e.g. `GPU_SMALL` / `GPU_MEDIUM` / `GPU_LARGE` tiers mapping to A10G/A100/H100-class GPUs, cloud-dependent - verify). Model size dictates GPU memory: weights in fp16 ~ 2 bytes/param (7B ~14 GB, 70B ~140 GB) plus KV cache; quantisation (int8/int4) shrinks this.
- Cold start for GPU scale-from-zero can be minutes (image + weights load): do not scale to zero for interactive production endpoints.

#### 4.4 Operational features

| Feature | Notes |
|---|---|
| Inference tables | Auto-capture requests/responses (+ latency, status, token counts) into a UC Delta table; basis for monitoring, evaluation datasets, fine-tuning data |
| Traffic split | `traffic_config` routes percentages to served entities; shadow/canary |
| AI Gateway | Rate limits (per user/endpoint), guardrails (PII, safety), usage tracking, fallbacks; verify GA/preview status |
| Authentication | PAT/OAuth to call; endpoint accesses data with its own identity (service principal / on-behalf-of-user for agents - verify) |
| Limits | Payload size, request timeout (long generations may need streaming), concurrency per workload size; use streaming (`stream=True`) for chat UX |
| Logs/metrics | Build logs, service logs, Prometheus/Datadog export of endpoint metrics (QPS, latency, errors, provisioned concurrency) |

#### 4.5 Custom pyfunc LLM wrapper (pattern)

```python
import mlflow
from mlflow.pyfunc import PythonModel

class SummariserModel(PythonModel):
    def load_context(self, context):
        import os
        from openai import OpenAI
        self.client = OpenAI(api_key=os.environ["DATABRICKS_TOKEN"],
                             base_url=os.environ["DATABRICKS_HOST"] + "/serving-endpoints")

    def predict(self, context, model_input, params=None):
        outs = []
        for text in model_input["text"]:
            r = self.client.chat.completions.create(
                model="databricks-meta-llama-3-3-70b-instruct",   # VERIFY
                messages=[{"role": "user", "content": f"Summarise in 2 sentences:\n{text}"}],
                max_tokens=150, temperature=0)
            outs.append(r.choices[0].message.content)
        return outs

mlflow.set_registry_uri("databricks-uc")
with mlflow.start_run():
    mlflow.pyfunc.log_model(
        "model", python_model=SummariserModel(),
        registered_model_name="main.ml.summariser",
        pip_requirements=["openai", "mlflow"],
        input_example={"text": ["hello world"]},
    )
```
(Credentials inside served containers come from environment variables backed by secrets, e.g. `"DATABRICKS_TOKEN": "{{secrets/scope/key}}"` in the served entity's `environment_vars`; agents using the Agent Framework get automatic auth passthrough via declared resources.)

---

### 5. AI Playground

AI Playground is a no-code chat UI in the workspace (Machine Learning / Playground) for:

- Chatting with any Model Serving chat endpoint (foundation, external, custom, agents).
- **Side-by-side comparison**: add multiple models, send the same prompt to all, compare outputs, latency and token counts.
- Tuning parameters (system prompt, temperature, max tokens, stop sequences).
- **Tool-calling prototyping**: attach UC functions / Vector Search indexes as tools to a tool-capable model and observe tool calls and traces.
- **Export**: generate notebook code for the configured agent (and log/register/deploy it) - a bridge from prototype to the Agent Framework.
- Save prompts/test cases and use them to bootstrap evaluation sets.

Practical use: model selection triage (quality/latency/cost on 10-20 representative prompts) before building a formal evaluation set; red-teaming prompts; demonstrating tool use to stakeholders. Do not use it as an evaluation methodology - three eyeballed prompts are not evidence. Playground interactions run as the user, subject to UC permissions and AI Gateway policies on the endpoints.

---

### 6. LLM fine-tuning on Databricks

#### 6.1 Decide: prompt, RAG, or fine-tune?

| Problem | Best lever |
|---|---|
| Model lacks *knowledge* (private/fresh facts) | RAG (retrieval); fine-tuning is poor at injecting facts reliably |
| Model lacks *behaviour/format/style* (domain JSON, tone, classification labels) | Fine-tuning (SFT) or few-shot prompting; fine-tune when prompts get long/expensive or accuracy plateaus |
| Latency/cost at scale with a narrow task | Fine-tune a smaller model (distillation-style) to replace a large prompted model |
| Need citations and updatability | RAG |
| Safety/preference alignment | Preference tuning (DPO/RLHF-style) - more complex |

Cost ladder: prompt engineering -> few-shot -> RAG -> LoRA SFT -> full fine-tune -> continued pretraining. Climb only as evaluation shows need.

#### 6.2 Methods

| Method | What changes | Memory | When |
|---|---|---|---|
| Full fine-tuning | All weights | Weights + gradients + optimizer states (Adam: ~16 bytes/param in mixed precision -> 7B ~ 112 GB+ before activations) | Maximum quality, ample GPUs |
| LoRA | Trains small low-rank adapter matrices (W + BA, rank r, e.g. 8-64) on attention/MLP projections; base frozen | Far lower; adapters are MBs | Default PEFT approach |
| QLoRA | LoRA on a 4-bit quantised frozen base (NF4) + paged optimisers | Fits 30-70B on a single large GPU | Memory-constrained |
| Continued pretraining | Next-token on domain corpus | Full | New domain vocabulary/knowledge at scale |
| Instruction tuning (SFT) | Prompt/response pairs | Any of above | Behaviour/format |
| Preference tuning (DPO etc.) | Chosen/rejected pairs | Any | Style/safety alignment |

#### 6.3 Foundation Model Fine-tuning (managed) API

Databricks offers a managed fine-tuning API (formerly "Mosaic AI Model Training" / Foundation Model Training): you supply a UC/Volume path to training data (JSONL with `prompt`/`response` or `messages` chat format), choose a supported base model, and it runs on managed GPU infrastructure, writing checkpoints to a UC volume and registering the resulting model to UC. API is `databricks.model_training` / `foundation_model.create` in earlier SDKs; the interface is evolving, so treat the following as shape-only:

```python
from databricks.model_training import foundation_model as fm     # VERIFY module/function names

run = fm.create(
    model="meta-llama/Meta-Llama-3.1-8B-Instruct",                # supported base model id - VERIFY
    train_data_path="main.ft.support_train",                      # UC table or volume path (JSONL/chat)
    eval_data_path="main.ft.support_eval",
    register_to="main.ft_models",                                 # UC catalog.schema
    task_type="CHAT_COMPLETION",                                  # or INSTRUCTION_FINETUNE / CONTINUED_PRETRAIN
    training_duration="3ep",
    learning_rate=1e-5,
)
print(run.name, run.status)
```

After training: the registered UC model can be deployed to a **provisioned throughput** endpoint; evaluate against the base model on a held-out set and with Agent Evaluation/MLflow `evaluate` before promotion.

#### 6.4 Self-managed LoRA/QLoRA on a GPU cluster (Hugging Face stack)

```python
# Runs on a GPU cluster (ML runtime). Libraries: transformers, peft, trl, bitsandbytes, accelerate.
import torch
from datasets import load_dataset
from transformers import AutoModelForCausalLM, AutoTokenizer, BitsAndBytesConfig
from peft import LoraConfig
from trl import SFTTrainer, SFTConfig

base = "meta-llama/Llama-3.1-8B-Instruct"                         # gated; requires HF token - VERIFY
bnb = BitsAndBytesConfig(load_in_4bit=True, bnb_4bit_quant_type="nf4",
                         bnb_4bit_compute_dtype=torch.bfloat16)
tok = AutoTokenizer.from_pretrained(base)
model = AutoModelForCausalLM.from_pretrained(base, quantization_config=bnb, device_map="auto")

peft_cfg = LoraConfig(r=16, lora_alpha=32, lora_dropout=0.05,
                      target_modules=["q_proj", "k_proj", "v_proj", "o_proj"],
                      task_type="CAUSAL_LM")

ds = load_dataset("json", data_files="/Volumes/main/ft/data/train.jsonl")["train"]

trainer = SFTTrainer(
    model=model, train_dataset=ds, peft_config=peft_cfg, processing_class=tok,
    args=SFTConfig(output_dir="/local_disk0/out", per_device_train_batch_size=4,
                   gradient_accumulation_steps=4, num_train_epochs=2, learning_rate=2e-4,
                   bf16=True, logging_steps=10, report_to="mlflow"),
)
trainer.train()
trainer.model.save_pretrained("/Volumes/main/ft/artifacts/support-lora")   # adapter only (MBs)
```
(TRL argument names change between versions - e.g. `tokenizer` vs `processing_class`; pin versions.) Multi-GPU/multi-node: `TorchDistributor` or `accelerate`/DeepSpeed/FSDP on a multi-node GPU cluster; log everything with MLflow autologging; merge adapters (`merge_and_unload`) before serving on PT, or serve base + adapter on a custom endpoint.

#### 6.5 Data preparation (where Spark earns its keep)

```python
from pyspark.sql import functions as F

pairs = (spark.table("main.support.resolved_tickets")
    .where("csat >= 4 AND length(resolution) BETWEEN 50 AND 2000")
    .withColumn("messages", F.array(
        F.struct(F.lit("system").alias("role"), F.lit("You are a support agent.").alias("content")),
        F.struct(F.lit("user").alias("role"), F.col("question").alias("content")),
        F.struct(F.lit("assistant").alias("role"), F.col("resolution").alias("content"))))
    .dropDuplicates(["question"])
    .select("messages"))

# Train/eval split by ticket id hash to avoid leakage of near-duplicates
split = pairs.withColumn("h", F.abs(F.hash("messages")) % 100)
split.where("h >= 10").drop("h").write.mode("overwrite").saveAsTable("main.ft.support_train")
split.where("h < 10").drop("h").write.mode("overwrite").saveAsTable("main.ft.support_eval")
```

Data quality dominates: de-duplicate, remove PII (or ensure authorisation), balance classes, keep format consistent, hold out a *time-split or entity-split* eval set. 500-5,000 high-quality examples often suffice for style/format tasks with LoRA; more for new capabilities.

#### 6.6 Pitfalls

- **Catastrophic forgetting**/capability regression: evaluate on general benchmarks and safety prompts too.
- **Overfitting** on small sets: monitor eval loss, early-stop, lower LR/epochs, use LoRA dropout.
- **Chat template mismatch**: training with a different template than serving produces degraded outputs - use the tokenizer's `apply_chat_template` consistently.
- **License/gating**: base model licence terms (e.g. Llama community licence) apply to derived models.
- **Cost**: GPU-hours scale with tokens x epochs x model size; estimate tokens first (see section 18).

---

### 7. RAG — end-to-end

#### 7.1 Pipeline

```
INGEST (offline)                                                      QUERY (online)
 docs -> parse -> clean -> chunk -> (metadata) -> Delta table         user question
        |                                                   |             |
        | PDFs: ai_parse_document / Unstructured / PyMuPDF  |        (optional) query rewrite / expansion
        v                                                   v             v
   chunk table (CDF on) ----> Vector Search index <---- embed(query) -> retrieve top-k (+filters, hybrid)
                                                                          |
                                                                  (optional) rerank, dedupe, MMR
                                                                          v
                                                          prompt = system + context(chunks, citations) + question
                                                                          v
                                                                         LLM -> answer + citations
                                                                          v
                                                       log trace (MLflow), feedback, evaluation
```

#### 7.2 Ingest and chunking with Spark

```python
from pyspark.sql import functions as F, types as T

raw = (spark.read.format("binaryFile")
       .option("pathGlobFilter", "*.pdf")
       .load("/Volumes/main/rag/docs/"))               # columns: path, modificationTime, length, content

@F.pandas_udf("array<string>")
def extract_and_chunk(content: "pd.Series") -> "pd.Series":
    import io, pandas as pd
    from pypdf import PdfReader
    from langchain_text_splitters import RecursiveCharacterTextSplitter
    splitter = RecursiveCharacterTextSplitter(chunk_size=1000, chunk_overlap=150)
    out = []
    for b in content:
        try:
            text = "\n".join(p.extract_text() or "" for p in PdfReader(io.BytesIO(b)).pages)
            out.append(splitter.split_text(text))
        except Exception:
            out.append([])
    return pd.Series(out)

chunks = (raw.select("path", "modificationTime", extract_and_chunk("content").alias("chunks"))
          .select("path", "modificationTime", F.posexplode("chunks").alias("chunk_no", "text"))
          .withColumn("doc_id", F.sha2("path", 256))
          .withColumn("chunk_id", F.concat_ws("-", "doc_id", F.col("chunk_no").cast("string")))
          .withColumn("updated_at", F.col("modificationTime")))

(chunks.select("chunk_id", "doc_id", F.col("path").alias("title"), "text", "updated_at")
       .write.mode("append").saveAsTable("main.rag.doc_chunks"))
```
Production notes: use MERGE keyed on `chunk_id` so unchanged chunks do not re-trigger embedding; Databricks also provides document-parsing AI functions (e.g. `ai_parse_document`, in newer releases - verify) for layout-aware parsing; for scanned PDFs use OCR; keep tables/headers in chunk metadata.

Chunking strategy table:

| Strategy | Pros | Cons |
|---|---|---|
| Fixed size + overlap (500-1000 chars/200-400 tokens) | Simple, predictable | Splits mid-thought |
| Recursive by separators (paragraph/sentence) | Respects structure | Variable size |
| Structure-aware (headings/sections, Markdown/HTML) | Better semantic units + metadata | Parser effort |
| Parent-child (retrieve small, return parent) | Precision + context | Extra storage and join |
| Semantic chunking (embedding similarity breaks) | Topic-coherent | Costly; gains inconsistent |

#### 7.3 Retrieval + generation

```python
from databricks.vector_search.client import VectorSearchClient
from openai import OpenAI
import os

vsc = VectorSearchClient()
idx = vsc.get_index("vs_endpoint_main", "main.rag.doc_chunks_idx")
llm = OpenAI(api_key=os.environ["DATABRICKS_TOKEN"],
             base_url=os.environ["DATABRICKS_HOST"] + "/serving-endpoints")

SYSTEM = ("Answer using ONLY the provided context. If the context does not contain the answer, "
          "say you don't know. Cite sources as [doc_id].")

def answer(question: str, k: int = 5) -> dict:
    hits = idx.similarity_search(query_text=question,
                                 columns=["chunk_id", "doc_id", "text"], num_results=k)
    rows = hits["result"]["data_array"]
    context = "\n\n".join(f"[{r[1]}] {r[2]}" for r in rows)
    r = llm.chat.completions.create(
        model="databricks-meta-llama-3-3-70b-instruct",           # VERIFY
        messages=[{"role": "system", "content": SYSTEM},
                  {"role": "user", "content": f"Context:\n{context}\n\nQuestion: {question}"}],
        temperature=0.0, max_tokens=500)
    return {"answer": r.choices[0].message.content, "sources": [r_[1] for r_ in rows]}
```

#### 7.4 Quality levers (in order of typical impact)

1. **Chunking and parsing quality** (garbage in -> garbage retrieved).
2. **Retrieval quality**: hybrid search, metadata filters, top-k tuning (retrieve 20, rerank to 5), query rewriting for conversational context (condense follow-up into standalone query).
3. **Prompt grounding**: explicit "only use context", citation format, refusal instruction.
4. **Context budget**: ordering ("lost in the middle" - place most relevant first/last), de-duplication.
5. **Model choice** and temperature.
6. **Evaluation loop** with a curated question set (section 9).

Failure taxonomy to debug: *retrieval miss* (right chunk not in top-k -> fix chunking/embeddings/hybrid), *context noise* (irrelevant chunks distract), *generation unfaithful* (answer not supported by context -> prompt/model/guardrails), *stale index*, *access-control leak* (retrieved a chunk the user shouldn't see).

#### 7.5 Security

Prompt injection via retrieved documents (indirect injection) is the main RAG-specific risk: treat retrieved text as untrusted data; never grant tools destructive capabilities based on retrieved instructions; apply least-privilege on tools; filter outputs. Enforce entitlements at retrieval via metadata filters tied to the authenticated user (not model-provided), and log which chunks were served.

---

### 8. AI Agent Framework

#### 8.1 What an agent is here

An agent = an LLM in a loop with **tools**: the model decides (via tool/function-calling) to call a tool, receives the result, and continues until it produces a final answer. Mosaic AI Agent Framework is the set of authoring, logging, deployment and monitoring conventions (not a new orchestration engine): you can author with plain Python, LangChain/LangGraph, LlamaIndex, OpenAI SDK, or custom code, then log with MLflow, register in UC, and `agents.deploy` to a Model Serving endpoint with a Review App and inference table.

```
 user msg -> [ LLM ] --tool_call(name,args)--> [ Tool executor ] --result--> [ LLM ] ... --> final answer
                        ^ tools: UC functions (SQL/Python), Vector Search retriever, MCP servers, custom Python, other agents
```

#### 8.2 Authoring interface — `ResponsesAgent` / `ChatAgent` (MLflow)

MLflow defines agent interfaces for Databricks serving. The current recommended interface has moved over time (`ChatModel` -> `ChatAgent` -> `ResponsesAgent`); verify which your MLflow version recommends. Shape using `ChatAgent`:

```python
# agent.py   (the "models from code" pattern: this file is logged, not a pickled object)
import json, uuid
from typing import Any, Generator, Optional
import mlflow
from mlflow.pyfunc import ChatAgent
from mlflow.types.agent import ChatAgentMessage, ChatAgentResponse, ChatContext
from databricks.sdk import WorkspaceClient
from openai import OpenAI

LLM_ENDPOINT = "databricks-meta-llama-3-3-70b-instruct"          # VERIFY

mlflow.openai.autolog()          # trace LLM calls automatically

class SupportAgent(ChatAgent):
    def __init__(self):
        self.w = WorkspaceClient()
        self.client = self.w.serving_endpoints.get_open_ai_client()
        self.tools = [{
            "type": "function",
            "function": {
                "name": "lookup_order",
                "description": "Get order status by order id",
                "parameters": {"type": "object",
                               "properties": {"order_id": {"type": "integer"}},
                               "required": ["order_id"]},
            },
        }]

    @mlflow.trace(span_type="TOOL")
    def lookup_order(self, order_id: int) -> dict:
        # In production call a UC function or SQL warehouse using the end user's/service identity
        df = spark.sql(f"SELECT status, eta FROM main.sales.orders WHERE order_id = {int(order_id)}")
        return df.first().asDict()

    @mlflow.trace(span_type="AGENT")
    def predict(self, messages: list[ChatAgentMessage], context: Optional[ChatContext] = None,
                custom_inputs: Optional[dict[str, Any]] = None) -> ChatAgentResponse:
        msgs = [{"role": m.role, "content": m.content} for m in messages]
        out: list[ChatAgentMessage] = []
        for _ in range(5):                                         # bound the loop
            r = self.client.chat.completions.create(model=LLM_ENDPOINT, messages=msgs,
                                                    tools=self.tools, temperature=0)
            m = r.choices[0].message
            if not m.tool_calls:
                out.append(ChatAgentMessage(role="assistant", content=m.content, id=str(uuid.uuid4())))
                break
            msgs.append(m.model_dump(exclude_none=True))
            for tc in m.tool_calls:
                result = self.lookup_order(**json.loads(tc.function.arguments))
                msgs.append({"role": "tool", "tool_call_id": tc.id, "content": json.dumps(result, default=str)})
        return ChatAgentResponse(messages=out)

mlflow.models.set_model(SupportAgent())
```

(Inside served containers there may be no global `spark`; real agents call UC functions or SQL warehouses through the SDK - the snippet is for shape. The `spark.sql` string interpolation is only safe because `order_id` is cast to int; never interpolate model-generated strings into SQL.)

#### 8.3 Tools as Unity Catalog functions

UC SQL/Python functions are governed, discoverable tools with ACLs and lineage:

```sql
CREATE OR REPLACE FUNCTION main.agents.order_status(order_id BIGINT)
RETURNS TABLE (status STRING, eta DATE)
COMMENT 'Returns shipping status and ETA for an order id. Use when the user asks where their order is.'
RETURN SELECT status, eta FROM main.sales.orders WHERE order_id = order_status.order_id;
```

```python
from databricks_langchain import UCFunctionToolkit      # package name evolves (formerly databricks-langchain / unitycatalog-ai) - VERIFY
tools = UCFunctionToolkit(function_names=["main.agents.order_status"]).tools
```

Tool quality principles: the `COMMENT` and parameter descriptions are the tool's prompt - write them for the LLM; keep tools narrow and idempotent where possible; validate arguments; return compact results (token budget); make writes require confirmation steps; set per-tool permissions with least privilege.

#### 8.4 Log, register, deploy

```python
import mlflow
from mlflow.models.resources import (DatabricksServingEndpoint, DatabricksVectorSearchIndex,
                                     DatabricksFunction)

mlflow.set_registry_uri("databricks-uc")

resources = [
    DatabricksServingEndpoint(endpoint_name="databricks-meta-llama-3-3-70b-instruct"),   # VERIFY
    DatabricksVectorSearchIndex(index_name="main.rag.doc_chunks_idx"),
    DatabricksFunction(function_name="main.agents.order_status"),
]

with mlflow.start_run():
    info = mlflow.pyfunc.log_model(
        name="agent",                                   # older MLflow: artifact_path="agent"
        python_model="agent.py",                        # models-from-code
        resources=resources,                            # enables automatic auth passthrough
        pip_requirements=["mlflow", "databricks-sdk", "openai"],
        input_example={"messages": [{"role": "user", "content": "Where is order 123?"}]},
    )

uc_model = mlflow.register_model(info.model_uri, "main.agents.support_agent")

from databricks import agents
agents.deploy("main.agents.support_agent", uc_model.version)    # creates endpoint, review app, inference table
```

What `agents.deploy` does (conceptually): creates a serving endpoint with the agent, configures **automatic authentication passthrough** for declared resources (short-lived credentials scoped to those resources), enables the Review App for stakeholder feedback, and enables inference tables / tracing capture. Declaring `resources` is mandatory for passthrough - forgetting a resource gives a permission error at serve time though the agent works in the notebook (which runs as you).

#### 8.5 Design patterns

| Pattern | Notes |
|---|---|
| Single agent + tools | Default; simplest to evaluate |
| Router / supervisor + specialist agents | Supervisor delegates; costs more tokens/latency; multi-agent frameworks (LangGraph) or Databricks "Agent Bricks" style supervisors (verify) |
| Retrieval-first (RAG as a tool) | Model decides when to retrieve; vs always-retrieve chain (cheaper, more predictable) |
| Human-in-the-loop | Pause before side-effecting tools; Review App for feedback |
| Guardrails | Input/output moderation via AI Gateway; schema validation; tool allow-lists; step and token budgets |

Failure modes: infinite tool loops (cap iterations), wrong tool selection (improve descriptions, fewer tools), argument hallucination (strict schemas), prompt injection through tool outputs, latency stacking (parallel tool calls), non-determinism (temperature 0, seeds) and cost blow-ups (token budgets per request).

---

### 9. Agent Evaluation

#### 9.1 What to measure

| Dimension | Question | Typical judge/metric |
|---|---|---|
| Correctness | Does the response match expected facts? | LLM judge vs `expected_response` / `expected_facts` |
| Groundedness / faithfulness | Is every claim supported by retrieved context? | LLM judge over (response, retrieved context) |
| Relevance | Does the answer address the question? | LLM judge |
| Retrieval relevance / context sufficiency | Are retrieved chunks relevant; do they contain what's needed? | Per-chunk judge; context sufficiency vs ground truth |
| Safety | Harmful/toxic content | Safety judge |
| Guideline adherence | Follows policy (tone, no medical advice) | Judge with custom guidelines |
| Latency, token cost, tool-call counts | Operational | Trace-derived |
| Retrieval recall@k / MRR / nDCG | If ground-truth documents are labelled | Programmatic |

#### 9.2 Evaluation dataset

```python
import pandas as pd

eval_df = pd.DataFrame([
    {
        "request": "Where is order 123?",
        "expected_facts": ["Order 123 shipped", "ETA is 2026-02-03"],
        # or "expected_response": "..." ; optionally "expected_retrieved_context": [{"doc_uri": "..."}]
    },
    {
        "request": "Can I get a refund after 45 days?",
        "expected_facts": ["Refunds are only available within 30 days"],
    },
])
```

Good evaluation sets: 50-300 representative questions curated from real traffic (inference tables, Review App feedback), including hard negatives (unanswerable questions: expected behaviour is refusal), multi-hop, ambiguous, adversarial/injection, and out-of-scope. Version them as UC tables. Subject-matter experts label expected facts (facts are easier to judge than whole-response equality).

#### 9.3 Running evaluation

```python
import mlflow

results = mlflow.evaluate(
    model="models:/main.agents.support_agent/3",          # or a callable; model URI form
    data=eval_df,
    model_type="databricks-agent",                        # enables built-in Databricks LLM judges
    # evaluator_config={"databricks-agent": {"metrics": ["correctness", "groundedness", "safety"]}},
)
print(results.metrics)                                    # aggregate pass rates
results.tables["eval_results"].head()                     # per-row judge ratings + rationales
```
(In newer MLflow releases, GenAI evaluation moved toward `mlflow.genai.evaluate` with scorers - e.g. `Correctness`, `RetrievalGroundedness`, `Safety`, custom `@scorer` functions. The concept - dataset + predict function + judges/scorers + traces - is stable; verify the API for your MLflow version.)

Custom judge example (concept, MLflow GenAI-style):

```python
import mlflow
from mlflow.genai.scorers import scorer

@scorer
def cites_source(outputs: str) -> bool:
    return "[" in outputs and "]" in outputs         # cheap programmatic check

# mlflow.genai.evaluate(data=dataset, predict_fn=agent_fn, scorers=[cites_source, ...])
```

#### 9.4 LLM-as-judge: validity and pitfalls

- **Judge bias**: position bias (prefers first answer in pairwise), verbosity bias, self-preference (judge favours outputs from its own model family), sycophancy to confident tone.
- **Calibration**: have humans label 50-100 examples; measure judge-human agreement (Cohen's kappa); refine judge prompts/guidelines until agreement is acceptable. Databricks built-in judges are tuned but still need spot-checking in your domain.
- **Reproducibility**: judge at temperature 0; pin judge model; store rationales.
- **Cost**: judges multiply tokens (one or more judge calls per row per metric).
- **Decompose**: prefer binary pass/fail on specific criteria over 1-10 scales.
- **Don't evaluate with the same model that you use to generate** for high-stakes comparisons.
- Combine with deterministic checks (schema validity, regex, citations present, tool-call correctness) - cheap and exact.

#### 9.5 Production monitoring loop

```
inference table (requests/responses/traces) -> sample -> run judges (scheduled job) -> metrics table -> dashboard/alerts
          |
          +-> user feedback (thumbs) + Review App labels -> new eval rows & fine-tuning data
Regression gate in CI: evaluate candidate agent on the golden set; block deploy if pass rate drops > threshold vs baseline.
```

---

### 10. MLflow for LLMs

#### 10.1 Components

| Capability | API |
|---|---|
| Tracing | `mlflow.<flavor>.autolog()` (openai, langchain, llama_index, anthropic, ...), `@mlflow.trace`, `mlflow.start_span`; spans capture inputs/outputs/latency/tokens, nested for chains/agents/tools |
| Model logging | `mlflow.pyfunc.log_model(python_model="file.py")` (models-from-code), `mlflow.langchain.log_model`, `mlflow.openai.log_model`, `mlflow.transformers.log_model` |
| Prompt Registry | Versioned prompt templates with aliases in UC (`mlflow.genai.register_prompt`, `load_prompt`) - verify API in your version |
| Evaluation | `mlflow.evaluate` (classic: `model_type="question-answering"`, `"text-summarization"`, built-in metrics such as toxicity, ROUGE, latency, `mlflow.metrics.genai.*` judges) and `mlflow.genai.evaluate` |
| Deployments | `mlflow.deployments` client for serving endpoints |
| Registry | UC models with aliases (`@champion`) |
| Experiment tracking | Params (model, temperature, chunk size), metrics (judge pass rate), artifacts (prompts, eval tables) |

#### 10.2 Tracing example

```python
import mlflow
mlflow.set_experiment("/Shared/rag-experiments")
mlflow.openai.autolog()

@mlflow.trace(name="rag_answer", span_type="CHAIN")
def rag_answer(question: str) -> str:
    with mlflow.start_span(name="retrieve", span_type="RETRIEVER") as span:
        span.set_inputs({"query": question})
        hits = idx.similarity_search(query_text=question, columns=["chunk_id", "text"], num_results=5)
        docs = [{"page_content": r[1], "metadata": {"doc_uri": r[0]}} for r in hits["result"]["data_array"]]
        span.set_outputs(docs)            # RETRIEVER spans with this shape unlock retrieval judges + UI
    ctx = "\n".join(d["page_content"] for d in docs)
    # LLM call auto-traced by mlflow.openai.autolog()
    return llm.chat.completions.create(model="databricks-meta-llama-3-3-70b-instruct",   # VERIFY
        messages=[{"role": "user", "content": f"{ctx}\n\nQ: {question}"}]).choices[0].message.content
```

A trace is a tree: root span (`rag_answer`) -> `retrieve` (RETRIEVER) -> LLM span (CHAT_MODEL) with token usage. Traces are stored with the experiment (and exported to inference tables for served agents) and can be searched (`mlflow.search_traces`) to build evaluation datasets from production.

#### 10.3 Logging runs for prompt/chunking experiments

```python
import mlflow
for chunk_size, k in [(500, 3), (1000, 5), (1500, 5)]:
    with mlflow.start_run(run_name=f"cs{chunk_size}_k{k}"):
        mlflow.log_params({"chunk_size": chunk_size, "top_k": k, "llm": "llama-3.3-70b", "temperature": 0})
        # build index variant, run evaluation
        res = mlflow.evaluate(model=build_agent(chunk_size, k), data=eval_df, model_type="databricks-agent")
        mlflow.log_metrics({f"eval/{n}": v for n, v in res.metrics.items() if isinstance(v, (int, float))})
```

#### 10.4 Prompt versioning pattern

```python
import mlflow
mlflow.set_registry_uri("databricks-uc")
mlflow.genai.register_prompt(                              # VERIFY availability/signature
    name="main.prompts.support_answer",
    template="Answer using only: {{context}}\nQuestion: {{question}}",
    commit_message="v1 baseline")
p = mlflow.genai.load_prompt("prompts:/main.prompts.support_answer@production")
text = p.format(context="...", question="...")
```
Why: decouples prompt changes from code deploys, gives lineage from trace -> prompt version, enables A/B and rollback.

---

### 11. Lakehouse AI pattern

#### 11.1 The idea

Unstructured (documents, tickets, call transcripts, images), semi-structured (JSON events) and structured (orders, customers) data sit in one governed platform, so one query or agent can combine them: LLM transforms *derive structure from unstructured data* into Delta tables (extraction, classification, embeddings), and agents *reason over structured data through governed tools*.

```
 Unstructured (Volumes)  --Spark + ai_parse/ai_extract/ai_classify--> structured columns / chunks / embeddings (Delta)
 Structured (Delta)  ------------------- features, joins, aggregates --------------------------^
                                          |                         |
                                          v                         v
                                  Vector Search               SQL/UC function tools
                                          \                         /
                                           '------ Agent / RAG ----'
                                                     |
                                      Apps / Dashboards / Genie spaces (NL-to-SQL)
```

#### 11.2 Patterns

| Pattern | Example |
|---|---|
| LLM-enriched ETL | Classify support tickets into 12 categories with `ai_classify` into silver; dashboard on category trends |
| Structured extraction | Extract invoice fields from PDFs into a typed table, validate against ERP master data with SQL joins |
| Text-to-SQL / Genie | Natural-language Q&A over governed tables with curated instructions, sample queries and certified metrics |
| Hybrid RAG + SQL agent | Agent answers "Why did order 123 slip, and is that normal for this carrier?": retrieves policy docs (vector search) and queries a carrier-SLA table (UC function) |
| Feedback loop | Agent outputs/feedback land in Delta -> evaluation set -> fine-tuning data -> new model version |
| Governance | Same ACLs/lineage/auditing for tables, indexes, models and agents; column masks apply when an agent queries through a UC function running as the user (OBO) |

#### 11.3 Example: LLM-enriched silver table

```sql
CREATE OR REPLACE TABLE main.silver.tickets_enriched AS
SELECT
  t.*,
  ai_classify(t.body, ARRAY('billing', 'outage', 'how-to', 'feature-request', 'other')) AS category,
  ai_analyze_sentiment(t.body)                                                         AS sentiment
FROM main.bronze.tickets t;
```

Considerations: LLM enrichment is non-deterministic and costly: materialise results (do not call `ai_*` in every dashboard query), version by prompt/model (`_model`, `_prompt_version` columns), re-run only for new/changed rows (CDF / MERGE), and sample-validate.

---

### 12. Prompt engineering and templates — LangChain / LlamaIndex

#### 12.1 Prompt structure that works

```
[SYSTEM]  role, scope, tone, hard constraints, refusal policy, output format
[CONTEXT] retrieved chunks / tool results, clearly delimited (treat as untrusted data)
[EXAMPLES] 2-5 few-shot input/output pairs (diverse, include a refusal example)
[USER]    the actual request
[FORMAT]  JSON schema or explicit template; ask for "answer" and "citations" separately
```

Techniques and when they pay off:

| Technique | Use | Caveat |
|---|---|---|
| Clear role + constraints | Always | Specific beats clever |
| Few-shot examples | Format/label tasks | Costs tokens on every call; fine-tune if prompts get long |
| Structured output (JSON schema) | Extraction | Validate; handle truncation |
| Chain-of-thought / "think step by step" | Reasoning tasks on non-reasoning models | Latency/cost; some models have built-in reasoning, where explicit CoT can hurt or is unnecessary; don't expose raw reasoning to users |
| Decomposition (multi-step prompts) | Complex tasks | Error compounding; each hop needs evaluation |
| Delimiters / XML-style tags around context | Reduce injection confusion | Not a security boundary |
| Self-consistency / n-best + vote | Accuracy-critical | Multiplies cost |
| Negative instructions ("don't...") | Rare | Prefer positive specification |

Prompt injection hygiene: keep system instructions out of user-controllable text; never concatenate untrusted content into the system role; constrain tool permissions; validate/escape outputs used downstream (SQL, shell, HTML).

#### 12.2 LangChain on Databricks

```python
from databricks_langchain import ChatDatabricks, DatabricksVectorSearch, DatabricksEmbeddings   # VERIFY package/class names
from langchain_core.prompts import ChatPromptTemplate
from langchain_core.output_parsers import StrOutputParser
from langchain_core.runnables import RunnablePassthrough

llm = ChatDatabricks(endpoint="databricks-meta-llama-3-3-70b-instruct", temperature=0)   # VERIFY endpoint
vs = DatabricksVectorSearch(endpoint="vs_endpoint_main", index_name="main.rag.doc_chunks_idx",
                            columns=["doc_id", "text"])
retriever = vs.as_retriever(search_kwargs={"k": 5})

prompt = ChatPromptTemplate.from_messages([
    ("system", "Answer only from the context. If unsure say you don't know.\n\nContext:\n{context}"),
    ("human", "{question}"),
])

def fmt(docs): return "\n\n".join(d.page_content for d in docs)

chain = ({"context": retriever | fmt, "question": RunnablePassthrough()}
         | prompt | llm | StrOutputParser())

print(chain.invoke("What is the refund window?"))
```

Log as an agent/model with `mlflow.langchain.log_model(chain, ...)` or the models-from-code pattern (preferred - avoids pickling closures), declaring `resources` for auth passthrough.

#### 12.3 LlamaIndex

```python
from llama_index.core import VectorStoreIndex, Settings
from llama_index.llms.databricks import Databricks                  # VERIFY
from llama_index.vector_stores.databricks import DatabricksVectorSearch   # VERIFY

Settings.llm = Databricks(model="databricks-meta-llama-3-3-70b-instruct",
                          api_key=token, api_base=host + "/serving-endpoints")
vs = DatabricksVectorSearch(index_name="main.rag.doc_chunks_idx", text_column="text",
                            columns=["doc_id"])
index = VectorStoreIndex.from_vector_store(vs)
engine = index.as_query_engine(similarity_top_k=5)
print(engine.query("What is the refund window?"))
```

Choose: LangChain/LangGraph for general chains and stateful agent graphs; LlamaIndex for document-centric ingestion/indexing/query engines. Both are optional; the OpenAI-compatible client plus plain Python is often sufficient, easier to trace and to evaluate. Keep third-party versions pinned (APIs churn weekly).

#### 12.4 Template hygiene

- Store prompts versioned (Prompt Registry, or Git + bundle variables), not inline strings scattered through code.
- Parameterise with explicit placeholders and unit-test formatting (missing variable -> error, not silent).
- Keep prompt + model + retrieval parameters together as a "release" evaluated as a unit.

---

### 13. Embedding models

#### 13.1 What to know

An embedding model maps text to a dense vector so that semantically similar texts are close under cosine/dot/L2 distance. Retrieval quality depends on: model quality (MTEB-style benchmarks - domain-test yourself), dimensionality, max input length (tokens beyond are truncated silently!), language coverage, and whether queries/documents use asymmetric prefixes (some models need `query:`/`passage:` or instruction prefixes).

| Model family | Notes | Where |
|---|---|---|
| BGE (BAAI) e.g. bge-large-en | Strong open English retrieval; 1024 dims typical; 512 token window | Hosted as Databricks FMAPI embedding endpoint (verify) or self-hosted |
| GTE (Alibaba) e.g. gte-large-en | Similar class, 1024 dims, 8192 context variants exist | Databricks hosted (`databricks-gte-large-en` at time of writing - verify) |
| E5 / multilingual-e5 | Needs `query:` / `passage:` prefixes | Self-host |
| sentence-transformers (all-MiniLM-L6-v2 etc.) | Small (384 dims), fast, CPU-friendly; lower quality | Pandas UDF / GPU batch |
| OpenAI text-embedding-3-small/large | 1536/3072 dims, dimension reduction param; external model endpoint | Via External Models proxy |
| Cohere / Voyage / others | Multilingual, rerank | External models |

#### 13.2 Computing embeddings at scale

**Option A - hosted endpoint via `ai_query` (simplest):**

```sql
SELECT chunk_id,
       ai_query('databricks-gte-large-en', text) AS embedding      -- VERIFY endpoint; returns ARRAY<FLOAT>
FROM main.rag.doc_chunks;
```

**Option B - self-hosted sentence-transformers via Pandas UDF on GPU/CPU cluster:**

```python
import pandas as pd
from pyspark.sql.functions import pandas_udf
from pyspark.sql.types import ArrayType, FloatType
from typing import Iterator

@pandas_udf(ArrayType(FloatType()))
def embed(batches: Iterator[pd.Series]) -> Iterator[pd.Series]:
    from sentence_transformers import SentenceTransformer     # loaded ONCE per Python worker
    model = SentenceTransformer("BAAI/bge-small-en-v1.5", device="cuda")   # "cpu" if no GPU
    for texts in batches:
        vecs = model.encode(texts.tolist(), batch_size=64, normalize_embeddings=True)
        yield pd.Series(list(vecs))

df = spark.table("main.rag.doc_chunks").repartition(64)       # parallelism ~ number of GPUs/cores
out = df.withColumn("embedding", embed("text"))
out.write.mode("overwrite").saveAsTable("main.rag.doc_chunks_with_vectors")
```

The Iterator-of-Series UDF form amortises model load across batches (loading per row would be catastrophic). On GPU clusters configure `spark.task.resource.gpu.amount` so tasks per GPU are sensible (e.g. 0.25 gives four tasks per GPU; ensure memory fits) - set cluster-level `spark.executor.resource.gpu.amount`/`spark.task.resource.gpu.amount`; on Databricks GPU runtimes, one task per GPU is a typical default.

#### 13.3 Practical guidance

- Normalise vectors (cosine = dot product on unit vectors) and use one metric consistently with the index.
- Embed *chunk text + title/section header* (contextualised chunks) to improve recall.
- Evaluate retrieval separately from generation: build (query -> relevant chunk ids) pairs; measure recall@k, MRR; compare embedding models and chunk sizes before choosing.
- Long inputs: chunk to fit the model's max tokens; truncation silently drops tail content.
- Re-embedding is a *migration*: new model => new index, re-embed everything, blue/green switch; store `embedding_model` and version in metadata.
- Cost: self-hosting small models on CPU is cheap for millions of chunks; hosted endpoints charge per token (embedding tokens are cheap relative to generation, but backfills of billions of tokens add up).

---

### 14. Batch inference at scale

#### 14.1 Why Spark for LLM batch inference

Online endpoints are built for latency; batch workloads (classify 200M rows, summarise 5M tickets, extract fields from 20M documents) need throughput, retries, checkpointing and cost control. Spark gives parallel read, partitioned execution, fault tolerance and sinks; the LLM is a remote service (endpoint) or a local model (GPU executors).

Three architectures:

| Approach | How | Best for | Limits |
|---|---|---|---|
| **`ai_query` / AI Functions** | SQL function calls a serving endpoint per row; platform handles batching, parallelism and retries | Most batch jobs; easy | Throughput bounded by endpoint capacity; use provisioned throughput for scale |
| **Pandas UDF calling an endpoint** | Custom concurrency/retry logic with thread pools per executor | Custom parsing, prompt logic, rate shaping | You own retry/backoff and idempotency |
| **Local model on GPU executors** | `mapInPandas`/Pandas UDF loading a Hugging Face / vLLM model per worker | Very high volume with open models, data residency, cost optimisation | GPU cluster ops, model loading, memory |

#### 14.2 Throughput and cost maths

```
rows = 20,000,000 tickets; avg prompt 400 input tokens (incl. instructions), 60 output tokens
Tokens = 20M x 460 = 9.2B tokens (8B input + 1.2B output)
Endpoint capacity: provisioned throughput of e.g. 5,000 output-token/s? (illustrative; read your PT band)
  Output-bound time = 1.2e9 / 5,000 = 240,000 s = 66 h  -> too slow on that band; 
  Choose a larger band (x6 -> 11 h) or shrink: shorter prompt, constrained outputs (labels not sentences), a smaller model, or prefix caching
Cost (pay-per-token) = input_tokens x $in + output_tokens x $out  (read current rates; output tokens are several times more expensive)
Cost (provisioned) = hours x band_price -> batch jobs prefer provisioned throughput sized to finish in the SLA window, then scale down
Always benchmark on 10k rows: measure tokens/row, p50/p95 latency, error rate, and extrapolate; record `usage`.
```

Levers: shorten system prompt (move constant instructions to a cached prefix where supported), cap `max_tokens`, request enumerated labels/short JSON, dedupe identical inputs before calling (`dropDuplicates` on text hash, then join back), filter rows that don't need LLM (rules first), downsize the model (fine-tuned 8B vs prompted 70B), and process only new/changed rows.

#### 14.3 Pattern: dedupe -> call -> join back -> persist

```python
from pyspark.sql import functions as F

src = spark.table("main.bronze.tickets").where("processed = false")

uniq = (src.select(F.sha2("body", 256).alias("h"), "body").dropDuplicates(["h"]))

scored = uniq.selectExpr(
    "h",
    """ai_query(
         'databricks-meta-llama-3-3-70b-instruct',
         concat('Classify the ticket into one of billing|outage|how-to|other. Reply with the label only.\\n\\n', body),
         failOnError => false
       ) AS resp""")                                   # VERIFY: named params (failOnError, modelParameters, responseFormat)

result = (src.withColumn("h", F.sha2("body", 256))
             .join(scored, "h", "left")
             .withColumn("label", F.col("resp.result"))
             .withColumn("error", F.col("resp.errorMessage")))

(result.write.mode("append").saveAsTable("main.silver.tickets_labeled"))
```

With `failOnError => false` the function returns a struct `(result, errorMessage)` instead of failing the whole query on a single bad row: essential for large batches. Persist errors, then re-run only failed rows (idempotent retry loop).

#### 14.4 Custom concurrency with a Pandas UDF

```python
import pandas as pd, time, random, os
from concurrent.futures import ThreadPoolExecutor
from pyspark.sql.functions import pandas_udf
from typing import Iterator

@pandas_udf("string")
def llm_label(texts: Iterator[pd.Series]) -> Iterator[pd.Series]:
    from openai import OpenAI
    client = OpenAI(api_key=os.environ["DATABRICKS_TOKEN"],            # set via cluster secret env var
                    base_url=os.environ["DATABRICKS_HOST"] + "/serving-endpoints")

    def call(t: str) -> str:
        for attempt in range(6):
            try:
                r = client.chat.completions.create(
                    model="databricks-meta-llama-3-3-70b-instruct",    # VERIFY
                    messages=[{"role": "user", "content": f"Label (billing|outage|how-to|other): {t[:4000]}"}],
                    max_tokens=5, temperature=0)
                return r.choices[0].message.content.strip()
            except Exception:
                time.sleep(min(30, 2 ** attempt + random.random()))     # exponential backoff + jitter
        return "ERROR"

    with ThreadPoolExecutor(max_workers=16) as pool:                   # concurrency per task; total = tasks x 16
        for batch in texts:
            yield pd.Series(list(pool.map(call, batch)))
```
Total concurrency = (concurrent tasks) x (threads per task); set it to match endpoint QPS/TPM limits, else you only generate 429s. Use `repartition(n)` to control parallelism and `spark.sql.execution.arrow.maxRecordsPerBatch` to bound batch size.

#### 14.5 Local GPU batch inference

For open models at very high volume: load the model once per worker (`mapInPandas` with a generator that loads the model before iterating), use a high-throughput engine (vLLM or Hugging Face with continuous batching) and size partitions to GPU count. Watch for: GPU OOM from large batch x sequence length, tokenizer parallelism warnings, driver-side `collect` of large outputs, and spot GPU preemption (checkpoint progress by writing partitions incrementally with a `row_id` key and skipping already-processed ids on retry).

#### 14.6 Operational checklist

- Idempotency key per row and write by MERGE/partition overwrite.
- Persist raw model output + parsed fields + `model`, `prompt_version`, `ts`.
- Validate outputs (allowed label set); route invalid to a retry/review queue.
- Rate-limit awareness (429s) and cost guardrails (max rows per run, budget alerts).
- Sample audits of 100-200 rows per run; track label distribution drift.
- PII: ensure endpoint/provider is approved for the data classification.

---

### 15. ai_query() and built-in AI functions

#### 15.1 Overview

AI Functions are SQL (and PySpark `expr`) functions that call hosted models from queries, notebooks, jobs and DLT pipelines. Two categories:

1. **Task-specific functions** (fixed prompt/model managed by Databricks; simplest, optimised for batch): examples include `ai_classify`, `ai_extract`, `ai_summarize`, `ai_translate`, `ai_analyze_sentiment`, `ai_mask`, `ai_fix_grammar`, `ai_gen`, `ai_similarity`, `ai_forecast` (table-valued, time series), and document parsing functions in newer releases. The list and exact signatures evolve - verify against the AI Functions docs page.
2. **General-purpose `ai_query`**: call any Model Serving endpoint (foundation model, external model, custom/fine-tuned model, even classic ML endpoints).

#### 15.2 `ai_query` signature (shape)

```sql
-- Basic
SELECT ai_query('databricks-meta-llama-3-3-70b-instruct',            -- VERIFY endpoint name
                'Summarise in one sentence: ' || body) AS summary
FROM main.bronze.tickets LIMIT 10;

-- With options (named parameters; availability depends on DBR/warehouse version)
SELECT ai_query(
         endpoint        => 'databricks-meta-llama-3-3-70b-instruct',
         request         => concat('Extract the product and issue as JSON: ', body),
         modelParameters => named_struct('max_tokens', 200, 'temperature', 0.0),
         responseFormat  => '{"type":"json_schema","json_schema":{"name":"t","schema":{"type":"object","properties":{"product":{"type":"string"},"issue":{"type":"string"}},"required":["product","issue"]},"strict":true}}',
         failOnError     => false
       ) AS r
FROM main.bronze.tickets;
```

Key points:

- Returns a STRING (or STRUCT `(result, errorMessage)` when `failOnError => false`; or a typed result when `returnType` is supplied for custom/non-chat endpoints - verify).
- Works for chat models (`request` is a prompt string or a `messages` array as a struct) and for custom endpoints (`request` is the model input; e.g. a struct of features for a classical model).
- Runs on DBSQL (serverless/pro warehouses) and on clusters with a sufficiently recent DBR; requires `CAN QUERY` permission on the endpoint.
- Parallelism: the engine batches/parallelises requests across the input rows; throughput is bounded by the endpoint. Run large `ai_query` jobs through a job (not an interactive warehouse query) and consider provisioned throughput endpoints for scale.
- Cost control: `LIMIT`/sampling during development; materialise results with `CREATE TABLE AS`; avoid in views that dashboards query repeatedly.

#### 15.3 Task-specific function examples

```sql
SELECT ai_classify('Payment failed twice', ARRAY('billing', 'outage', 'other'))      AS label,
       ai_extract('Ship to Jane Doe, 12 Main St, Paris', ARRAY('name', 'city'))        AS entities,    -- returns struct/JSON
       ai_summarize(long_text, 50)                                                     AS summary_50w,
       ai_translate('Hello, world', 'es')                                              AS es,
       ai_analyze_sentiment('I love this product')                                     AS sentiment,
       ai_mask('Call me at 415-555-0100', ARRAY('phone'))                              AS redacted,
       ai_similarity('invoice overdue', 'payment late')                                AS sim
FROM (SELECT 'x' AS long_text);
```
(Signature details - argument order, return types, supported languages and labels limits - differ across functions and releases; check the docs before production use.)

PySpark usage:

```python
from pyspark.sql import functions as F
df = (spark.table("main.bronze.tickets")
      .withColumn("category", F.expr("ai_classify(body, array('billing','outage','how-to','other'))")))
```

#### 15.4 Choosing between task-specific and `ai_query`

| Need | Use |
|---|---|
| Standard NLP task, fastest to ship, optimised batch | Task-specific function |
| Custom prompt/schema, specific model, structured JSON, custom or fine-tuned endpoint, classical ML endpoint | `ai_query` |
| Multi-step reasoning/tools | Agent endpoint (`ai_query` can call it, but prefer a batch pipeline with explicit steps and evaluation) |
| Very high volume with strict cost control | Provisioned throughput endpoint + `ai_query` in a job, or local GPU inference |

#### 15.5 Security and governance

- Permissions: users need `CAN QUERY` on endpoints; data sent to endpoint is governed by the endpoint's hosting (Databricks-hosted vs external provider).
- AI Gateway on the endpoint enforces guardrails and rate limits for `ai_query` traffic as well.
- Query history and `system.serving.*` / billing system tables attribute usage (verify system table names).
- Never put secrets or unnecessary PII in prompts; mask first (`ai_mask` or regex), then call.

---

### 16. Unity Catalog for AI

#### 16.1 AI assets as securables

| Asset | UC object | Notes |
|---|---|---|
| ML/LLM/agent models | Registered model (`catalog.schema.model`) with versions and aliases (`champion`) | `mlflow.set_registry_uri("databricks-uc")`; privileges: `EXECUTE`, `APPLY TAG`, `MANAGE`...; `CREATE MODEL` on schema |
| Tools for agents | Functions (`catalog.schema.fn`) | `EXECUTE` privilege; lineage from agent -> function -> tables |
| Vector indexes | Vector search index (UC object `catalog.schema.index`) | Governed like tables (`SELECT`); source table lineage |
| Embedding/feature tables | Delta tables with PK (feature tables) | Standard table ACLs, column masks |
| Training/eval datasets | Tables, volumes | Versioned via Delta time travel; lineage to models |
| Prompts | UC prompt registry entries | Versioned with aliases |
| Serving endpoints | Workspace-level objects with permissions (`CAN_QUERY`, `CAN_MANAGE`) - not (yet) UC securables | Governance via ACLs + AI Gateway |
| External model credentials | UC connections / secrets | Keep secrets out of code |

#### 16.2 Registering and governing a model

```python
import mlflow
mlflow.set_registry_uri("databricks-uc")

mlflow.register_model("runs:/<run_id>/model", "main.ml.fraud_scorer")
client = mlflow.MlflowClient()
client.set_registered_model_alias("main.ml.fraud_scorer", "champion", version=7)
```
```sql
GRANT EXECUTE ON MODEL main.ml.fraud_scorer TO `ml-serving-sp`;
GRANT USE CATALOG ON CATALOG main TO `ml-serving-sp`;
GRANT USE SCHEMA  ON SCHEMA main.ml TO `ml-serving-sp`;
```

#### 16.3 Lineage and audit for AI

UC lineage links: source table -> feature table / chunk table -> vector index -> model/agent version -> serving endpoint (and the reverse for impact analysis: "which models are affected if this column changes or is deleted for GDPR?"). Audit logs and system tables record who queried models/indexes/functions. Inference tables give request-level logs for post-hoc investigation.

#### 16.4 Governance patterns for GenAI

1. **Separate catalogs by environment** (dev/stg/prod) with promotion by copying model versions (`mlflow.copy_model_version`) or by alias.
2. **Access to knowledge**: put documents in tables with ACL tag columns; vector index filters derived from the *caller's identity* (agent obtains groups server-side).
3. **On-behalf-of-user execution** for tools so UC row filters/column masks apply to the end user (verify the current OBO authentication support for agents).
4. **Model/Agent promotion gates**: evaluation pass-rate threshold + safety evaluation + approval via tags (`APPLY TAG`) before assigning `champion`.
5. **Retention and right-to-erasure**: deleting a person's data requires re-sync of derived chunks/embeddings and possibly retraining or removing from fine-tuning sets - keep lineage from raw source to chunk to index.

---

### 17. Responsible AI — bias, monitoring, explainability

#### 17.1 Risk map

| Risk | Mitigation on Databricks |
|---|---|
| Hallucination / ungrounded output | RAG with citations, groundedness judges, refusal prompts, guardrails |
| Toxic/unsafe content | AI Gateway safety filters, safety judge in evaluation, content moderation endpoints |
| PII leakage (prompt, context, output) | Masking before inference (`ai_mask`, regex, Presidio), AI Gateway PII detection, UC column masks, inference-table access controls |
| Prompt injection / jailbreak | Treat retrieved/tool text as untrusted, least-privilege tools, output validation, red-team evaluation sets |
| Bias/unfairness | Slice evaluation by protected/proxy attributes, fairness metrics, dataset audits |
| Drift / degradation | Inference tables + Lakehouse Monitoring (data & model quality), judge-based online evaluation |
| Lack of explainability | SHAP/LIME for tabular models; retrieval citations and traces for LLMs |
| IP/licensing | Track base model licences and training data provenance via UC lineage and tags |

#### 17.2 Fairness metrics (tabular classification) on Spark

```python
from pyspark.sql import functions as F

preds = spark.table("main.ml.loan_predictions")        # columns: group, label, pred (0/1)

by_group = (preds.groupBy("group").agg(
    F.avg("pred").alias("selection_rate"),
    F.avg(F.when(F.col("label") == 1, F.col("pred"))).alias("tpr"),
    F.avg(F.when(F.col("label") == 0, F.col("pred"))).alias("fpr"),
    F.count("*").alias("n")))

ref = by_group.where("group = 'A'").first()
by_group.withColumn("demographic_parity_ratio", F.col("selection_rate") / F.lit(ref["selection_rate"])) \
        .withColumn("equal_opportunity_gap", F.col("tpr") - F.lit(ref["tpr"])).show()
# Rule of thumb: the "four-fifths rule" flags selection-rate ratios < 0.8 (a screening heuristic, not a legal standard everywhere).
```
Libraries: Fairlearn (`MetricFrame`), AIF360; run on a sampled pandas DataFrame or via grouped pandas UDFs.

#### 17.3 SHAP on Spark

SHAP is expensive (model evaluations x background data); distribute over rows with a pandas UDF and broadcast the model and a small background set.

```python
import pandas as pd, shap, mlflow
from pyspark.sql.functions import pandas_udf
from pyspark.sql.types import ArrayType, DoubleType
from typing import Iterator

model = mlflow.sklearn.load_model("models:/main.ml.loan_model@champion")
bg = spark.table("main.ml.loan_features").limit(200).toPandas()          # small background sample
FEATURES = list(bg.columns)

b_model = spark.sparkContext.broadcast(model)
b_bg = spark.sparkContext.broadcast(bg)

@pandas_udf(ArrayType(DoubleType()))
def shap_values(batches: Iterator[pd.DataFrame]) -> Iterator[pd.Series]:   # struct column -> DataFrame
    explainer = shap.TreeExplainer(b_model.value, b_bg.value)              # for tree models; KernelExplainer is far slower
    for pdf in batches:
        sv = explainer.shap_values(pdf[FEATURES])
        yield pd.Series([list(map(float, row)) for row in sv])

feats = spark.table("main.ml.loan_features_to_explain")
explained = feats.withColumn("shap", shap_values(F.struct(*[F.col(c) for c in FEATURES])))
```
Notes: `shap_values` output shape differs for multi-class models (list per class); `TreeExplainer` is fast for tree ensembles, `KernelExplainer` is model-agnostic but O(2^features) approximations - sample rows (not all) and use summarised background (kmeans). Store per-prediction attributions next to the prediction for audit (credit/regulatory "reason codes"). On Spark Connect/serverless, broadcast variables via `sparkContext` are unavailable - pass the model by loading it inside the UDF (cache at module scope).

#### 17.4 Monitoring GenAI in production

- Inference tables -> scheduled judge scoring (groundedness, safety, relevance) -> metrics table -> alert on pass-rate drop.
- Lakehouse Monitoring for tabular models: drift, data-quality and model-quality metrics tables + dashboards.
- Human feedback capture (thumbs, Review App), triage queue, and incident playbooks (disable tool, switch model, roll back alias).
- Documentation: model cards (intended use, limitations, evaluation results, data sources), approval records via UC tags/comments, and audit trails (lineage + audit logs).

#### 17.5 Regulatory touchpoints (conceptual)

EU AI Act risk tiers, GDPR automated-decision rights (explanations), sectoral rules (ECOA/FCRA adverse action reasons), and internal policies drive requirements for explainability, human oversight, logging and data minimisation. The platform provides *evidence* (lineage, audit, evaluation records); compliance is a process around it.

---

### 18. Cost management for AI workloads

#### 18.1 Pricing models

| Workload | Billing unit | Notes |
|---|---|---|
| Foundation Model API pay-per-token | Tokens in/out (DBU-equivalent or $/M tokens) | Output tokens priced higher; embeddings cheap per token |
| Provisioned throughput | DBU/hour per provisioned band (while the endpoint is up/scaled) | Cost independent of tokens; needs utilisation to be economic |
| Custom model serving (CPU/GPU) | DBU/hour by workload size/GPU type, per concurrency unit; scale-to-zero stops charges | Cold start trade-off |
| Vector Search | Endpoint DBU/hour (by endpoint type/size) + storage + embedding costs | Delete unused endpoints/indexes |
| AI Functions / `ai_query` | Underlying endpoint costs (tokens or provisioned) + warehouse/cluster compute | Task-specific functions have their own DBU rates - verify |
| Training/fine-tuning | GPU DBUs + cloud GPU instance cost (classic) or per-token/epoch pricing for managed fine-tuning | Experiments multiply |
| Agent Evaluation judges | Judge-model tokens | Scale with dataset size x metrics |
| External models | Provider's price directly (billed outside Databricks) + gateway usage | Track via AI Gateway usage tables |

Verify current rates on the pricing pages; this module deliberately has no dollar figures.

#### 18.2 Pay-per-token vs provisioned throughput break-even

```
Let T = tokens per hour (input weighted + output weighted by price), p = pay-per-token $ per token (blended),
    C = provisioned band cost per hour.
Provisioned cheaper iff  T x p > C  at your *sustained* utilisation, and the band can actually serve T.
Utilisation u = served_tokens / band_capacity. Effective $/token = C / (capacity x u). Low u (spiky traffic) kills the economics.
Rules of thumb: spiky/low volume -> pay-per-token; steady high volume or latency/SLA needs, or fine-tuned models -> provisioned;
                batch -> provision for the batch window then scale down/delete.
```

#### 18.3 GPU instance selection

Memory first: weights (params x bytes/param) + KV cache + activations/optimiser state.

| Model size | fp16 weights | Inference (8-bit/4-bit) | Typical GPU class |
|---|---|---|---|
| 1-3B | 2-6 GB | < 3 GB | T4/A10G (16-24 GB) |
| 7-8B | ~14-16 GB | 8 / 4-5 GB | A10G 24 GB, L4, A100 40 GB |
| 13B | ~26 GB | 14 / 8 GB | A100 40/80 GB, L40S |
| 30-34B | ~65 GB | 35 / 18 GB | A100/H100 80 GB (1-2) |
| 70B | ~140 GB | 70 / 38 GB | 2-4 x A100/H100 80 GB (tensor parallel) |

Training memory rule: full fine-tune with Adam in mixed precision ~ 16-20 bytes/param (7B -> ~112-140 GB: multi-GPU with FSDP/ZeRO); LoRA ~ 1.2-1.5x weights depending on batch/seq; QLoRA ~ 0.5-0.7 bytes/param for the base + activations.
Selection heuristics: inference is often memory-bandwidth-bound (H100/A100 > A10G for big models, but price/performance may favour smaller GPUs with quantisation); training is compute-bound (bf16 support: A100/H100/L4/A10G yes, T4 no -> fp16 only); multi-node training needs fast interconnect (NVLink/EFA/InfiniBand); spot/preemptible GPUs for fault-tolerant jobs with checkpointing; check cloud-specific quotas early (GPU quota requests take days).

#### 18.4 Cost controls

1. **Right-size the model**: route easy requests to small models, hard ones to large (router/cascade); distill to a fine-tuned small model for narrow tasks.
2. **Reduce tokens**: shorter prompts, cache static prefixes, trim retrieved context (k and chunk size), cap `max_tokens`, summarise conversation history.
3. **Avoid redundant calls**: dedupe, cache responses keyed by (prompt hash, model, params) in a Delta table or Redis; materialise batch results.
4. **Batch off-peak on provisioned capacity**; scale-to-zero dev endpoints; auto-delete unused Vector Search endpoints and indexes.
5. **Limit blast radius**: AI Gateway rate limits per user/team, budget policies and tags, alerts on `system.billing.usage` for AI SKUs.
6. **Evaluation frugality**: judge on a stratified sample for routine CI, full set for release gates; cheaper judge model for screening.
7. **Attribution**: tag endpoints (`team`, `app`, `env`); query usage with system tables; report cost per request/conversation/resolved ticket (unit economics).

```sql
-- Illustrative: AI-related spend over 30 days by product/SKU (verify column and SKU naming in system.billing.usage)
SELECT billing_origin_product, sku_name, SUM(usage_quantity) AS dbus
FROM system.billing.usage
WHERE usage_date >= date_sub(current_date(), 30)
  AND (billing_origin_product IN ('MODEL_SERVING', 'VECTOR_SEARCH', 'FOUNDATION_MODEL_TRAINING')
       OR sku_name LIKE '%SERVING%')
GROUP BY ALL ORDER BY dbus DESC;
```

---

## Deep-dive Q&A

**Q1 (Intermediate). RAG vs fine-tuning: how do you decide, and can you combine them?**

RAG injects *external knowledge at inference time*: fresh, citable, access-controlled, cheap to update (re-index), but adds retrieval latency and quality depends on chunking/retrieval. Fine-tuning changes *model behaviour* (style, format, domain terminology, task-specific accuracy, smaller-model distillation) and is poor at reliably memorising large fact sets; knowledge in weights is stale and non-attributable. Decision: missing facts -> RAG; missing behaviour -> fine-tune (after prompt/few-shot is exhausted); both when you need a small, cheap model that follows a strict format *and* uses fresh knowledge (e.g. fine-tuned 8B generator over a Vector Search retriever). Always establish a prompted-baseline evaluation first.

**Q2 (Intermediate). Explain pay-per-token vs provisioned throughput and when each is wrong.**

Pay-per-token: shared capacity, no commitment, rate limited, variable latency; wrong for sustained high QPS (cost and 429s) or strict SLA. Provisioned throughput: reserved tokens/s band, predictable latency, supports fine-tuned/custom models; wrong for spiky/low utilisation because you pay for idle capacity (unless it scales down). Break-even is utilisation-driven (see 18.2).

**Q3 (Advanced). A Delta Sync index returns stale results after you update the source table. Walk through the diagnosis.**

(1) Pipeline type: TRIGGERED needs `index.sync()` or a scheduled job; CONTINUOUS should lag seconds-minutes. (2) CDF: confirm `delta.enableChangeDataFeed = true` and that updates are not done by an operation that bypasses CDF (e.g. table recreation with `CREATE OR REPLACE` resets history; overwriting by `INSERT OVERWRITE` is captured, but dropping/recreating is not). (3) Sync status/errors (`index.describe()`), embedding endpoint rate-limited or failed. (4) Primary key changed/duplicated -> row collisions. (5) Filter columns not included in `columns`/the index. (6) Query-time caching in your app. Fix by correcting the pipeline; for table recreation, rebuild the index.

**Q4 (Intermediate). Why does hybrid search often beat pure vector search for enterprise docs?**

Dense embeddings capture semantics but blur exact tokens: part numbers, error codes, acronyms, names. Keyword (BM25-like) matches rare exact terms strongly. Hybrid merges both rankings (reciprocal rank fusion), improving recall on identifier-heavy queries; add a cross-encoder reranker on the top 20-50 for precision. Measure with recall@k on a labelled query set; expect gains mostly where queries contain rare tokens.

**Q5 (Advanced). Your RAG agent works in your notebook but fails in the serving endpoint with a permission error on Vector Search. Why?**

In the notebook it runs as you. In serving, it runs with the endpoint's identity and, unless the model was logged with `resources=[DatabricksVectorSearchIndex(...), DatabricksServingEndpoint(...), DatabricksFunction(...)]`, there are no auto-provisioned scoped credentials. Add all dependent resources at `log_model`, redeploy (new model version), and ensure the deploying principal has access to those resources. (Also check environment variables/secrets configured on the served entity.)

**Q6 (Intermediate). What does LLM-as-judge get wrong, and how do you make it trustworthy?**

Position/verbosity/self-preference biases, inconsistent scores at temperature > 0, vague rubrics, and drift when the judge model changes. Make it trustworthy: binary, criterion-specific rubrics; temperature 0; pinned judge; calibration against 50-100 human labels with agreement measured; spot-check disagreements; combine with deterministic assertions; keep a frozen golden set to compare versions; never use the generation model as the sole judge for release decisions.

**Q7 (Advanced). You must run an LLM classification over 200M rows in 24 hours. Design it.**

Estimate tokens (e.g. 300 in / 5 out per row -> 60B input, 1B output); check feasibility vs endpoint throughput. Reduce: dedupe (often 30-70% duplicates), rule-based pre-filtering, shorter prompt/labels-only output, smaller or fine-tuned model. Use provisioned throughput sized to finish in ~16 h (leave buffer), or local GPU inference with a small fine-tuned classifier (often better: a fine-tuned encoder/small LLM at thousands of rows/s per GPU). Spark job: partitions ~ 4x concurrency, `ai_query` with `failOnError=>false` or Pandas UDF with batching/backoff, write partitions incrementally with row ids, retry failures in a second pass, monitor 429 rate and throughput, cost guardrail and sample audits. Deliver label + model/prompt version for reproducibility.

**Q8 (Intermediate). What is the role of Unity Catalog in a GenAI application?**

Governs models, functions (tools), vector indexes, tables/volumes (knowledge, eval sets), with ACLs, lineage and audit; enables identity-aware tool execution, promotion via aliases, and impact analysis. It does not by itself enforce per-document entitlement inside a vector index; you implement that with filters tied to caller identity (or per-tenant indexes).

**Q9 (Advanced). Explain LoRA and why it saves memory. What are rank and alpha?**

Instead of updating W (d x k), learn a low-rank update dW = B A where B is d x r, A is r x k, r << min(d,k). Only A and B receive gradients/optimiser states: trainable parameters drop by orders of magnitude (e.g. 0.1-1% of the model), and optimiser memory (the dominant cost) shrinks accordingly; the base stays frozen (can be quantised in QLoRA). Output scaling is `alpha / r`. Higher r increases capacity (and memory); typical r = 8-64. At inference you can merge BA into W (zero overhead) or keep adapters swappable per task/tenant.

**Q10 (Intermediate). `temperature=0` but outputs still vary. Why?**

GPU floating-point non-associativity with batching, different kernels/hardware, server-side model updates, tokenisation/system prompt changes, and ties in greedy decoding. For reproducibility use seeds where supported, pin model versions, cache outputs, and test on distributions (pass rates), not exact strings.

**Q11 (Advanced). How would you stop prompt injection from a retrieved document from making an agent send data to an attacker?**

Defence in depth: (1) least-privilege tools (no generic HTTP/email tools; allow-listed destinations); (2) tool authorisation independent of model text (server-side checks on identity/params); (3) separate instruction and data channels, mark retrieved content as untrusted, avoid executing instructions found in it; (4) human confirmation for side-effecting/outbound actions; (5) output filters/guardrails and egress controls; (6) red-team evals with injection corpora in CI; (7) logging/traces for forensics. No prompt-only defence is sufficient.

**Q12 (Intermediate). Why is `ai_query` inside a dashboard view a bad idea?**

Each dashboard refresh re-invokes the model per row: cost, latency, non-determinism (numbers change between refreshes) and rate-limit risk. Materialise outputs into a table via a scheduled/incremental job and query the table.

**Q13 (Advanced). Your embedding backfill of 80M chunks is slow and the endpoint returns 429s. Options?**

Use a provisioned-throughput embedding endpoint (or self-host a small model on GPU/CPU executors with Pandas UDF iterator form), batch inputs per request (embedding endpoints accept arrays), cap concurrency to endpoint limits with backoff, process in partitions with checkpointed progress, and avoid re-embedding unchanged chunks (hash text; skip existing). For managed-embedding indexes, throttle initial sync by loading the source table in stages.

**Q14 (Intermediate). What is an inference table and how is it used in a GenAI lifecycle?**

A UC Delta table to which serving automatically logs request/response payloads, status, latency, token usage (and traces for agents). Uses: production monitoring (judge scoring on samples), debugging, building evaluation sets from real queries, collecting feedback, creating fine-tuning data (with PII/consent checks), and audit. Governance: restrict access, as it contains user prompts.

**Q15 (Advanced). How do you version and promote an agent safely?**

Log each change as a new UC model version with pinned dependencies and `resources`; run offline evaluation on a golden set (correctness, groundedness, safety, latency, cost) and compare to the champion; deploy candidate to a staging endpoint (or traffic split/shadow) and evaluate on live traffic samples; promote by moving alias `champion` through CI gate on thresholds; keep rollback by alias; version prompts and indexes with the model (index name in resources/config), and migrate embeddings via a new index blue/green.

**Q16 (Intermediate). Compare `ai_query` to calling the endpoint from a Pandas UDF.**

`ai_query`: declarative, platform-optimised batching/parallelism/retries, usable from SQL/BI, fewer moving parts, governed by endpoint permissions. UDF: full control (custom retry/backoff, concurrency shaping, pre/post-processing, multi-call workflows, non-standard auth) but you own correctness, idempotency and rate limiting. Start with `ai_query`; drop to UDF when you need control.

**Q17 (Advanced). SHAP on a 500M-row table is too slow. What do you do?**

Explain a stratified sample for global importance; compute local explanations only for rows that need reasons (declines/audits); use TreeExplainer/approximate algorithms for trees; reduce background data via k-means summaries; distribute with pandas UDFs and keep per-batch explainers; precompute and store attributions in the prediction table; for linear models use coefficients. Validate that sample-based importances are stable via bootstrap.

**Q18 (Intermediate). Why chunk size matters, and how do you choose it?**

Too small: chunks lose context, retrieval hits fragments, more vectors (cost). Too large: dilutes embedding semantics, wastes context window, hurts precision and cost per query. Choose by experiment: grid over chunk size (e.g. 300/600/1000 tokens) and overlap, evaluate retrieval recall@k and end-to-end correctness on a labelled set, and consider parent-child retrieval.

**Q19 (Advanced). A fine-tuned model performs worse on general questions after SFT. Cause and remedy?**

Catastrophic forgetting/overfitting to the narrow distribution (high LR, too many epochs, small dataset, full FT). Remedies: LoRA with lower rank/LR, fewer epochs, mixing in general instruction data (replay), early stopping on a mixed eval set, regularisation (dropout), and evaluating base vs tuned on general benchmarks before promotion. Also check the chat template and EOS handling.

**Q20 (Intermediate). How do you estimate GPU memory for serving a 13B model?**

Weights = 13B x 2 bytes = ~26 GB in fp16 (8-bit ~13 GB, 4-bit ~7 GB). Add KV cache: 2 x layers x kv_heads x head_dim x bytes x seq_len x batch (grows linearly with context and concurrency); plus ~10-20% activation/overhead. A 40 GB GPU holds fp16 weights with modest KV cache; for long contexts/high concurrency use 80 GB or quantise. Serving engines (vLLM) use paged attention to utilise memory efficiently.

---

## Worked examples

### Worked example 1 — Production RAG over internal runbooks (ingest -> index -> agent -> evaluate -> deploy)

Goal: answer on-call questions from 12,000 Markdown/PDF runbooks, with citations; docs change daily; users must only see runbooks for teams they belong to.

**Step 1 - ingest (job, daily)**

```python
from pyspark.sql import functions as F
from delta.tables import DeltaTable

raw = spark.read.format("binaryFile").option("recursiveFileLookup", "true") \
           .option("pathGlobFilter", "*.{md,pdf}").load("/Volumes/main/rag/runbooks/")
chunks = build_chunks(raw)        # as in section 7.2; adds doc_id, chunk_id, text, team, updated_at, content_hash
chunks = chunks.withColumn("content_hash", F.sha2("text", 256))

tgt = DeltaTable.forName(spark, "main.rag.runbook_chunks")
(tgt.alias("t").merge(chunks.alias("s"), "t.chunk_id = s.chunk_id")
    .whenMatchedUpdateAll(condition="t.content_hash <> s.content_hash")     # only changed text -> only those re-embedded
    .whenNotMatchedInsertAll()
    .whenNotMatchedBySourceDelete(condition="t.doc_id IN (SELECT DISTINCT doc_id FROM s_docs)")  # remove chunks of re-ingested docs that vanished
    .execute())
```
(The delete clause needs a staged `s_docs` temp view of re-processed docs; otherwise partial runs would delete valid chunks - scope deletes carefully.)

**Step 2 - index**: Delta Sync index, TRIGGERED, managed embeddings; job task after MERGE calls `index.sync()`. Under the hood: sync reads CDF since the last synced version, calls the embedding endpoint only for inserted/updated rows, upserts vectors, removes deleted rows.

**Step 3 - agent with per-user filter**

```python
def retrieve(question: str, user_teams: list[str]) -> list[dict]:
    res = idx.similarity_search(
        query_text=question, columns=["chunk_id", "doc_id", "title", "text"],
        filters={"team": user_teams},             # list = IN semantics on supported index types (verify syntax)
        num_results=8, query_type="HYBRID")
    return [dict(zip(["chunk_id", "doc_id", "title", "text", "score"], r))
            for r in res["result"]["data_array"]]
```
The `user_teams` list comes from the authenticated caller (server-side lookup, e.g. SCIM group membership), never from the model or the request body.

**Step 4 - evaluate** against 150 SME-labelled questions: metrics: retrieval recall@5 (labelled doc ids), correctness, groundedness, refusal accuracy on 20 unanswerable questions. Baseline (k=5 dense) vs candidate (hybrid + rerank + parent-child) recorded in MLflow runs. Promote only if correctness +5 points with no safety regression.

**Step 5 - deploy** with `agents.deploy`, inference table on, Review App for SMEs; weekly job scores a 5% sample with judges and writes a metrics table; alert on groundedness < 0.9.

What to explain under the hood: CDF-driven incremental embedding (cost proportional to change, not corpus), filter pushdown in ANN search (pre-filter vs post-filter affects recall when filters are very selective), identity-bound filters for entitlement, and traces linking each answer to the chunk ids served (audit).

### Worked example 2 — Batch LLM enrichment of 50M support tickets with cost control

Requirements: add `category`, `severity`, `product` to 50M tickets (existing) and ~400k new tickets/day; budget cap; deterministic reruns.

```python
from pyspark.sql import functions as F

PROMPT_VERSION = "v3"
MODEL = "databricks-meta-llama-3-3-70b-instruct"          # VERIFY; consider a smaller model after evaluation

schema = ('{"type":"json_schema","json_schema":{"name":"t","strict":true,"schema":{"type":"object",'
          '"properties":{"category":{"type":"string","enum":["billing","outage","how-to","feature","other"]},'
          '"severity":{"type":"string","enum":["low","medium","high"]},'
          '"product":{"type":"string"}},"required":["category","severity","product"]}}}')

todo = (spark.table("main.bronze.tickets").alias("t")
        .join(spark.table("main.silver.ticket_enrichment").where(f"prompt_version = '{PROMPT_VERSION}'").alias("e"),
              F.col("t.ticket_id") == F.col("e.ticket_id"), "left_anti")       # only unprocessed under this prompt version
        .withColumn("h", F.sha2(F.col("body"), 256)))

uniq = todo.dropDuplicates(["h"]).select("h", "body")
uniq.createOrReplaceTempView("uniq")

scored = spark.sql(f"""
  SELECT h,
         ai_query('{MODEL}',
                  concat('Classify this support ticket. Be concise.\\n\\n', substring(body, 1, 3000)),
                  responseFormat => '{schema}',
                  failOnError => false) AS r
  FROM uniq""")
scored.cache()

ok = scored.where("r.errorMessage IS NULL").select("h", F.from_json("r.result", "category string, severity string, product string").alias("j"))
bad = scored.where("r.errorMessage IS NOT NULL").select("h", "r.errorMessage")

out = (todo.join(ok, "h").select("ticket_id", "j.*",
          F.lit(PROMPT_VERSION).alias("prompt_version"), F.lit(MODEL).alias("model"), F.current_timestamp().alias("ts")))
out.write.mode("append").saveAsTable("main.silver.ticket_enrichment")
bad.write.mode("overwrite").saveAsTable("main.silver.ticket_enrichment_errors")      # next run retries only unprocessed rows
```

Cost model (evaluate on 10k sample first): tokens/row = prompt 350 + output 25; after deduplication (about 35% duplicates in this domain) 32.5M calls x 375 tokens = 12.2B tokens. Compare: (a) pay-per-token large model; (b) provisioned 70B for a 20-hour window; (c) fine-tune an 8B on 8k labelled outputs from the big model (distillation) and serve on a small PT/GPU endpoint - typically the cheapest for daily volume. The job is restartable because the `left_anti` against the enrichment table means a rerun only processes missing rows; `prompt_version` allows controlled re-enrichment when the prompt changes. Under the hood: Spark runs the query in tasks over `uniq` partitions; each task issues batched requests to the serving endpoint; with `failOnError => false` failures surface as `errorMessage` instead of failing the task; scaling concurrency beyond the endpoint's provisioned band just produces 429-driven retries.

### Worked example 3 — Evaluation-gated agent promotion in CI

Pipeline (GitHub Actions + Databricks Asset Bundle):

1. PR modifies agent code/prompt/tools -> CI deploys bundle to `dev` and runs a job:

```python
import mlflow, sys
from mlflow.tracking import MlflowClient

mlflow.set_registry_uri("databricks-uc")
NAME = "main.agents.support_agent"
cand_uri = f"models:/{NAME}/{sys.argv[1]}"          # candidate version
base_uri = f"models:/{NAME}@champion"

eval_df = spark.table("main.agents.golden_set").toPandas()
cand = mlflow.evaluate(model=cand_uri, data=eval_df, model_type="databricks-agent")
base = mlflow.evaluate(model=base_uri, data=eval_df, model_type="databricks-agent")

def rate(res, key): return res.metrics.get(key)
gates = {
    "response/llm_judged/correctness/rating/percentage": 0.0,    # metric keys differ by version - inspect res.metrics and map
}
c, b = cand.metrics, base.metrics
# Example gate (pseudo-keys): correctness not worse than champion by >2 pts; safety >= 0.99; p95 latency <= 1.2x
assert_ok = (c["correctness"] >= b["correctness"] - 0.02) and (c["safety"] >= 0.99)
if not assert_ok:
    raise SystemExit("Gate failed: candidate regresses vs champion")
MlflowClient().set_registered_model_alias(NAME, "challenger", int(sys.argv[1]))
```
(Treat the metric key names as placeholders: inspect `res.metrics` for your version and map them explicitly.)

2. A staging deployment runs a shadow/canary (10% traffic via traffic split) for 24 hours; a scheduled judge job compares groundedness and thumbs-down rate between served entities from the inference table.
3. A human approver (GitHub environment protection) moves alias `champion` to the candidate; rollback is re-pointing the alias and redeploying.

Under the hood: model versions are immutable UC objects; aliases are mutable pointers (so serving endpoints should reference versions explicitly in config or be updated by a deploy job - an alias alone does not hot-swap a running endpoint); evaluation traces are stored with the run so a failing example can be opened with its retrieval and tool spans.

---

## Cheat sheet

| Area | Item | Notes |
|---|---|---|
| FMAPI endpoint call | `POST {host}/serving-endpoints/{name}/invocations` or OpenAI client with `base_url={host}/serving-endpoints` | OpenAI-compatible chat/embeddings schema |
| MLflow client | `mlflow.deployments.get_deploy_client("databricks").predict(endpoint=..., inputs=...)` | Handles auth in notebooks |
| Modes | Pay-per-token vs provisioned throughput | PT for steady/SLA/fine-tuned; token billing for spiky |
| Vector Search | `VectorSearchClient().create_endpoint`, `create_delta_sync_index`, `get_index().similarity_search`, `.sync()` | Source needs PK + CDF; changing embedding model => new index |
| Index types | Delta Sync (managed / self-managed embeddings), Direct Vector Access | Triggered vs Continuous pipelines |
| Search options | `num_results`, `filters`, `query_type` (ANN/HYBRID) | Verify syntax per endpoint type |
| Agent logging | `mlflow.pyfunc.log_model(python_model="agent.py", resources=[...])` | Resources enable auth passthrough |
| Agent deploy | `databricks.agents.deploy(uc_model, version)` | Creates endpoint, Review App, inference table |
| Tools | UC functions (`CREATE FUNCTION ... COMMENT`) | Comments are the tool prompt |
| Evaluation | `mlflow.evaluate(..., model_type="databricks-agent")` / `mlflow.genai.evaluate` | Judges: correctness, groundedness, relevance, safety, guidelines |
| Tracing | `mlflow.<flavor>.autolog()`, `@mlflow.trace`, `mlflow.start_span` | Span types: CHAIN, AGENT, TOOL, RETRIEVER, LLM |
| AI Functions | `ai_query`, `ai_classify`, `ai_extract`, `ai_summarize`, `ai_translate`, `ai_analyze_sentiment`, `ai_mask`, `ai_similarity`, `ai_fix_grammar`, `ai_gen`, `ai_forecast` | `failOnError => false` for batch resilience |
| Fine-tuning | Managed FM fine-tuning API; or HF `peft` + `trl` on GPU cluster | LoRA r=8-64; QLoRA 4-bit NF4 |
| Registry | `mlflow.set_registry_uri("databricks-uc")`; aliases (`champion`) | Privileges: `EXECUTE` on models/functions |
| Memory rules | fp16 = 2 B/param; full FT Adam ~16 B/param | KV cache grows with context x batch |
| Cost levers | dedupe, shorter prompts, smaller models, cache, scale-to-zero, rate limits, tags | `system.billing.usage` for attribution |
| Fairness | Selection-rate ratio (four-fifths heuristic), TPR/FPR gaps | Fairlearn / AIF360 |
| Explainability | SHAP TreeExplainer via pandas UDF; citations/traces for LLMs | Sample rows; summarise background |

---

## Quiz

**1.** A Delta Sync Vector Search index requires the source table to have:
A. A partition column  B. Change Data Feed enabled and a primary key  C. Liquid clustering  D. A column named `embedding`

**2.** You change the embedding model for an existing corpus. What must you do?
A. Nothing; vectors are compatible  B. Create a new index and re-embed  C. Lower the temperature  D. Increase `num_results`

**3.** Which is the best fit for provisioned throughput?
A. A weekend prototype  B. A steady, latency-sensitive production workload or a fine-tuned model  C. One-off 100 requests  D. Playground chats

**4.** In `ai_query`, what does `failOnError => false` achieve?
A. Skips authentication  B. Returns a struct with result/errorMessage instead of failing the whole query on a bad row  C. Disables retries  D. Makes output deterministic

**5.** An agent works in a notebook but gets permission denied when served. Most likely cause:
A. Temperature too high  B. Dependent resources not declared at logging, so no auth passthrough  C. Too many tokens  D. Index too large

**6.** LoRA reduces training memory mainly because:
A. It uses smaller batch sizes automatically  B. Only low-rank adapter parameters need gradients and optimiser state  C. It quantises activations to 1 bit  D. It removes attention layers

**7.** Which problem is RAG best suited to solve?
A. Changing the tone of replies  B. Giving the model access to fresh private facts with citations  C. Reducing GPU memory  D. Teaching a new tokenizer

**8.** Which is a known LLM-as-judge bias?
A. Judges always give zero scores  B. Self-preference and verbosity bias  C. Judges ignore context  D. Judges need GPUs

**9.** Why prefer the Iterator-of-Series Pandas UDF form for local embedding models?
A. It's required by Arrow  B. The model is loaded once per worker and reused across batches  C. It disables GPUs  D. It sorts rows

**10.** Which control does NOT mitigate indirect prompt injection from retrieved documents?
A. Least-privilege tools  B. Human confirmation for side-effecting actions  C. Increasing `max_tokens`  D. Egress allow-lists

<details markdown="1">
<summary>Answers</summary>

1. B - CDF drives incremental sync and a PK identifies vectors.
2. B - vector spaces differ; blue/green a new index.
3. B - reserved capacity pays off with sustained load/SLA and supports fine-tuned models.
4. B - row-level errors are returned rather than aborting the job.
5. B - `resources` at log time enable scoped credentials for the endpoint.
6. B - base is frozen; adapters hold the trainable state.
7. B - retrieval supplies knowledge at inference, updatable and citable.
8. B - judges favour verbose and own-family outputs.
9. B - amortises expensive model initialisation.
10. C - output length has no bearing on injection risk.

</details>

---

## Scenario-based problems

### Scenario 1 — RAG answers cite documents users should not see (security/design)

Context: A multi-tenant support assistant (400 tenants, 30M chunks) uses one Vector Search index. A tenant admin reports an answer quoting another tenant's internal document. The agent obtains `tenant_id` from the request JSON. Fix within a week; must not rebuild 30M embeddings.

<details markdown="1">
<summary>Solution</summary>

Root causes: (1) entitlement taken from client-controlled input, (2) filter possibly omitted or not applied on some code path (e.g. hybrid/rerank branch), (3) no tests. Fix:

1. Derive `tenant_id` server-side from the authenticated identity (token -> user -> tenant mapping table, or SCIM groups), never from the payload or LLM output; make the retrieval function a single choke point that *requires* the filter argument (raises if missing).
2. Ensure the filter column exists in the index and is applied pre-ANN (check filter semantics on the endpoint type; with post-filtering, selective filters reduce recall).
3. Add an authorisation assertion after retrieval: drop any hit whose `tenant_id` != caller's.
4. Add an evaluation suite of cross-tenant probes (questions that exist only in tenant B asked as tenant A; expected: refusal) as a CI gate.
5. For high-sensitivity tenants consider separate indexes (strong isolation), which does not require re-embedding if you build them from the existing vector column using a self-managed-embedding Delta Sync index over a filtered view/table copy.
6. Audit: query inference tables for past leaks (join served chunk ids with caller tenant) and notify per policy.

Code core:

```python
def retrieve(question: str, caller) -> list[dict]:
    tenant = tenant_of(caller)                      # server-side lookup
    hits = idx.similarity_search(query_text=question, columns=["chunk_id", "tenant_id", "text"],
                                 filters={"tenant_id": tenant}, num_results=8)
    rows = [r for r in hits["result"]["data_array"] if r[1] == tenant]   # defence in depth
    return rows
```
</details>

### Scenario 2 — Coding: robust batch classification with retries and idempotency

Context: 12M rows in `main.bronze.reviews(review_id, text)`. A first attempt using `ai_query` in a single `CREATE TABLE AS` failed after 6 hours when a handful of rows (very long texts, odd encodings) caused request errors; nothing was saved. Requirements: resumable, error rows captured, no duplicate model calls on rerun, label constrained to {positive, neutral, negative}.

Starter code:

```python
spark.sql("""
CREATE OR REPLACE TABLE main.silver.reviews_labeled AS
SELECT review_id, ai_query('databricks-meta-llama-3-3-70b-instruct',
        concat('Sentiment of: ', text)) AS label
FROM main.bronze.reviews
""")
```

<details markdown="1">
<summary>Solution</summary>

```python
from pyspark.sql import functions as F
from delta.tables import DeltaTable

spark.sql("""CREATE TABLE IF NOT EXISTS main.silver.reviews_labeled (
  review_id BIGINT, label STRING, raw_response STRING, error STRING, model STRING, ts TIMESTAMP)""")

MODEL = "databricks-meta-llama-3-3-70b-instruct"     # VERIFY
BATCH = 500_000                                      # rows per run slice; each slice is committed independently
VALID = ["positive", "neutral", "negative"]

done = spark.table("main.silver.reviews_labeled").where("label IS NOT NULL").select("review_id")
todo = (spark.table("main.bronze.reviews")
        .join(done, "review_id", "left_anti")
        .where("text IS NOT NULL AND length(text) > 0")
        .withColumn("text", F.substring("text", 1, 4000))        # bound tokens
        .limit(BATCH))
todo.createOrReplaceTempView("todo")

res = spark.sql(f"""
  SELECT review_id,
         ai_query('{MODEL}',
                  concat('Reply with exactly one word: positive, neutral or negative.\\nReview: ', text),
                  modelParameters => named_struct('max_tokens', 3, 'temperature', 0.0),
                  failOnError => false) AS r
  FROM todo""")

parsed = (res.select("review_id",
                     F.lower(F.trim("r.result")).alias("raw_response"),
                     F.col("r.errorMessage").alias("error"))
          .withColumn("label", F.when(F.col("raw_response").isin(VALID), F.col("raw_response")))   # invalid -> NULL (retry later)
          .withColumn("model", F.lit(MODEL)).withColumn("ts", F.current_timestamp()))

(DeltaTable.forName(spark, "main.silver.reviews_labeled").alias("t")
    .merge(parsed.alias("s"), "t.review_id = s.review_id")
    .whenMatchedUpdateAll()
    .whenNotMatchedInsertAll()
    .execute())
```
Run in a loop/job with repeated invocations (or a `For each` task) until `todo` is empty. Properties: (1) each slice commits, so a failure loses at most one slice; (2) `left_anti` on labelled ids means reruns never re-call the model for completed rows; (3) invalid or errored rows are stored with `label NULL` and an error and retried next pass, with a retry-count column added if you need a cap; (4) `max_tokens=3`, `temperature=0` limit cost and variance; (5) truncation bounds the token count of pathological rows; (6) final audit: label distribution and 200-row human sample. For the long-term, evaluate a fine-tuned small classifier, usually 10-50x cheaper at this volume.
</details>

### Scenario 3 — Coding: fix an agent loop that never terminates and leaks tokens

Context: A tool-calling agent sometimes calls `search_orders` repeatedly with slightly different arguments, ending at 40 tool calls and $0.60 per conversation; occasionally it passes `customer_id` as a string causing tool exceptions that it then retries endlessly. Add guardrails.

Starter code:

```python
def run(messages):
    while True:
        m = llm(messages, tools=TOOLS).choices[0].message
        if not m.tool_calls:
            return m.content
        messages.append(m)
        for tc in m.tool_calls:
            out = TOOL_FNS[tc.function.name](**json.loads(tc.function.arguments))
            messages.append({"role": "tool", "tool_call_id": tc.id, "content": str(out)})
```

<details markdown="1">
<summary>Solution</summary>

```python
import json, time
from pydantic import BaseModel, ValidationError, conint

class SearchOrders(BaseModel):
    customer_id: conint(ge=1)
    limit: conint(ge=1, le=20) = 5

SCHEMAS = {"search_orders": SearchOrders}
MAX_STEPS, MAX_TOKENS, MAX_SECONDS = 6, 20_000, 45

def run(messages):
    t0, used, seen = time.time(), 0, set()
    for step in range(MAX_STEPS):
        r = llm(messages, tools=TOOLS)
        used += r.usage.total_tokens
        if used > MAX_TOKENS or time.time() - t0 > MAX_SECONDS:
            return "I could not complete this request within limits; a human agent will follow up."
        m = r.choices[0].message
        if not m.tool_calls:
            return m.content
        messages.append(m.model_dump(exclude_none=True))
        for tc in m.tool_calls:
            key = (tc.function.name, tc.function.arguments)
            if key in seen:                                   # exact repeat -> break the loop with feedback
                content = "ERROR: identical call already made; use previous result or answer."
            else:
                seen.add(key)
                try:
                    args = SCHEMAS[tc.function.name](**json.loads(tc.function.arguments))
                    content = json.dumps(TOOL_FNS[tc.function.name](**args.model_dump()), default=str)[:4000]
                except (ValidationError, json.JSONDecodeError) as e:
                    content = f"ERROR: invalid arguments: {str(e)[:300]}"      # actionable feedback, bounded
                except Exception as e:
                    content = f"ERROR: tool failed: {type(e).__name__}"        # do not leak internals
            messages.append({"role": "tool", "tool_call_id": tc.id, "content": content})
    return "I could not resolve this within the step limit."
```
Reasoning: bound steps/tokens/time; validate arguments strictly (coercing `"123"` is either handled by Pydantic lax mode or rejected with a message the model can fix); dedupe identical calls; truncate tool output; return structured errors; fail closed with a safe fallback. Add evaluation cases for loops (assert tool calls <= N) and track `tool_calls_per_conversation` in traces/inference tables with alerts.
</details>

### Scenario 4 — Fine-tuning vs prompting for a classifier (decision + plan)

Context: A prompted 70B model classifies 3M contracts/month into 40 clause types at 91% accuracy, costing a lot and taking 20 hours/month. Legal wants >= 95% and cost halved. 25k human-labelled examples exist.

<details markdown="1">
<summary>Solution</summary>

Plan: (1) baseline evaluation on a held-out 2k set stratified by class, per-class precision/recall; inspect confusion pairs. (2) Try cheap levers: better label definitions, few-shot per hard class, constrained output (enum), retrieval of similar labelled examples (kNN few-shot). (3) Fine-tune: LoRA SFT of an 8B instruct model (or a small encoder classifier) on 20k examples, 5k hold-out, entity/time-split to avoid leakage (clauses from the same contract in both sets inflate accuracy). (4) Evaluate against the 70B on the hold-out; target >= 95% overall and per-class floors; calibrate confidence to route low-confidence cases (< threshold) to the 70B or humans. (5) Serve on provisioned throughput or batch via GPU executors; cost: 8B model ~ order-of-magnitude fewer FLOPs, shorter prompts (no few-shot) -> expect the >50% cost cut and shorter run time. (6) Monitor drift (new contract types), re-train quarterly using the human-corrected routed cases. Risks: class imbalance (use weighted loss/sampling), licensing of the base model, regression on rare clauses (per-class evaluation gates).
</details>

### Scenario 5 — GenAI cost spike investigation (cost/operations)

Context: AI spend jumped 4x in a week. Pay-per-token endpoint usage and one Vector Search endpoint are the largest items; a new "summarise every ticket on open" feature launched. Constraints: keep the feature, reduce spend by 60%.

<details markdown="1">
<summary>Solution</summary>

Investigation: attribute with `system.billing.usage` by endpoint/tag; inspect inference table token stats (`input_tokens`, `output_tokens` per request) and request counts per user/session; find duplicates (same ticket summarised on every open). Findings typically: no caching (N opens x full ticket history), long system prompt, `max_tokens` unset, large model for a simple task, dev endpoints left running (Vector Search endpoint idle).
Actions: (1) cache summaries keyed by (ticket_id, ticket_version hash) in a Delta table; summarise on change, not on open; (2) summarise incrementally (previous summary + new messages); (3) use a smaller model for summaries after evaluating quality (judge + human sample); (4) cap `max_tokens` and trim history; (5) AI Gateway rate limits per user and budget alerts; (6) delete idle Vector Search endpoints/indexes and scale down dev; (7) move steady load to provisioned throughput only if utilisation is high enough (break-even 18.2). Expected: 70-90% fewer calls from caching, 3-10x lower per-call cost from the smaller model; report cost per resolved ticket as the KPI.
</details>

### Scenario 6 — Embedding refresh after a model change (migration)

Context: 60M chunks embedded with an older 768-dim model; a better 1024-dim model improves recall@5 from 0.71 to 0.82 in tests. Need zero-downtime cutover, budget-aware.

<details markdown="1">
<summary>Solution</summary>

Create `doc_chunks_idx_v2` (new index, new embedding endpoint) from the same source table; for a self-managed approach, compute vectors in a Spark job (Pandas UDF iterator form, GPU/CPU workers, hash-based skipping) into a vectors table and build a self-managed-embeddings index from it, throttling to endpoint limits. Run both indexes in parallel; shadow-query v2 for a week via the evaluation harness and a traffic split in the agent (config flag), compare recall and end-to-end correctness; cut over by switching index name config (blue/green); keep v1 for rollback for one release, then delete it (cost). Note the old and new vectors cannot be mixed in one index. Budget: embedding cost = total tokens x price (or GPU-hours); reduce by skipping near-duplicate chunks and by re-embedding only active documents first (hot/cold prioritisation), with the long tail processed in the background and queries to v2 falling back to v1 for cold docs during transition (union at retrieval, with score normalisation caveats).
</details>

---

## Separate retrieval misses from generation errors

Record whether each retrieved set contains an accepted source and whether the answer is supported. A single accuracy number hides the stage that needs work. Here each query has one annotated source.

```python
cases = [("a", ["b", "a"], True), ("c", ["a"], False), ("d", ["d"], False)]
hits = [ok for gold, docs, ok in cases if gold in docs]
print(len(hits), len(cases))
print(sum(hits), len(hits))
```

```text
2 3
1 2
```

## Review questions

**1. What do the denominators mean?**

Retrieval found evidence for two of three queries. Only one of those two yielded a supported answer.

**2. Which case should you debug in the prompt?**

Inspect the third. Check the final assembled context for truncation before changing instructions.

**3. How can a new index invalidate the metric?**

Chunk IDs may change. Keep a stable mapping from annotated source passages to index revisions.

## References

- Databricks documentation (start here; navigate to Generative AI / Mosaic AI sections): https://docs.databricks.com/
- Databricks AI Functions, Vector Search, Model Serving, Agent Framework and Agent Evaluation documentation live under the Generative AI section of the docs site above (page paths change; search the docs for the feature name).
- MLflow documentation (tracing, GenAI evaluation, prompt registry): https://mlflow.org/docs/latest/
- Apache Spark documentation: https://spark.apache.org/docs/latest/
- Delta Lake (Change Data Feed, used by Delta Sync indexes): https://docs.delta.io/latest/
- MosaicML LLM Foundry (open source): https://github.com/mosaicml/llm-foundry
- MosaicML Composer (open source): https://github.com/mosaicml/composer
- Hugging Face PEFT: https://huggingface.co/docs/peft
- Hugging Face TRL: https://huggingface.co/docs/trl
- Hugging Face Transformers: https://huggingface.co/docs/transformers
- vLLM: https://docs.vllm.ai/
- LangChain documentation: https://python.langchain.com/docs/
- LlamaIndex documentation: https://docs.llamaindex.ai/
- SHAP documentation: https://shap.readthedocs.io/
- Fairlearn: https://fairlearn.org/
- Paper: Lewis et al., "Retrieval-Augmented Generation for Knowledge-Intensive NLP Tasks", NeurIPS 2020.
- Paper: Hu et al., "LoRA: Low-Rank Adaptation of Large Language Models", ICLR 2022.
- Paper: Dettmers et al., "QLoRA: Efficient Finetuning of Quantized LLMs", NeurIPS 2023.
- Paper: Vaswani et al., "Attention Is All You Need", NeurIPS 2017.
- Paper: Malkov and Yashunin, "Efficient and Robust Approximate Nearest Neighbor Search Using Hierarchical Navigable Small World Graphs", IEEE TPAMI 2018.
- Paper: Zheng et al., "Judging LLM-as-a-Judge with MT-Bench and Chatbot Arena", NeurIPS 2023.
- Paper: Lundberg and Lee, "A Unified Approach to Interpreting Model Predictions" (SHAP), NeurIPS 2017.
- Paper: Liu et al., "Lost in the Middle: How Language Models Use Long Contexts", TACL 2024.
- Book: *Designing Machine Learning Systems* (Huyen), O'Reilly.
- Book: *AI Engineering* (Huyen), O'Reilly.
- Book: *Spark: The Definitive Guide* (Chambers, Zaharia), O'Reilly.
