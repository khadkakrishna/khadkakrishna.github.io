# AI Engineer Roadmap — 6-Week Study Plan for Senior Engineers

> **TLDR:** A 40-day, 8-hours-a-day syllabus that takes an experienced backend/data engineer from ML math to production LLM agents, with one detailed guide per week.

**Format:** 6 weeks · 40 study days · 8 hours/day · Focus: LLMs and AI agents

This page is the **map**. Each week has its own detailed guide with explanations, worked code, and 30 scenario-based interview questions. Use this page to see the whole route, check prerequisites, pick the right depth for your goals, and track progress. Use the week guides to actually study.

---

## How to use this plan

### Who it is for

The plan assumes you already ship production software: you are comfortable with Python, HTTP APIs, SQL, containers, a cloud provider, and the basic failure modes of distributed systems (retries, idempotency, backpressure, partial failure). It does **not** assume prior ML experience. The early weeks deliberately rebuild the math and training mechanics because almost every later decision (LoRA rank, KV cache size, quantisation format, eval design) is easier to reason about once you understand what the model is actually computing.

### The weekly guides

| Week | Theme | Days | Detailed guide |
|------|-------|------|----------------|
| 1 | Math, ML foundations, Python ecosystem | 1-7 | [Week 1 guide](week-1-math-ml-foundations-python-ecosystem.md) |
| 2 | Attention, Transformers, modern LLM families | 8-14 | [Week 2 guide](week-2-deep-learning-architectures-transformers.md) |
| 3 | LLM APIs, fine-tuning, inference and serving | 15-21 | [Week 3 guide](week-3-llm-apis-finetuning-inference.md) |
| 4 | Agent architecture, tools, memory, MCP, RAG | 22-27 | [Week 4 guide](week-4-ai-agents-core-architecture.md) |
| 5 | Multi-agent, evaluation, observability, safety | 28-34 | [Week 5 guide](week-5-multi-agent-evaluation-production.md) |
| 6 | Reasoning models, MoE/SSMs, scale, capstone | 35-40 | [Week 6 guide](week-6-advanced-topics-research-capstone.md) |

```mermaid
flowchart LR
    W1["Week 1: Math and ML foundations"] --> W2["Week 2: Transformers and LLMs"]
    W2 --> W3["Week 3: APIs, fine-tuning, inference"]
    W3 --> W4["Week 4: Agents, tools, memory, RAG"]
    W4 --> W5["Week 5: Multi-agent, evals, production"]
    W5 --> W6["Week 6: Advanced topics and capstone"]
    W3 -. "serving stack reused" .-> W5
    W4 -. "running project grows into" .-> W6
```

The dependency chain matters. Weeks 1-2 explain *why* models behave as they do; Week 3 is about controlling and running them; Weeks 4-5 are about building reliable systems around them; Week 6 pushes into the frontier and ties everything into one capstone.

### Daily 8-hour structure

| Block | Activity | Duration | What "done" looks like |
|-------|----------|----------|------------------------|
| 1 | Core reading (papers, book chapters, official docs) | 2 hrs | You can explain the day's core idea in three sentences without notes |
| 2 | Hands-on coding and labs (implement the concept directly) | 2.5 hrs | Code runs, and you checked it against a reference (library output, paper number, or test) |
| 3 | Build (extend the running project with today's concept) | 2 hrs | One committed, working increment in your project repo |
| 4 | Blogs, talks, community | 1 hr | One note on how practitioners actually use the topic |
| 5 | Notes, flashcards, reflection | 30 min | 5-10 flashcards plus a short "what confused me" log |

Two rules make the plan work. First, **implement before you import**: write the small version from scratch (attention, an optimizer, a ReAct loop) before reaching for the library, then compare outputs. Second, **keep one running project** (for example a document-QA agent over your own notes) and extend it daily, so concepts accumulate into one system rather than 40 disconnected notebooks.

### If you have less time

The full plan is roughly 320 hours. If you study part-time, keep the order but stretch each "day" over several sessions. If you need to cut scope, keep the agent and production path intact and trim depth elsewhere:

| Goal | Must do | Skim | Optional |
|------|---------|------|----------|
| Applied AI/agent engineer role | Weeks 3, 4, 5 and Days 8-9, 39-40 | Week 1 (Days 1-3), Days 10-14 | Days 36-37 |
| ML/LLM platform or inference role | Weeks 2, 3 and Days 32, 37 | Week 4 | Days 33-34 |
| Interview prep in two weeks | Week summaries and interview sections in all six guides | Labs | Supplementary reading |

### Environment setup

Set this up once on Day 1 so labs do not stall later. A GPU becomes important from Day 7 onward. A single 24 GB card or a rented cloud GPU covers most labs, including QLoRA on an 8B model; Day 37's FSDP lab needs two GPUs. Days 1-6 and most agent work (which call hosted APIs) run fine on a laptop CPU.

Create the project and an isolated Python 3.11+ environment, install the Week 1-2 core stack, then add the Week 3-4 LLM and agent stack when you reach it:

```bash
mkdir ai-eng-6wk && cd ai-eng-6wk
python3 -m venv .venv && source .venv/bin/activate
python -m pip install --upgrade pip

pip install numpy pandas scikit-learn matplotlib torch jupyterlab

pip install transformers datasets peft trl sentence-transformers \
            openai anthropic langgraph qdrant-client pydantic

python -c "import torch; print(torch.__version__, 'cuda:', torch.cuda.is_available())"
```

```text
2.x.x cuda: True     # 'False' is fine on a laptop for Week 1 and most agent labs
```

Keep API keys in environment variables (or a `.env` file listed in `.gitignore`), never in notebooks you might push.

---

## Prerequisites and outcomes

### Prerequisite self-check

You are ready to start if you can do all of these without looking anything up:

- Write a Python class with type hints, a context manager, and an `async` function that awaits two HTTP calls concurrently.
- Explain what a REST API rate limit, a retry with exponential backoff, and an idempotency key are for.
- Write a SQL `GROUP BY` with a `JOIN` and explain why an index helps a `WHERE` clause.
- Multiply two small matrices by hand and say what shape the result has.
- Run a container locally and pass it environment variables.

A quick way to test the last two math and tooling items:

```python
import numpy as np

A = np.arange(6).reshape(2, 3)   # shape (2, 3)
B = np.ones((3, 4))              # shape (3, 4)
C = A @ B                        # inner dims (3) must match
print(C.shape)
print(C)
```

```text
(2, 4)
[[ 3.  3.  3.  3.]
 [12. 12. 12. 12.]]
```

If any of these is shaky, spend a day on it before Week 1; the plan moves quickly after that.

### What you will be able to do

By the end of the six weeks you should be able to:

- **Explain the model:** derive scaled dot-product attention, explain why the KV cache grows linearly with sequence length, and say what LoRA, quantisation, and MoE change about memory and compute.
- **Choose an approach:** decide between prompting, RAG, fine-tuning, and preference tuning for a given problem, and justify the choice in cost, latency, and quality terms.
- **Build agents properly:** implement a tool-using agent loop from scratch, then with LangGraph, with memory, human-in-the-loop, and MCP-based tools.
- **Run it in production:** serve an open model with vLLM, route traffic through a gateway, trace every step, enforce guardrails, and gate releases on an evaluation suite.
- **Interview well:** answer system-design questions such as "design a multi-tenant support agent" with a clear architecture, failure modes, and an evaluation plan.

### Weekly checkpoints

End every week with a short self-test before moving on. If you cannot pass it, spend half of the next day revisiting rather than pushing ahead.

| Week | Checkpoint (do it without notes) |
|------|----------------------------------|
| 1 | Train an MLP on MNIST in PyTorch with AMP and checkpointing; explain every line of the training loop |
| 2 | Implement multi-head causal attention and compute KV cache memory for a given model config |
| 3 | QLoRA-tune a small model, serve it with an OpenAI-compatible endpoint, and compare it to the base model on a held-out set |
| 4 | Build a ReAct agent with two tools and persistent memory, first without a framework, then in LangGraph |
| 5 | Add tracing, guardrails, and an automated eval that fails CI when quality drops |
| 6 | Demo the capstone end-to-end with an architecture diagram and evaluation results |

---

## Week 1: Math, ML Foundations and Python

**Detailed guide:** [Week 1 — Math, ML Foundations & Python Ecosystem](week-1-math-ml-foundations-python-ecosystem.md)

**Why this week:** every later topic is linear algebra plus optimisation. LoRA is a low-rank matrix factorisation, attention is a softmax over dot products, perplexity is exponentiated cross-entropy, and training stability is about gradients. A week here makes the rest of the plan reasoning rather than memorisation.

### Day 1 — Linear Algebra Deep Dive
**Key idea:** LLMs are stacks of matrix multiplies, so shapes, rank, and SVD are the vocabulary for everything later. LoRA works because fine-tuning updates tend to be low-rank: a d x d update can be approximated by B (d x r) times A (r x d) with r much smaller than d, cutting trainable parameters from d^2 to 2dr.

**Topics (8 hrs):**
- Scalars, vectors, matrices, tensors — notation and core operations
- Matrix multiplication, transpose, inverse, determinant — geometric intuition
- Rank, null space, column space
- Eigenvalues, eigenvectors, diagonalisation
- SVD (Singular Value Decomposition) — full derivation, applications in PCA, LSA, recommendation systems
- Low-rank approximations — why they matter for LoRA fine-tuning
- Norms: L1, L2, Frobenius — uses in regularisation
- Hadamard product vs. matrix multiply — where each appears in deep learning
- **Lab:** Implement PCA from scratch using NumPy SVD; visualise on MNIST; implement a toy LoRA update with low-rank matrices

**Resources:**
- [3Blue1Brown — Essence of Linear Algebra (YouTube)](https://www.youtube.com/playlist?list=PLZHQObOWTQDPD3MizzM2xVFitgF8hE_ab)
- [MIT OCW 18.06 — Gilbert Strang](https://ocw.mit.edu/courses/18-06-linear-algebra-spring-2010/)
- [The Matrix Cookbook](https://www.math.uwaterloo.ca/~hwolkowi/matrixcookbook.pdf)
- [Immersive Math — Interactive Linear Algebra](https://immersivemath.com/ila/index.html)

---

### Day 2 — Calculus, Optimisation & Automatic Differentiation
**Key idea:** Training is minimising a loss by following gradients that reverse-mode autodiff computes in one backward pass. Adam rescales each parameter's step by a running estimate of its gradient magnitude, and AdamW decouples weight decay from that rescaling; warm-up plus cosine decay and gradient clipping are what keep large-model training from diverging.

**Topics (8 hrs):**
- Partial derivatives, gradients, Jacobians, Hessians
- Chain rule — computational graph view, manual backprop on a toy network
- Gradient descent variants: SGD, Momentum, RMSProp, Adam, AdamW
- Learning rate schedules: constant, step decay, cosine annealing, warm-up + cosine decay
- Convex vs. non-convex optimisation — saddle points, local minima in high dimensions
- Why Adam works: adaptive per-parameter rates, bias correction, eps sensitivity
- Gradient clipping — why it is critical for LLM training stability (norm clipping vs. value clipping)
- Second-order methods (L-BFGS) — why they are not used for LLMs
- Automatic differentiation: forward mode vs. reverse mode (backprop)
- **Lab:** Implement SGD, Momentum, and Adam from scratch in NumPy; compare convergence curves on a toy quadratic loss; verify PyTorch gradients match manual computation

**Resources:**
- [Khan Academy — Multivariable Calculus](https://www.khanacademy.org/math/multivariable-calculus)
- [CS231n — Optimization Notes](https://cs231n.github.io/optimization-1/)
- [Why Momentum Really Works — distill.pub](https://distill.pub/2017/momentum/)
- [Adam Paper — Kingma & Ba](https://arxiv.org/abs/1412.6980)

---

### Day 3 — Probability, Statistics & Information Theory
**Key idea:** Minimising cross-entropy is the same as maximum likelihood, so an LLM's training loss is literally its average negative log-probability of the next token. Perplexity is exp of that loss (an effective branching factor), and KL divergence is the asymmetric distance used to keep an RLHF policy close to its reference model.

**Topics (8 hrs):**
- Probability distributions: Gaussian, Bernoulli, Categorical, Dirichlet, Beta
- Bayes' theorem, conditional probability, conjugate priors
- MLE vs. MAP — derivation, connection to cross-entropy and L2 regularisation
- KL divergence — definition, asymmetry, non-negativity proof, role in VAEs and RLHF
- Cross-entropy — relation to log-likelihood, NLL loss, label smoothing
- Entropy, mutual information — information gain in decision trees
- Perplexity — exact definition as exp(cross-entropy), why it measures LLM quality
- Calibration: expected calibration error, Platt scaling, temperature scaling
- Monte Carlo estimation, importance sampling — used in reward model training
- **Lab:** Compute KL divergence and perplexity for language model outputs; plot calibration curves for a classification model; implement temperature scaling

**Resources:**
- [Seeing Theory — Visual Statistics](https://seeing-theory.brown.edu/)
- [StatQuest — Statistics (YouTube)](https://www.youtube.com/@statquest)
- [Pattern Recognition and ML — Bishop Ch 1-2](https://www.microsoft.com/en-us/research/uploads/prod/2006/01/Bishop-Pattern-Recognition-and-Machine-Learning-2006.pdf)
- [Information Theory, Inference and Learning — MacKay (free)](https://www.inference.org.uk/mackay/itila/)

---

### Day 4 — Python ML Ecosystem & Data Engineering
**Key idea:** Most ML bugs are data bugs. Vectorised NumPy beats Python loops because it runs in compiled code over contiguous memory, and leakage (information from the future or from the label sneaking into features) produces models that look great offline and fail in production. Version data, validate it, and track every experiment.

**Topics (8 hrs):**
- NumPy internals: dtype, strides, memory layout, broadcasting rules, vectorisation
- Pandas: groupby, merge, pivot, apply — performance patterns, chunked reading
- Scikit-learn pipelines: ColumnTransformer, Pipeline, custom transformers, feature unions
- Dataset design: train/val/test splits, stratification, time-based splits
- Data leakage — sources, detection, prevention
- Feature engineering: embeddings as features, target encoding, cyclic time features
- Dataset versioning with DVC — remote storage, pipeline stages, repro
- Data validation: Great Expectations, Pandera — contract testing for ML data
- Experiment tracking: MLflow + Weights & Biases — logging params, metrics, artifacts, runs
- **Lab:** Build an end-to-end sklearn pipeline with DVC versioning and W&B experiment tracking on a tabular dataset

**Resources:**
- [NumPy Documentation](https://numpy.org/doc/stable/)
- [DVC Documentation](https://dvc.org/doc)
- [Weights & Biases Docs](https://docs.wandb.ai/)
- [Great Expectations Docs](https://docs.greatexpectations.io/)
- [Made With ML — MLOps Course](https://madewithml.com/)

---

### Day 5 — Classical ML, Ensemble Methods & Model Evaluation
**Key idea:** Gradient-boosted trees remain the strongest baseline for tabular data, and the evaluation discipline you learn here carries straight into LLM evals: pick metrics that match the business cost (PR-AUC for rare positives), cross-validate the right way (time-based for temporal data), and treat calibration as separate from accuracy.

**Topics (8 hrs):**
- Linear Regression: normal equations, ridge, lasso, elastic net — full derivations
- Logistic Regression: sigmoid, softmax, cross-entropy loss, multi-class
- Decision Trees: information gain, Gini impurity, pruning, depth vs. overfitting
- Random Forest: bagging, OOB error, feature importance, parallelism
- Gradient Boosting: GBDT algorithm step-by-step, XGBoost, LightGBM, CatBoost
- Bias-variance decomposition — full proof, practical implications
- Regularisation: L1 sparsity, L2 weight decay, dropout as regulariser
- Model evaluation: ROC-AUC, PR-AUC, F1, MCC, calibration curves
- Hyperparameter optimisation: random search, Bayesian optimisation (Optuna)
- Cross-validation: k-fold, stratified, time-series CV, nested CV
- SHAP values: TreeSHAP, KernelSHAP, global + local feature importance
- **Lab:** Train XGBoost + LightGBM; Optuna HPO; SHAP analysis with force plots and beeswarm plots

**Resources:**
- [Hands-On ML — Aurélien Géron (Ch 1-7)](https://www.oreilly.com/library/view/hands-on-machine-learning/9781492032632/)
- [XGBoost Paper](https://arxiv.org/abs/1603.02754)
- [SHAP Docs](https://shap.readthedocs.io/)
- [Optuna Docs](https://optuna.readthedocs.io/)

---

### Day 6 — Neural Networks, Backprop & Training Dynamics
**Key idea:** Backprop is the chain rule applied layer by layer; deep networks train only when gradients neither vanish nor explode. Good initialisation, normalisation, and residual connections are the three tools that keep the signal alive, and they reappear in every Transformer block.

**Topics (8 hrs):**
- Perceptron, MLP, universal approximation theorem
- Activation functions: Sigmoid, ReLU, GELU, SiLU/Swish — comparison and why GELU dominates in Transformers
- Forward pass, computational graphs, backpropagation — manual derivation through MLP
- Vanishing/exploding gradients — causes, diagnosis, solutions
- Weight initialisation: Xavier/Glorot and Kaiming/He — full derivations
- Batch normalisation: training vs. inference, running stats, gamma/beta
- Layer normalisation — why it replaced BatchNorm in Transformers (no batch dependency)
- Dropout: inverted dropout, MC dropout for uncertainty estimation
- Residual connections — gradient highway, depth without degradation
- **Lab:** Implement a 3-layer MLP + backprop from scratch in NumPy; replicate in PyTorch and verify gradients match; train on MNIST

**Resources:**
- [Neural Networks and Deep Learning — Michael Nielsen (free)](http://neuralnetworksanddeeplearning.com/)
- [Andrej Karpathy — micrograd walkthrough (YouTube)](https://www.youtube.com/watch?v=VMj-3S1tku0)
- [Deep Residual Learning — He et al.](https://arxiv.org/abs/1512.03385)
- [Layer Normalisation Paper](https://arxiv.org/abs/1607.06450)

---

### Day 7 — PyTorch Mastery & Training Infrastructure
**Key idea:** A production training loop is mostly engineering: data loading that keeps the GPU busy, mixed precision to halve memory and raise throughput, gradient accumulation to simulate large batches, checkpoints you can resume from, and profiling to find the real bottleneck.

**Topics (8 hrs):**
- PyTorch tensor internals: views, contiguous(), memory layout, storage
- Autograd: leaf nodes, retain_graph, no_grad context, detach, grad_fn inspection
- nn.Module: parameters vs. buffers, register_buffer, state_dict, custom module design
- Custom Dataset and DataLoader: collate_fn, pin_memory, num_workers, prefetch_factor
- Training loop best practices: gradient accumulation, AMP (torch.amp), gradient clipping
- LR schedulers: OneCycleLR, CosineAnnealingWarmRestarts, ReduceLROnPlateau
- Checkpointing: mid-epoch saves, EarlyStopping, best-model tracking
- Debugging: detect_anomaly, NaN propagation, gradient magnitude monitoring
- Profiling: torch.profiler, GPU utilisation, CUDA memory snapshots
- Logging: TensorBoard, W&B with gradient histograms and model topology
- **Lab:** Build a production-quality training loop with AMP + gradient accumulation + W&B logging + checkpointing on CIFAR-10; profile GPU utilisation

**Resources:**
- [PyTorch Official Tutorials](https://pytorch.org/tutorials/)
- [PyTorch Internals — ezyang](http://blog.ezyang.com/2019/05/pytorch-internals/)
- [Mixed Precision Training Paper](https://arxiv.org/abs/1710.03740)
- [Fast.ai Practical Deep Learning Part 1](https://course.fast.ai/)

---

## Week 2: Transformers and Modern LLMs

**Detailed guide:** [Week 2 — Deep Learning Architectures & Transformer Internals](week-2-deep-learning-architectures-transformers.md)

**Why this week:** production LLM behaviour (context limits, latency, memory, cost per token, tokenisation quirks) falls directly out of the Transformer architecture. Knowing GQA, RoPE, the KV cache, and MoE routing lets you read a model card and predict how the model will serve.

### Day 8 — Attention Mechanisms (Complete)
**Key idea:** Attention lets every token compute a weighted average of every other token's value vector, with weights from query-key similarity. Dividing scores by sqrt(d_k) stops the softmax from saturating as dimensions grow; multiple heads let the model attend to different relationships in parallel.

**Topics (8 hrs):**
- Seq2seq limitations: fixed-length context vector bottleneck
- Bahdanau (additive) attention: alignment scores, context vector, soft vs. hard attention
- Luong (multiplicative) attention: dot, general, concat score functions
- Self-attention: query, key, value projections — geometric intuition
- Scaled dot-product attention: why divide by sqrt(d_k), numerical stability with softmax
- Multi-head attention: projection, concatenation, why multiple heads are needed
- Attention head analysis: what different heads learn (positional, syntactic, semantic heads)
- Efficient attention variants: sparse attention, local window attention, linear attention
- Cross-attention in encoder-decoder models
- **Lab:** Implement scaled dot-product attention + multi-head attention from scratch in PyTorch; visualise attention maps on a toy sentence using BertViz

**Resources:**
- [The Illustrated Transformer — Jay Alammar](https://jalammar.github.io/illustrated-transformer/)
- [Attention Is All You Need](https://arxiv.org/abs/1706.03762)
- [BertViz — Attention Visualisation](https://github.com/jessevig/bertviz)
- [Annotated Transformer — Harvard NLP](https://nlp.seas.harvard.edu/annotated-transformer/)

---

### Day 9 — Transformer Architecture End-to-End
**Key idea:** A decoder-only Transformer is repeated blocks of (norm, causal attention, residual, norm, FFN, residual). The KV cache stores past keys and values so generation costs one new token's compute per step, but its memory grows linearly with sequence length and batch size, which is what limits serving capacity.

**Topics (8 hrs):**
- Full encoder stack: embedding + positional encoding + N x (MHA + FFN + LayerNorm)
- Full decoder stack: masked self-attention + cross-attention + causal masking mechanics
- Sinusoidal positional encoding — full mathematical derivation
- RoPE (Rotary Position Embedding) — complex number rotation derivation, relative position property
- ALiBi — attention with linear biases, extrapolation beyond training length
- Pre-norm vs. post-norm: why pre-norm (LLaMA architecture) trains more stably at scale
- SwiGLU FFN: derivation, gating mechanism, parameter count vs. standard FFN
- KV cache: derivation from first principles, autoregressive generation, memory cost formula
- FlashAttention: tiling algorithm, recompute activations backward, IO complexity analysis
- **Lab:** Build nanoGPT following Karpathy's tutorial; train on tiny-shakespeare; study generated outputs; measure KV cache memory growth with sequence length

**Resources:**
- [Andrej Karpathy — nanoGPT](https://github.com/karpathy/nanoGPT)
- [RoPE Paper](https://arxiv.org/abs/2104.09864)
- [FlashAttention Paper](https://arxiv.org/abs/2205.14135)
- [SwiGLU — Noam Shazeer](https://arxiv.org/abs/2002.05202)
- [Transformer Architecture Deep Dive — Lilian Weng](https://lilianweng.github.io/posts/2023-01-27-the-transformer-family-v2/)

---

### Day 10 — Tokenisation & LLM Pretraining
**Key idea:** The tokenizer defines what the model can see and what you pay for: token counts vary widely across languages and code. Pretraining quality is driven by data curation (dedup, filtering) as much as model size, and scaling laws tell you how to split a compute budget between parameters and tokens.

**Topics (8 hrs):**
- Byte-pair encoding (BPE): full merge algorithm from scratch, vocabulary construction
- WordPiece: how BERT tokenises, subword regularisation
- SentencePiece: unigram language model approach, language-agnostic
- tiktoken: OpenAI's implementation, cl100k_base vs. o200k_base, byte-level fallback
- Vocabulary size trade-offs: fertility rate, OOV handling, cross-lingual coverage
- Pretraining objectives: causal LM (GPT-style next token), masked LM (BERT), span corruption (T5)
- Data curation at scale: Common Crawl, C4, The Pile, FineWeb, Dolma, RedPajama
- Deduplication: MinHash LSH, exact match, near-dedup with suffix arrays
- Quality filtering: heuristic rules, classifier-based, perplexity-based filtering
- Sequence packing and bin packing — efficient GPU utilisation during training
- Scaling laws (Kaplan et al.): IsoFLOP curves, compute, data, model trade-offs
- Chinchilla: compute-optimal training at roughly 20 tokens per parameter — and why modern small models (e.g. LLaMA 7-8B on trillions of tokens) are deliberately trained far past that point to make inference cheaper
- **Lab:** Implement BPE tokeniser from scratch; compare tokenisation across languages; train a tiny 50M LM on a small curated dataset using nanoGPT

**Resources:**
- [Chinchilla Scaling Laws](https://arxiv.org/abs/2203.15556)
- [Kaplan et al. Scaling Laws](https://arxiv.org/abs/2001.08361)
- [tiktoken GitHub](https://github.com/openai/tiktoken)
- [FineWeb Paper](https://arxiv.org/abs/2406.17557)
- [BPE Paper — Sennrich et al.](https://arxiv.org/abs/1508.07909)

---

### Day 11 — LLM Architectures: BERT Family & Encoder Models
**Key idea:** Encoder models see the whole input bidirectionally, which makes them the cheap, fast, accurate choice for classification, NER, embeddings, and reranking. Many production retrieval stacks still rely on BERT-family models even when a large decoder does the generation.

**Topics (8 hrs):**
- BERT: masked language modelling (MLM), next sentence prediction (NSP), segment embeddings
- BERT fine-tuning patterns: [CLS] for classification, token-level for NER/tagging, span extraction for QA
- RoBERTa: dynamic masking, no NSP, larger batch + more data — why it outperforms BERT
- ALBERT: factorised embedding, cross-layer parameter sharing — trade-offs
- DeBERTa: disentangled attention (content + position separate), enhanced mask decoder
- DistilBERT: knowledge distillation — teacher-student training, temperature, soft targets
- Sentence-BERT: siamese networks, mean pooling, NLI training, semantic similarity
- Specialised BERT: LegalBERT, BioBERT, CodeBERT, ClinicalBERT — domain adaptation
- When to use encoder vs. decoder models: classification, NER, ranking vs. generation
- **Lab:** Fine-tune DeBERTa-v3-base on a text classification task; compare with DistilBERT on accuracy vs. latency; build a semantic similarity system with Sentence-BERT

**Resources:**
- [BERT Paper](https://arxiv.org/abs/1810.04805)
- [RoBERTa Paper](https://arxiv.org/abs/1907.11692)
- [DeBERTa Paper](https://arxiv.org/abs/2006.03654)
- [Sentence-BERT Paper](https://arxiv.org/abs/1908.10084)
- [HuggingFace Fine-Tuning Tutorial](https://huggingface.co/docs/transformers/training)

---

### Day 12 — LLM Architectures: GPT Family & Decoder Models
**Key idea:** Decoder-only models are trained to predict the next token and steered by instruction tuning and preference tuning. Architecture choices such as GQA (fewer KV heads) mainly exist to shrink the KV cache, and the decoding strategy (greedy vs. sampling with temperature/top-p) is a product decision that trades determinism for diversity.

**Topics (8 hrs):**
- GPT-1: unsupervised pretraining + task-specific fine-tuning
- GPT-2: zero-shot generalisation, WebText, language model as multitask learner
- GPT-3: few-shot learning, in-context learning (ICL) — why it works, prompt sensitivity
- InstructGPT: SFT → reward model → PPO three-stage pipeline overview
- LLaMA 3.x deep dive: GQA (Grouped Query Attention) — KV head reduction and its effect on KV cache size; RoPE; SwiGLU; RMSNorm; 128K-token vocabulary (tied input/output embeddings only in the small 3.2 models)
- Mistral 7B: sliding window attention (SWA), rolling buffer KV cache, grouped-query attention
- Gemma 2: interleaved local-global attention layers, logit soft-capping, knowledge distillation during training
- Phi-4: synthetic data generation pipeline — textbook-quality data filtering and generation
- Decoding strategies: greedy, beam search, top-k, top-p (nucleus), min-p, mirostat
- Sampling parameters: temperature, repetition penalty, presence/frequency penalty
- **Lab:** Load LLaMA 3.1 8B with transformers; experiment with all decoding strategies and sample 50 outputs per strategy; measure diversity and quality metrics (Self-BLEU)

**Resources:**
- [GPT-3 Paper](https://arxiv.org/abs/2005.14165)
- [The Illustrated GPT-2 — Jay Alammar](https://jalammar.github.io/illustrated-gpt2/)
- [LLaMA 3 Technical Report](https://arxiv.org/abs/2407.21783)
- [Phi-4 Technical Report](https://arxiv.org/abs/2412.08905)
- [Gemma 2 Technical Report](https://arxiv.org/abs/2408.00118)

---

### Day 13 — Open-Source LLMs: DeepSeek, Qwen, Mixtral
**Key idea:** Mixture-of-Experts models activate only a few expert FFNs per token, so total parameters (memory) and active parameters (compute per token) diverge. That is why a large MoE can be cheap per token but still needs lots of GPU memory to serve.

**Topics (8 hrs):**
- DeepSeek-V3 architecture: Multi-head Latent Attention (MLA) — keys and values compressed into a low-rank latent vector that is cached instead of full per-head K/V
- DeepSeek-V3 MoE: fine-grained experts (256 routed with 8 active per token, plus a shared expert), auxiliary-loss-free load balancing, node-limited routing
- DeepSeek-R1: R1-Zero shows pure RL with GRPO from the base model; R1 adds a small cold-start long-CoT SFT stage for readability, then RL, then distillation into smaller dense models
- Mixtral 8x7B: sparse MoE — top-2 expert routing, shared attention layers + expert FFN, load analysis
- Qwen2.5 family: multilingual tokenisation, 128K context via YaRN, strong math/coding performance
- Phi-3.5-mini and SmolLM: on-device LLMs, quantisation-first design considerations
- Dense vs. MoE trade-offs: training cost, inference cost per token, expert collapse risks
- Running open models: Ollama, LM Studio, llama.cpp GGUF, ExLlamaV2, vLLM
- **Lab:** Run DeepSeek-R1-Distill-Qwen-7B locally with Ollama; benchmark vs. a small hosted non-reasoning model on math and coding tasks; analyse reasoning traces

**Resources:**
- [DeepSeek-V3 Technical Report](https://arxiv.org/abs/2412.19437)
- [DeepSeek-R1 Paper](https://arxiv.org/abs/2501.12948)
- [Mixtral Paper](https://arxiv.org/abs/2401.04088)
- [Qwen2.5 Technical Report](https://arxiv.org/abs/2412.15115)
- [llama.cpp GitHub](https://github.com/ggerganov/llama.cpp)

---

### Day 14 — Multimodal LLMs & Vision-Language Models
**Key idea:** Vision-language models usually bolt a vision encoder onto an LLM through a projection layer so image patches become tokens in the same sequence. Image resolution therefore drives token count, cost, and latency, and document understanding quality depends heavily on how pages are tiled.

**Topics (8 hrs):**
- CLIP: contrastive image-text pretraining, zero-shot classification, embedding space alignment
- ViT (Vision Transformer): patch embeddings, class token, positional encoding for images
- LLaVA architecture: ViT-L/14 visual encoder → MLP connector → LLaMA decoder
- LLaVA 1.5 / LLaVA-HD: MLP projector improvement, dynamic high-resolution tiling (AnyRes)
- GPT-4o vision: native multimodality, dynamic resolution, cross-modal reasoning
- Gemini 1.5 Pro: 1M token context, interleaved video/audio/text, long-form understanding
- Document understanding: OCR-free models, Nougat, DocOwl — parsing complex PDFs
- Whisper architecture: encoder-decoder, multilingual, timestamp prediction, word-level alignment
- Real-time audio: GPT-4o Realtime API, turn-taking, VAD (voice activity detection)
- **Lab:** Build a document Q&A pipeline with a vision-capable model (GPT-4o, Claude, or Gemini); parse academic PDFs and extract structured JSON (tables, figures, references); evaluate extraction accuracy

**Resources:**
- [CLIP Paper](https://arxiv.org/abs/2103.00020)
- [LLaVA Paper](https://arxiv.org/abs/2304.08485)
- [Whisper Paper](https://arxiv.org/abs/2212.04356)
- [OpenAI Vision Guide](https://platform.openai.com/docs/guides/vision)
- [Gemini Multimodal Docs](https://ai.google.dev/gemini-api/docs/vision)

---

## Week 3: LLM APIs, Fine-Tuning and Inference

**Detailed guide:** [Week 3 — LLM APIs, Fine-Tuning & Inference Optimisation](week-3-llm-apis-finetuning-inference.md)

**Why this week:** this is where you learn the levers you actually pull at work: API features (structured outputs, tool calling, caching), when to fine-tune, how to make inference cheap (quantisation, batching, caching), and how to serve models behind a gateway.

### Day 15 — OpenAI & Anthropic API Mastery
**Key idea:** Provider APIs are stateless: you send the whole conversation each call, so context management, token budgeting, and caching are your responsibility. Structured outputs and tool calling turn free text into typed contracts your code can rely on, and prompt caching makes long shared prefixes much cheaper.

**Topics (8 hrs):**
- OpenAI Chat Completions: messages array, roles, system prompt design, multi-turn management
- Streaming: server-sent events, delta chunk format, handling tool calls in stream
- Structured outputs: response_format with JSON schema, strict mode, required vs. optional fields
- Function calling: tools array schema, tool_choice parameter, parallel tool calls, tool result injection
- Batch API: async batch jobs at a discount (50% at the time of writing), up to 24-hour turnaround — good for evals and backfills, wrong for interactive traffic
- Responses API: OpenAI's newer stateful-optional API with built-in tools (file search, web search, code interpreter); the older Assistants API (threads, runs, polling) is deprecated in its favour
- Token counting with tiktoken: cost estimation, context window budget management
- Reasoning models (OpenAI o-series and successors): reasoning effort setting, hidden reasoning tokens billed as output, when reasoning models outperform standard models
- Anthropic Messages API: content blocks, multi-turn history, streaming, stop_sequences
- Claude extended thinking: budget_tokens, thinking content blocks, when to enable
- Anthropic prompt caching: cache_control breakpoints, TTL 5 min (default) / 1 hr (extended), measuring cache hit ratio
- **Lab:** Build a streaming multi-tool chat client with token budget tracking, cost dashboard, and automatic model routing (large model for hard requests, small model for simple ones, with fallback on errors)

**Resources:**
- [OpenAI API Reference](https://platform.openai.com/docs/api-reference)
- [OpenAI Cookbook](https://cookbook.openai.com/)
- [Anthropic API Docs](https://docs.anthropic.com/en/api/getting-started)
- [OpenAI Structured Outputs](https://platform.openai.com/docs/guides/structured-outputs)
- [Anthropic Prompt Caching](https://docs.anthropic.com/en/docs/build-with-claude/prompt-caching)

---

### Day 16 — Embeddings, Semantic Search & Vector Databases
**Key idea:** Dense embeddings capture meaning; sparse methods like BM25 capture exact terms such as error codes and product names. Production retrieval combines both, uses an approximate nearest neighbour index that trades a little recall for large speedups, and reranks the top candidates with a slower cross-encoder.

**Topics (8 hrs):**
- Bi-encoder vs. cross-encoder: latency/accuracy trade-off for retrieval pipelines
- Top embedding models: text-embedding-3-large, voyage-3-large, nomic-embed-text, bge-m3, e5-mistral-7b
- Matryoshka embeddings: variable-dimension truncation, storage optimisation
- Sparse embeddings: SPLADE, BM25 — term weighting, IDF, importance
- Hybrid search: dense + sparse fusion, Reciprocal Rank Fusion (RRF), weighted hybrid
- Vector database deep dives:
  - **Qdrant**: named vectors, payload indexing, sparse+dense hybrid, scalar quantisation, binary quantisation
  - **Pinecone**: serverless vs. pod architecture, namespaces, metadata filtering, sparse-dense
  - **Weaviate**: modules system, generative search, multi-tenancy, HNSW configuration
  - **pgvector**: HNSW vs. IVFFlat indexes, PostgreSQL ecosystem, pgvectorscale
  - **Chroma**: local dev, embedded mode, collections, persistent client
- FAISS internals: Flat (brute force), IVF (inverted file), PQ (product quantisation), HNSW graph structure
- ANN benchmarks: recall@k vs. QPS trade-offs — ann-benchmarks.com
- Re-ranking: Cohere Rerank 3, bge-reranker-v2-m3, cross-encoder latency vs. retrieval gain
- Embedding quantisation: scalar, binary — storage vs. recall impact
- **Lab:** Build hybrid search over a Wikipedia subset using Qdrant + SPLADE + bge-m3; compare: sparse only, dense only, hybrid + rerank; measure NDCG@10

**Resources:**
- [Sentence Transformers Docs](https://www.sbert.net/)
- [Qdrant Documentation](https://qdrant.tech/documentation/)
- [FAISS GitHub](https://github.com/facebookresearch/faiss)
- [ANN Benchmarks](https://ann-benchmarks.com/)
- [Matryoshka Representation Learning Paper](https://arxiv.org/abs/2205.13147)

---

### Day 17 — Fine-Tuning: SFT, LoRA & QLoRA
**Key idea:** Fine-tune to change behaviour or format, use RAG to add knowledge. LoRA freezes the base weights and trains a small low-rank adapter, and QLoRA additionally stores the frozen base in 4-bit, which is what makes tuning a 7-8B model on a single consumer GPU feasible.

**Topics (8 hrs):**
- Decision framework: when to fine-tune vs. RAG vs. few-shot vs. system prompt
- Full fine-tuning: GPU memory requirements, gradient checkpointing, FSDP
- PEFT overview: LoRA, QLoRA, IA3, prefix tuning, prompt tuning — comparison on memory / quality / speed
- LoRA in depth: low-rank decomposition W = W0 + BA, rank r, alpha scaling, target modules (q_proj, v_proj, k_proj, o_proj, gate_proj, up_proj, down_proj)
- QLoRA: NF4 quantisation (normal float 4-bit), double quantisation, paged AdamW — memory math for 7B model
- Instruction tuning datasets: OpenHermes 2.5, Magpie, Evol-Instruct, Orca, WizardLM
- Hugging Face TRL: SFTTrainer, DataCollatorForCompletionOnlyLM, chat template, packing
- Unsloth: 2x speed-up mechanism, Flash Attention 2, memory-efficient kernels
- Key hyperparameters: rank r (4, 8, 16, 32, 64), alpha, lora_dropout, target_modules, lr, batch_size, epochs, warmup_ratio
- Evaluation during fine-tuning: train vs. eval loss, perplexity, task-specific metrics
- Adapter merging: linear merge, SLERP, TIES, DARE — when to use each
- Pushing to Hub: model cards, metadata, safetensors format, quantised variants
- **Lab:** QLoRA fine-tune LLaMA 3.1 8B on OpenHermes using Unsloth; compare r=8 vs r=16 vs r=64 on a held-out eval set; push best adapter to HuggingFace Hub

**Resources:**
- [LoRA Paper](https://arxiv.org/abs/2106.09685)
- [QLoRA Paper](https://arxiv.org/abs/2305.14314)
- [Hugging Face TRL Docs](https://huggingface.co/docs/trl/index)
- [Unsloth GitHub](https://github.com/unslothai/unsloth)
- [Hugging Face PEFT Docs](https://huggingface.co/docs/peft)

---

### Day 18 — Fine-Tuning: RLHF, DPO, GRPO & Alignment
**Key idea:** Preference tuning teaches the model which of two answers humans prefer. RLHF trains a reward model then optimises against it with PPO under a KL penalty; DPO skips the reward model by optimising a closed-form loss directly on chosen/rejected pairs; GRPO replaces PPO's value network with a group-average baseline.

**Topics (8 hrs):**
- RLHF full pipeline: SFT → Reward Model → PPO — data requirements, compute, risks
- Reward model training: Bradley-Terry preference model, pairwise ranking loss, score calibration
- PPO in LLM context: reference policy (frozen SFT), KL penalty coefficient, reward normalisation, clipping epsilon
- DPO (Direct Preference Optimization): mathematical derivation from RLHF objective, chosen/rejected pair format, implicit reward
- IPO (Identity Preference Optimization): adds a regularised objective so the policy does not overfit when preferences are near-deterministic (a known DPO failure mode)
- KTO (Kahneman-Tversky Optimization): utility theory framing, unpaired preferences
- GRPO (Group Relative Policy Optimization): group baseline instead of critic, used in DeepSeek-R1
- Constitutional AI: critique-revision loop, RLAIF (model grades itself), scalable oversight
- Rejection sampling fine-tuning: simple baseline, when it works
- Preference datasets: Anthropic HH-RLHF, UltraFeedback, Nectar, HelpSteer2
- Catastrophic forgetting mitigation: EWC, replay buffers, LoRA as natural regulariser
- **Lab:** Train a DPO model on UltraFeedback using TRL DPOTrainer; compare outputs vs. SFT base on AlpacaEval benchmark

**Resources:**
- [InstructGPT — RLHF Paper](https://arxiv.org/abs/2203.02155)
- [DPO Paper](https://arxiv.org/abs/2305.18290)
- [GRPO / DeepSeek-R1 Paper](https://arxiv.org/abs/2501.12948)
- [Constitutional AI Paper](https://arxiv.org/abs/2212.08073)
- [TRL DPO Trainer Docs](https://huggingface.co/docs/trl/dpo_trainer)

---

### Day 19 — LLM Inference Optimisation
**Key idea:** Autoregressive decoding is usually memory-bandwidth bound, not compute bound: each step reads all weights to produce one token. Quantisation shrinks what must be read, batching amortises each read over many requests, PagedAttention stops the KV cache from wasting memory, and speculative decoding verifies several draft tokens per expensive forward pass.

**Topics (8 hrs):**
- Floating point formats: FP32, FP16, BF16, FP8, INT8, INT4 — numeric range, precision, training vs. inference
- Post-training quantisation (PTQ): GPTQ — block-wise OBQ, Hessian-based weight quantisation
- AWQ (Activation-aware Weight Quantization): activation magnitude guided channel scaling, preserve salient weights
- GGUF: k-quants (Q4_K_M, Q5_K_S, Q6_K), llama.cpp integration, quality vs. size table
- KV cache quantisation: INT8 KV, grouped-query attention reducing KV cache size
- Speculative decoding: draft model selection criteria, token acceptance probability, speedup derivation
- PagedAttention (vLLM): virtual memory blocks for KV cache, zero wasted memory, reference counting
- Continuous batching: iteration-level scheduling, preemption, recomputation vs. swap
- Tensor parallelism for inference: column-row split of weight matrices across GPUs
- Prefix caching: radix tree attention, matching prompt prefixes, throughput improvement
- Structured output decoding: grammar-constrained generation, finite state machine, Outlines library
- **Lab:** Benchmark LLaMA 3.1 8B: compare vLLM vs. TGI vs. Ollama throughput/latency; compare GPTQ-4bit vs. AWQ-4bit vs. BF16 on quality metrics

**Resources:**
- [vLLM / PagedAttention Paper](https://arxiv.org/abs/2309.06180)
- [GPTQ Paper](https://arxiv.org/abs/2210.17323)
- [AWQ Paper](https://arxiv.org/abs/2306.00978)
- [Speculative Decoding Paper](https://arxiv.org/abs/2211.17192)
- [vLLM Documentation](https://docs.vllm.ai/)

---

### Day 20 — LLM Serving, Deployment & MLOps
**Key idea:** Serving LLMs is a normal backend problem with expensive, stateful workers. Put a gateway in front for auth, routing, fallbacks, rate limits, and cost tracking; expose an OpenAI-compatible API so clients do not care which model is behind it; gate deploys on evals, not just health checks.

**Topics (8 hrs):**
- Serving framework comparison: vLLM, TGI, Ollama, LMDeploy, llama.cpp server — features matrix
- OpenAI-compatible API endpoints: vLLM and LMDeploy as drop-in replacements
- LiteLLM proxy: unified gateway for 100+ models, load balancing, fallbacks, retry, cost tracking
- API gateway patterns: token bucket rate limiting, sliding window, per-user quotas
- Authentication: API keys, JWT with FastAPI, per-key usage tracking
- Containerisation: multi-stage Dockerfiles, CUDA base images, NVIDIA container toolkit
- Kubernetes for LLMs: GPU node pools, resource limits, tolerations, HPA with custom metrics
- Cloud deployment options: AWS Bedrock, Vertex AI, Azure OpenAI, Together.ai, Groq, Fireworks
- Model registries: MLflow Model Registry, HuggingFace Hub, private GCS/S3 buckets
- CI/CD for LLMs: automated eval gates, shadow deployments, canary rollouts, blue-green
- Cost monitoring: per-request token tracking, cost anomaly detection, budget alerts
- **Lab:** Deploy vLLM behind a LiteLLM proxy in Docker; implement per-user rate limiting + cost tracking; set up a Grafana cost dashboard

**Resources:**
- [vLLM Production Guide](https://docs.vllm.ai/en/latest/serving/deploying_with_docker.html)
- [LiteLLM Proxy Docs](https://docs.litellm.ai/docs/proxy/quick_start)
- [TGI Docs](https://huggingface.co/docs/text-generation-inference/)
- [MLflow Model Registry](https://mlflow.org/docs/latest/model-registry.html)

---

### Day 21 — Prompt Engineering & Structured Output Engineering
**Key idea:** A prompt is an interface specification. Clear instructions, a few well-chosen examples, and an explicit output schema beat clever phrasing; sampling several reasoning paths and voting trades cost for accuracy; and any text the model reads from tools or documents is untrusted input that can carry prompt injection.

**Topics (8 hrs):**
- Prompt anatomy: system context, task instructions, examples, constraints, output format
- Zero-shot, few-shot — example selection: similar, diverse, hard, retrieval-augmented
- Chain-of-Thought: standard CoT, zero-shot CoT, auto-CoT, multimodal CoT
- Tree of Thoughts: BFS/DFS exploration, evaluation function, backtracking
- Self-consistency: multiple CoT samples + majority voting — pass@1 vs. majority@k
- Least-to-most prompting: decompose complex task into subtasks, solve sequentially
- Step-back prompting: first abstract principle → then specific answer
- ReAct: Thought/Action/Observation loop, termination condition
- Metacognitive prompting: ask model to estimate its own confidence and check reasoning
- Structured output engineering: Pydantic models, instructor library, Outlines grammar constraints
- JSON schema design for LLM outputs: required fields, enum, nested objects, descriptions
- Prompt injection: direct (user), indirect (tool output / retrieved doc) — detection and defences
- Prompt versioning: Promptfoo testing CI, LangSmith prompt hub, semantic diff
- **Lab:** Implement self-consistency CoT for MATH benchmark; compare pass@1 vs. majority@16; add Pydantic output schemas to 3 different tasks; test prompt injection attacks and mitigations

**Resources:**
- [Prompt Engineering Guide](https://www.promptingguide.ai/)
- [Chain-of-Thought Paper](https://arxiv.org/abs/2201.11903)
- [Tree of Thoughts Paper](https://arxiv.org/abs/2305.10601)
- [Self-Consistency Paper](https://arxiv.org/abs/2203.11171)
- [Instructor Library](https://python.useinstructor.com/)
- [Outlines — Structured Generation](https://github.com/dottxt-ai/outlines)

---

## Week 4: Agent Architecture, Tools, Memory and RAG

**Detailed guide:** [Week 4 — AI Agents: Core Architecture & Implementation](week-4-ai-agents-core-architecture.md)

**Why this week:** an agent is a loop around a model that reads state, picks a tool, observes the result, and decides whether to stop. Most agent failures are systems failures (unbounded loops, bad tool schemas, lost state, poisoned context), so this week builds the loop by hand first and only then adopts frameworks.

### Day 22 — Agent Fundamentals & Architecture Patterns
**Key idea:** An agent is a loop: the model reads state, chooses an action, a tool runs, and the observation is appended until a stop condition fires. ReAct interleaves thinking and acting step by step; Plan-and-Execute plans first, which is cheaper and more predictable for long tasks. Every loop needs hard limits on steps, time, and cost.

**Topics (8 hrs):**
- Agent definition: LLM + memory + tools + action loop — components in detail
- Cognitive architecture: perception (input parsing) → world model (state) → planning → execution → reflection
- Architecture patterns:
  - **ReAct**: Thought → Action → Observation loop, trace format, termination
  - **Plan-and-Execute**: LLM planner creates step list → executor runs each step — better for long tasks
  - **Reflexion**: episodic memory + verbal self-reflection after failure, verbal reinforcement learning
  - **LATS (Language Agent Tree Search)**: MCTS adaptation, UCT selection, LLM as generator + evaluator
  - **Voyager**: skill library accumulation, automatic curriculum, iterative self-prompting
- Agent state: ephemeral (in-context) vs. persistent (Redis, DB) state management
- Control flow patterns: linear, DAG, cyclic loops, conditional branching
- Stopping criteria: max steps, goal check function, budget exhaustion, human interrupt
- Agent failure taxonomy: hallucinated tool calls, infinite loops, over-planning, context overflow, tool errors
- Agent loop implementation from scratch in pure Python (no frameworks)
- **Lab:** Build ReAct from scratch (no LangChain); build Plan-and-Execute from scratch; compare both on 10 hand-crafted tasks; analyse failure modes

**Resources:**
- [ReAct Paper](https://arxiv.org/abs/2210.03629)
- [Reflexion Paper](https://arxiv.org/abs/2303.11366)
- [LATS Paper](https://arxiv.org/abs/2310.04406)
- [Cognitive Architectures for LLM Agents Survey](https://arxiv.org/abs/2309.02427)
- [Voyager Paper](https://arxiv.org/abs/2305.16291)

---

### Day 23 — Tool Use & Function Calling (Deep Dive)
**Key idea:** The model never executes tools; it emits a structured request that your code validates and runs. Tool names and descriptions are effectively prompts, so they drive selection accuracy, and tool inputs are attacker-controllable, so validate, sandbox, and authorise them like any public API input.

**Topics (8 hrs):**
- Tool schema design: name, description quality (affects selection accuracy), parameters (JSON Schema)
- OpenAI tool calling: tools array, tool_choice (auto/required/none/specific), parallel_tool_calls flag
- Parallel tool calls: when the model issues multiple simultaneously, merging tool results
- Anthropic tool use: tools array with input_schema, tool_result content blocks, multi-turn loops
- Gemini function calling: function_declarations, FUNCTION_CALLING vs. AUTO mode
- Tool categories and implementations:
  - Web search: Brave Search API, Tavily, Serper — parsing, snippet vs. full content
  - Code execution: E2B (managed sandboxes), Modal (serverless), Docker (self-hosted) — security models
  - Database: nl-to-SQL generation, schema injection, result formatting, SQLAlchemy
  - File I/O: read, write, list, search — path safety, sandboxing
  - External APIs: authentication patterns, pagination, error handling
- Computer use (Anthropic): screenshot → bounding box → action (click/type/scroll/key)
- Tool error handling: inject error as observation, retry with clarification, graceful fallback
- Tool call observability: log all inputs + outputs, cost per tool, latency per tool, error rate
- Security: input sanitisation, SQL injection prevention, path traversal prevention, rate limits
- **Lab:** Build a research agent with web search + code execution + Wikipedia + file tools; handle all error cases gracefully; add cost tracking per tool call

**Resources:**
- [OpenAI Function Calling Docs](https://platform.openai.com/docs/guides/function-calling)
- [Anthropic Tool Use Docs](https://docs.anthropic.com/en/docs/build-with-claude/tool-use)
- [Toolformer Paper](https://arxiv.org/abs/2302.04761)
- [E2B Code Interpreter Docs](https://e2b.dev/docs)
- [Anthropic Computer Use Docs](https://docs.anthropic.com/en/docs/build-with-claude/computer-use)

---

### Day 24 — Agent Memory Systems
**Key idea:** The context window is working memory and it is small and expensive. Long-term memory is a write path (extract and store facts), a read path (retrieve by relevance, recency, importance), and an update path (resolve contradictions). Most memory bugs are stale or conflicting facts, not retrieval misses.

**Topics (8 hrs):**
- Memory taxonomy:
  - **In-context (working memory)**: token budget management, sliding window, selective truncation, summarisation triggers
  - **Episodic memory**: conversation summaries, key event extraction, timestamped storage and retrieval
  - **Semantic memory**: facts and world knowledge in vector store, entity-centric records
  - **Procedural memory**: learned skills, tool usage patterns, cached few-shot examples
- Memory operations: read (retrieval), write (insertion/upsert), update (contradiction resolution), forget (pruning old memories)
- Context window management: when to summarise, importance scoring, hierarchical summarisation
- MemGPT / Letta architecture: main context + archival storage, memory editing functions as tools, paging metaphor
- mem0 architecture: LLM-based extraction → entity graph → contradiction detection → semantic search
- Zep: temporal knowledge graph, entity resolution, fact extraction, session-scoped memories
- Generative Agents (Park et al.): importance scoring (LLM-rated), recency decay, relevance — weighted retrieval
- Cross-session personalisation: user profile persistence, preference learning across sessions
- **Lab:** Implement a 3-tier memory agent (in-context + episodic with mem0 + semantic with Qdrant); test across 5 multi-session conversations; measure recall accuracy

**Resources:**
- [MemGPT Paper](https://arxiv.org/abs/2310.08560)
- [Generative Agents Paper](https://arxiv.org/abs/2304.03442)
- [mem0 Docs](https://docs.mem0.ai/)
- [Zep Docs](https://docs.getzep.com/)
- [Letta Docs](https://docs.letta.com/)

---

### Day 25 — LangGraph: Stateful Agent Workflows
**Key idea:** LangGraph models an agent as a state machine: nodes update a typed state, edges (possibly conditional) choose the next node, and a checkpointer persists state after each step. Persistence is what makes resumable runs, human approval pauses, and time-travel debugging possible.

**Topics (8 hrs):**
- LangGraph core: StateGraph, nodes (functions/LLMs), edges, conditional edges, END
- State schema design: TypedDict, Annotated with reducer functions (operator.add for message lists)
- Cyclic graphs for agent loops: max_iterations guard, convergence detection
- Checkpointing: SqliteSaver, PostgresSaver — how state is serialised and restored
- Time travel: replay from checkpoint ID, branch at historical state, fork agent runs
- Streaming: stream_mode="values" vs "updates" vs "debug"; streaming tool call deltas
- Human-in-the-loop: interrupt_before node, interrupt_after node, update_state for human edits
- Subgraphs: composing complex agents from reusable graph components, input/output schema mapping
- Parallel execution: Send API for map-reduce, fan-out/fan-in patterns
- Multi-agent with LangGraph: supervisor graph spawning worker subgraphs
- LangGraph Platform: managed deployment, cron jobs, webhooks, horizontal scaling
- LangSmith: full LangGraph trace visibility, evaluation runs on checkpointed states
- **Lab:** Build a research-write-review agent pipeline with LangGraph: research node → plan node → write node → human review interrupt → refine loop; deploy with LangSmith tracing

**Resources:**
- [LangGraph Documentation](https://langchain-ai.github.io/langgraph/)
- [LangGraph Conceptual Guides](https://langchain-ai.github.io/langgraph/concepts/)
- [LangGraph How-To Guides](https://langchain-ai.github.io/langgraph/how-tos/)
- [LangSmith Docs](https://docs.smith.langchain.com/)

---

### Day 26 — MCP, OpenAI Agents SDK & Agent Protocols
**Key idea:** MCP standardises how an application exposes tools, resources, and prompts to any compatible model client, so integrations are written once rather than per framework. It is a transport and schema contract, not a security boundary: authorisation and trust in tool output remain your job.

**Topics (8 hrs):**
- MCP (Model Context Protocol) architecture: hosts, clients, servers, transports (stdio and Streamable HTTP; the older HTTP+SSE transport is deprecated)
- MCP primitives:
  - **Tools**: JSON Schema params, annotations (readOnlyHint, destructiveHint, idempotentHint, openWorldHint — hints, not enforcement), progress tokens, cancellation
  - **Resources**: URI-addressable content, subscriptions, list_changed notifications
  - **Prompts**: argument templates, embedded resources, dynamic construction
  - **Sampling**: server-initiated LLM calls — enables agentic tool servers
- Building MCP server in Python: FastMCP, @mcp.tool decorator, @mcp.resource, context injection
- Building MCP server in TypeScript: MCP SDK, zod schemas, server transport setup
- MCP security: OAuth 2.1-based authorization for remote servers, per-tool authorization scopes, prompt injection via tool and resource content, untrusted third-party servers
- MCP ecosystem: Claude Desktop, Cursor, Zed, VS Code GitHub Copilot — client configuration
- Popular MCP servers: filesystem, GitHub, Slack, PostgreSQL, Brave Search, Puppeteer/Playwright
- OpenAI Agents SDK: Agent class, tool registration, handoffs between agents, guardrails hooks, tracing
- A2A (Agent-to-Agent) Protocol by Google: agent cards (capabilities declaration), task lifecycle (submitted → working → completed/failed)
- Protocol comparison: MCP vs. function calling vs. LangChain tools vs. A2A — strengths and use cases
- **Lab:** Build a custom MCP server (DB query + file read + web search tools); connect to Claude Desktop; also connect via custom Python MCP client in LangGraph

**Resources:**
- [MCP Official Docs](https://modelcontextprotocol.io/introduction)
- [MCP Python SDK](https://github.com/modelcontextprotocol/python-sdk)
- [MCP TypeScript SDK](https://github.com/modelcontextprotocol/typescript-sdk)
- [OpenAI Agents SDK Docs](https://openai.github.io/openai-agents-python/)
- [Awesome MCP Servers](https://github.com/punkpeye/awesome-mcp-servers)

---

### Day 27 — RAG Systems & Agentic RAG
**Key idea:** RAG quality is mostly retrieval quality. Chunking, metadata, hybrid search, and reranking decide whether the right passage reaches the model; agentic RAG adds decisions about whether to retrieve, how to rewrite the query, and when to fall back. Evaluate retrieval and generation separately.

**Topics (8 hrs):**
- RAG pipeline anatomy: load → parse → chunk → embed → store → retrieve → augment → generate
- Chunking strategies: fixed-size, recursive character, semantic (split on embedding similarity), parent-document retriever, late chunking (post-encode chunking)
- Metadata enrichment: inject titles, section headers, doc type, date — enable metadata filtering
- Naive RAG failure modes: retrieval failures, irrelevant context in prompt, lost-in-the-middle degradation
- Advanced RAG techniques:
  - **HyDE**: generate hypothetical answer → embed → retrieve documents similar to hypothetical answer
  - **Multi-query**: N rephrased queries → retrieve + RRF deduplicate → larger context set
  - **Step-back prompting**: abstract question → retrieve general principle → answer specific question
  - **Contextual compression**: LLM extracts relevant passage from each chunk before injecting
  - **Fusion retrieval**: BM25 + dense hybrid with RRF
- Agentic RAG:
  - **Self-querying**: LLM generates structured metadata filters (date range, category, author)
  - **CRAG**: retrieval evaluator grades docs → if irrelevant trigger web search fallback
  - **Self-RAG**: retrieve/no-retrieve decision token, relevance critique token, support critique token
  - **Adaptive RAG**: route query to no-RAG / single-step RAG / iterative multi-step RAG
- GraphRAG: entity extraction → knowledge graph construction → community detection → community summaries → global query synthesis
- RAG evaluation: RAGAs metrics — faithfulness, answer relevance, context precision, context recall
- **Lab:** Build a Self-RAG pipeline on a technical document corpus (200 docs); compare: naive, HyDE, Self-RAG on RAGAs metrics; add a corrective fallback to Brave Search

**Resources:**
- [Self-RAG Paper](https://arxiv.org/abs/2310.11511)
- [CRAG Paper](https://arxiv.org/abs/2401.15884)
- [GraphRAG — Microsoft](https://github.com/microsoft/graphrag)
- [RAGAs Framework](https://github.com/explodinggradients/ragas)
- [LlamaIndex RAG Guide](https://docs.llamaindex.ai/en/stable/use_cases/q_and_a/)

---

## Week 5: Multi-Agent, Evaluation and Production

**Detailed guide:** [Week 5 — Multi-Agent Systems, Evaluation & Production](week-5-multi-agent-evaluation-production.md)

**Why this week:** a demo agent becomes a product only when you can measure it, observe it, constrain it, and recover from its failures. Your distributed-systems background matters most here: tracing, budgets, retries, isolation, and release gating apply directly.

### Day 28 — Multi-Agent Frameworks
**Key idea:** Use multiple agents only when the task decomposes into roles with different tools, prompts, or models; otherwise one agent with good tools is cheaper and easier to debug. The orchestrator-worker pattern dominates in practice because it keeps control flow and budgets in one place.

**Topics (8 hrs):**
- Multi-agent design patterns:
  - **Orchestrator-worker**: central planner delegates specialised subtasks to agents
  - **Peer-to-peer**: agents communicate directly with no central coordinator
  - **Hierarchical**: multi-level delegation — manager → team lead → worker
  - **Blackboard**: shared state object that agents read/write asynchronously
  - **Pipeline**: sequential agent chain, output of one is input of next
- AutoGen v0.4 deep dive: actor model, async message passing, event-driven agents, distributed runtime (Core) with the higher-level AgentChat API on top
- AutoGen patterns: AgentChat AssistantAgent, UserProxyAgent, RoundRobinGroupChat, SelectorGroupChat, termination conditions (ConversableAgent/GroupChatManager are the older v0.2 API)
- CrewAI deep dive: Crew, Agent (role/goal/backstory/tools), Task (expected_output, context), Process (sequential/hierarchical)
- OpenAI Swarm: experimental, educational framework for handoffs and shared context_variables — superseded by the OpenAI Agents SDK, which keeps the handoff concept
- Semantic Kernel: Kernel, plugins (functions), automatic function calling (which replaced the older Stepwise/Handlebars planners), agent framework, memory connectors
- Shared state management: Redis for inter-agent coordination, optimistic locking, conflict resolution
- Task decomposition: dependency graphs, parallelisable vs. sequential subtasks
- Failure handling: agent timeout with dead letter queue, partial result recovery, retry orchestration
- Cost management: model tiering per agent type (strong model for planner, weak for subtasks), per-agent budgets
- **Lab:** Build a 3-agent CrewAI pipeline (researcher + data analyst + report writer) for automated competitive analysis; measure quality and cost

**Resources:**
- [AutoGen Paper](https://arxiv.org/abs/2308.08155)
- [AutoGen Docs](https://microsoft.github.io/autogen/)
- [CrewAI Docs](https://docs.crewai.com/)
- [OpenAI Swarm GitHub](https://github.com/openai/swarm)
- [Semantic Kernel Docs](https://learn.microsoft.com/en-us/semantic-kernel/overview/)

---

### Day 29 — Agent Evaluation & Testing
**Key idea:** Agents are non-deterministic, so you evaluate distributions, not single runs. Combine outcome checks (did the task succeed), trajectory checks (were the steps sensible and efficient), and LLM-as-judge scoring calibrated against human labels, and run the suite in CI against a versioned golden dataset.

**Topics (8 hrs):**
- Evaluation dimensions for agents: task completion rate, trajectory quality, tool efficiency, safety, cost
- LLM-as-judge: designing evaluation rubrics, pairwise comparison prompts, calibration against human judgement
- Trajectory evaluation: optimal path analysis, unnecessary tool calls, step correctness
- Agent benchmarks in depth:
  - **GAIA**: multi-step reasoning with file attachments, 3 difficulty levels, tool use required
  - **SWE-bench** / **SWE-bench Verified**: resolve real GitHub issues in Python repos, test suite pass
  - **AgentBench**: OS shell, web browser, DB, knowledge graph, lateral thinking tasks
  - **WebArena**: web automation on realistic sites (shopping, GitLab, Reddit, CMS)
  - **WorkArena**: enterprise app automation (ServiceNow), realistic business workflows
  - **OSWorld**: desktop GUI tasks — cross-platform computer use evaluation
- Unit testing agents: mock tool clients, deterministic seeds, snapshot comparison of traces
- Property-based testing with Hypothesis: edge case generation for tool inputs
- Regression testing: golden dataset maintenance, CI pipeline integration, score thresholds
- Evaluation platforms: DeepEval, Braintrust, Promptfoo, Langfuse experiments
- Red teaming agents: adversarial task inputs, tool abuse patterns, prompt injection via tool output
- **Lab:** Set up automated eval pipeline for an agent using DeepEval + LangSmith; run on GAIA Level 1 subset (20 tasks); analyse failure modes systematically

**Resources:**
- [GAIA Benchmark Paper](https://arxiv.org/abs/2311.12983)
- [SWE-bench Paper](https://arxiv.org/abs/2310.06770)
- [AgentBench Paper](https://arxiv.org/abs/2308.03688)
- [DeepEval Docs](https://docs.confident-ai.com/)
- [Braintrust Eval](https://www.braintrust.dev/)

---

### Day 30 — Agent Observability & Production Monitoring
**Key idea:** Classic APM tells you a request was slow; LLM observability tells you which step, prompt, tool call, or retrieved chunk caused a wrong answer. Trace every model and tool call as nested spans with token counts and cost, and alert on quality and cost signals as well as latency and errors.

**Topics (8 hrs):**
- Observability gap: why Datadog/New Relic are insufficient — need semantic, multi-hop trace understanding
- OpenTelemetry for LLMs: Gen AI semantic conventions, span kinds (client/server), attributes (model, token counts), events
- Distributed tracing for agents: trace propagation across tool calls, sub-agents, async steps
- Langfuse deep dive: SDK tracing (Python/TS), decorator-based tracing, async support, manual span creation, metadata and tags
- Langfuse features: online evaluation pipeline, dataset management, experiment comparison, cost tracking by model/user/session
- LangSmith: automatic LangChain/LangGraph tracing, custom run creation, annotation queues, evaluation runs
- Arize Phoenix: embedding drift detection, hallucination evaluation, span-level retrieval analysis, clusters
- Key agent metrics: TTFT (time to first token), end-to-end latency, tool call success rate, task completion rate, cost/session, refusal rate, escalation rate
- Alerting strategy: latency regression alerts, error rate spikes, unexpected tool call patterns, budget breach
- Grafana dashboards: Prometheus metrics for throughput, GPU utilisation, queue depth
- Structured logging schema: session_id, user_id, trace_id, model, tool_chain array, final_status, total_tokens, total_cost
- **Lab:** Instrument a LangGraph agent with Langfuse tracing; build a Grafana + Prometheus dashboard for key agent metrics; set up cost anomaly alerts

**Resources:**
- [Langfuse Docs](https://langfuse.com/docs)
- [LangSmith Docs](https://docs.smith.langchain.com/)
- [Arize Phoenix Docs](https://docs.arize.com/phoenix)
- [OTel Gen AI Conventions](https://opentelemetry.io/docs/specs/semconv/gen-ai/)
- [OpenLLMetry](https://github.com/traceloop/openllmetry)

---

### Day 31 — LLM Safety, Guardrails & Responsible AI
**Key idea:** Safety is defence in depth: filter inputs, constrain tools with least privilege, check outputs, and keep a human approval step for irreversible actions. No single classifier stops prompt injection, so design so that a compromised model step cannot cause serious harm on its own.

**Topics (8 hrs):**
- Hallucination taxonomy: closed-domain (contradicts provided context) vs. open-domain (unverifiable claims)
- Grounding strategies: citations with source URLs, inline attribution, RAG-grounded generation, confidence elicitation
- Input guardrails: PII detection (Microsoft Presidio), prompt injection detection, topic classifier, toxicity
- Output guardrails: factuality checker, policy compliance, hallucination detector, refusal classifier
- Guardrails frameworks:
  - **NeMo Guardrails**: Colang language for dialog flow, input/output/dialog rails, canonical forms
  - **Guardrails AI**: validator library, hub validators, async validation, streaming support
  - **LlamaGuard 3**: 8B safety model, multi-category classification, fine-tunable
  - **Llama Guard 3 Vision**: multimodal safety
- Jailbreaking attack types: role injection, many-shot jailbreaking, GCG adversarial suffixes, multi-turn erosion
- Prompt injection in agents: direct (user prompt) and indirect (tool output, retrieved docs) — real-world examples
- Reward hacking and Goodhart's Law in RLHF — why the reward model diverges from intent
- Red teaming methodology: threat modelling, attack categories, automated red teaming with Garak
- Responsible AI frameworks: NIST AI RMF risk categories, EU AI Act risk tiers (unacceptable / high / limited / minimal)
- Bias and fairness: demographic parity, equalized odds, counterfactual fairness, SHAP bias analysis
- **Lab:** Add NeMo Guardrails + LlamaGuard 3 to a customer-facing agent; run Garak red teaming; document top-5 vulnerabilities and mitigations

**Resources:**
- [LlamaGuard Paper](https://arxiv.org/abs/2312.06674)
- [NeMo Guardrails GitHub](https://github.com/NVIDIA/NeMo-Guardrails)
- [Guardrails AI Docs](https://www.guardrailsai.com/docs)
- [OWASP LLM Top 10](https://owasp.org/www-project-top-10-for-large-language-model-applications/)
- [Garak Red Teaming Tool](https://github.com/NVIDIA/garak)
- [EU AI Act Overview](https://artificialintelligenceact.eu/)

---

### Day 32 — Production Agent System Design
**Key idea:** A production agent platform is a layered backend: auth, gateway, orchestration, tool execution, memory, and observability, each with its own scaling and failure story. Apply standard reliability patterns (timeouts, retries with jitter, circuit breakers, idempotent tool calls, per-tenant isolation) to every external call, including the model.

**Topics (8 hrs):**
- Full production architecture stack:
  - **Auth layer**: API keys + JWT + OAuth2, per-user rate limiting, RBAC for tool permissions
  - **Gateway layer**: LiteLLM proxy, model routing rules (complexity-based), fallback chains, cost caps per user
  - **Orchestration layer**: LangGraph server / OpenAI Agents SDK, stateful sessions with Redis checkpointing
  - **Tool execution layer**: sandboxed code (E2B), external API clients, DB adapters with connection pooling
  - **Memory layer**: Redis (short-term session state) + pgvector / Qdrant (long-term semantic memory)
  - **Observability layer**: Langfuse traces + Prometheus metrics + structured JSON logs
- Streaming architecture: SSE (server-sent events) for incremental agent output to browser/mobile clients
- WebSocket patterns: bidirectional communication for interactive agents, heartbeats, reconnection strategy
- Human-in-the-loop patterns: approval gates (LangGraph interrupt), async human tasks (Celery queue), escalation
- Session isolation in multi-tenant systems: per-user memory namespaces, context isolation
- Reliability: exponential backoff with jitter (tenacity), circuit breaker pattern, bulkhead isolation per user
- Graceful degradation: fallback to cheaper model, fallback to rule-based response, partial result return
- Cost optimisation: prompt caching (Anthropic + OpenAI), semantic result caching (Redis), model tiering
- Scaling: horizontal agent worker scaling, queue-based task distribution (Celery + Redis), autoscaling
- **Lab:** Design and partially build a multi-tenant agent API with streaming SSE, LiteLLM routing, Redis session state, and Langfuse observability; write architecture decision record (ADR)

**Resources:**
- [Designing ML Systems — Chip Huyen](https://www.oreilly.com/library/view/designing-machine-learning/9781098107956/)
- [LLM System Design Patterns — Eugene Yan](https://eugeneyan.com/writing/llm-patterns/)
- [FastAPI Advanced Docs](https://fastapi.tiangolo.com/advanced/)
- [Tenacity — Retry Library](https://tenacity.readthedocs.io/)

---

### Day 33 — Agentic Coding & SWE Agents
**Key idea:** Coding agents work because tests give a cheap, objective feedback signal. The biggest gains come from the agent-computer interface (good file viewing, search, and edit tools) and from tight generate-run-fix loops in a sandbox, more than from the choice of model alone.

**Topics (8 hrs):**
- Coding agent loop: generate → execute → observe test results → debug → iterate
- SWE-bench analysis: top systems (SWE-agent, Agentless, AutoCodeRover, OpenDevin), technique comparison
- SWE-agent design: Agent-Computer Interface (ACI), custom file viewer, search tool, linting integration
- OpenDevin / OpenHands: microagent delegation, isolated sandbox, runtime abstraction
- Aider: whole-file edits, architect/editor dual model mode, repo map for codebase navigation, auto-commit
- Repository understanding: tree-sitter AST parsing, symbol graphs, code embedding and semantic search
- Code execution safety: container isolation (gVisor/Firecracker), network restrictions, filesystem sandboxing
- Code review agents: diff parsing, static analysis tool integration (flake8, mypy, bandit), security scanning
- Test generation agents: coverage-guided test generation, mutation testing, property-based tests with Hypothesis
- Debug agents: traceback parsing, minimal reproduction case generation, hypothesis testing loop
- **Lab:** Build a mini SWE-agent with OpenAI Agents SDK that reads a GitHub issue, explores the codebase with tree-sitter, generates a fix, runs tests, and creates a PR diff

**Resources:**
- [SWE-bench Paper](https://arxiv.org/abs/2310.06770)
- [SWE-agent Paper](https://arxiv.org/abs/2405.15793)
- [OpenHands GitHub](https://github.com/All-Hands-AI/OpenHands)
- [Aider Docs](https://aider.chat/docs/usage/modes.html)
- [Tree-sitter Docs](https://tree-sitter.github.io/tree-sitter/)

---

### Day 34 — Browser & Computer Use Agents
**Key idea:** Browser agents can act on the DOM or accessibility tree (fast, precise, brittle to unusual markup) or on screenshots (general but slower and less precise). Reliability comes from small action spaces, explicit verification after each action, and treating every page as untrusted input.

**Topics (8 hrs):**
- Web automation approaches: Selenium, Playwright, CDP (Chrome DevTools Protocol) — trade-offs
- DOM-based vs. pixel-based action: accessibility tree (fast, robust) vs. screenshot (model-native)
- Browser agent frameworks: Browser-Use, Playwright MCP, Stagehand, Skyvern, Browserbase
- Anthropic Computer Use API: screenshot → action (click/type/scroll/key/wait/screenshot)
- Action space design: atomic actions, compound actions, error recovery actions
- Page understanding techniques: HTML DOM parsing, accessibility tree extraction, visual grounding (SoM)
- WebArena task breakdown: shopping site, GitLab, Reddit, CMS, mapping tasks — how top agents solve them
- Session management: cookie persistence, authentication state, multi-step login flows
- Parallelisation: concurrent browser sessions, proxy rotation, anti-bot detection handling
- CAPTCHA handling: detection, human fallback, skip-if-CAPTCHA strategy
- **Lab:** Build a web research agent using Browser-Use that navigates 5 sites, extracts structured data, and synthesises a competitive intelligence report; measure success rate on 20 tasks

**Resources:**
- [Browser-Use GitHub](https://github.com/browser-use/browser-use)
- [Anthropic Computer Use Docs](https://docs.anthropic.com/en/docs/build-with-claude/computer-use)
- [WebArena Paper](https://arxiv.org/abs/2307.13854)
- [Playwright MCP Server](https://github.com/microsoft/playwright-mcp)
- [Stagehand GitHub](https://github.com/browserbase/stagehand)

---

## Week 6: Advanced Topics and Capstone

**Detailed guide:** [Week 6 — Advanced Topics, Cutting-Edge Research & Capstone](week-6-advanced-topics-research-capstone.md)

**Why this week:** reasoning models, sparse experts, and long-context training are where the field is moving, and they change cost and latency trade-offs in production. The capstone forces you to integrate all six weeks into one system you can demo and defend in an interview.

### Day 35 — Reasoning Models & Test-Time Compute
**Key idea:** Reasoning models spend extra tokens thinking before answering, trading latency and cost for accuracy on multi-step problems. They are trained with reinforcement learning on tasks whose answers can be verified, and they pay off on math, planning, and debugging but are often wasteful for simple lookups or formatting.

**Topics (8 hrs):**
- Test-time compute scaling: why more inference compute → better outputs (DeepMind analysis)
- o1-style models: internal chain-of-thought trained with large-scale RL (OpenAI has not published full details); RL with verifiable rewards (RLVR) is the openly documented version of the idea
- Reasoning effort settings (low/medium/high): cost vs. quality curve analysis, multi-modal reasoning
- DeepSeek-R1: R1-Zero (pure GRPO RL from the base model) vs. R1 (cold-start SFT, then RL), distillation into 1.5B-70B dense models
- QwQ-32B: open reasoning model, competitive with R1 on benchmarks
- Reasoning failure modes: overthinking (longer != better), unfaithful reasoning (CoT doesn't reflect computation)
- When reasoning models win: multi-step math, complex planning, code debugging, competitive programming
- Cost analysis: reasoning tokens are billed as output and can multiply tokens per request many times over — when the ROI is justified
- Agents + reasoning models: a reasoning model as the planning node, a fast small model as the execution node — hybrid architecture
- Process Reward Models (PRM): step-level reward signals vs. outcome rewards, training from human step ratings
- Best-of-N sampling + verifier: generate N solutions → score with PRM → pick best
- **Lab:** Benchmark a hosted reasoning model vs. DeepSeek-R1-Distill-Qwen-7B vs. a standard non-reasoning model on MATH-500, HumanEval, and a multi-step planning task; analyse the cost/accuracy Pareto curve

**Resources:**
- [DeepSeek-R1 Paper](https://arxiv.org/abs/2501.12948)
- [Scaling LLM Test-Time Compute — DeepMind](https://arxiv.org/abs/2408.03314)
- [Process Reward Models Paper](https://arxiv.org/abs/2305.20050)
- [OpenAI o1 System Card](https://openai.com/index/openai-o1-system-card/)
- [QwQ Technical Report](https://arxiv.org/abs/2504.00043)

---

### Day 36 — MoE, State Space Models & Alternative Architectures
**Key idea:** MoE scales parameters without scaling per-token compute, at the cost of routing and load-balancing complexity and higher memory. State space models such as Mamba process sequences in linear time with a fixed-size state, which helps very long or streaming inputs; hybrids mix both to get attention's recall with SSM efficiency.

**Topics (8 hrs):**
- Mixture of Experts (MoE) fundamentals: gating network, top-k routing, expert capacity, token dropping
- Load balancing in MoE: auxiliary balancing loss, expert capacity factor, z-loss regularisation
- Switch Transformer: single expert per token, simplified gating, encoder-decoder at scale
- Mixtral 8x7B analysis: 2-expert routing per token, shared attention + separate FFN experts, 12.9B active params
- DeepSeek-V3 MoE: 256 fine-grained experts (8 active), auxiliary loss-free load balancing, node-limited routing
- Expert specialisation: what different experts learn, domain-specific routing patterns, expert collapse
- State Space Model (SSM) theory: continuous-time SSM equations, HiPPO matrix for memory, discretisation
- S4: structured state spaces, diagonal + low-rank (DPLR) representation, efficient FFT computation
- Mamba: selective SSM (input-dependent B, C, Delta), hardware-aware parallel scan, linear complexity
- Mamba-2: state space duality with multi-head attention, structured masked attention connection
- Jamba: Transformer + Mamba hybrid, attention every N layers, when hybrids help
- When SSMs beat attention: very long sequences (>100K), streaming, memory-constrained inference
- **Lab:** Run Mamba-2 and compare perplexity + throughput vs. same-size Transformer on long document tasks; analyse where each architecture succeeds

**Resources:**
- [Switch Transformer Paper](https://arxiv.org/abs/2101.03961)
- [Mixtral Paper](https://arxiv.org/abs/2401.04088)
- [Mamba Paper](https://arxiv.org/abs/2312.00752)
- [Mamba-2 Paper](https://arxiv.org/abs/2405.21060)
- [Jamba Paper](https://arxiv.org/abs/2403.19887)

---

### Day 37 — Distributed Training, Long Context & Pretraining at Scale
**Key idea:** When a model does not fit on one GPU you shard something: data (DP), parameters, gradients and optimizer state (FSDP/ZeRO), weight matrices (TP), or layers (PP). Each trades memory for communication. Long context adds the problem that attention cost grows quadratically, addressed by FlashAttention, RoPE scaling, and sequence parallelism.

**Topics (8 hrs):**
- Long context challenges: KV cache memory O(n), lost-in-the-middle degradation, attention sink phenomenon
- RoPE extensions for long context: NTK-aware scaling, dynamic NTK, YaRN (Yet another RoPE extensioN), LongRoPE
- LongLoRA: shifted sparse attention (S2-Attn) during fine-tuning for cheap context extension, combined with LoRA plus trainable embedding and norm layers
- RingAttention: split sequence across GPUs, interleave computation + communication — O(n/N) per GPU
- Distributed training paradigms:
  - **Data Parallelism (DP)**: full model per GPU, gradient sync via all-reduce
  - **Tensor Parallelism (TP)**: split weight matrices column/row across GPUs — Megatron-LM style
  - **Pipeline Parallelism (PP)**: split layers across GPUs, micro-batches, 1F1B schedule
  - **FSDP (Fully Sharded Data Parallel)**: PyTorch ZeRO-3 equivalent, shard params + grads + optimizer
  - **3D Parallelism**: DP + TP + PP combined for 100B+ models
- DeepSpeed ZeRO: Stage 1 (optimizer state), Stage 2 (+gradients), Stage 3 (+parameters), Infinity offload
- Flash Attention 1/2/3: tiling for SRAM, recompute backward, BF16/FP8 support, head parallelism
- Gradient checkpointing: recompute activations during backward, memory-compute trade-off
- Mixed precision: BF16 vs FP16, loss scaling for FP16, master weights in FP32
- **Lab:** Set up 2-GPU FSDP training with Flash Attention 2 on a LLaMA-based model; profile memory savings vs. DDP; measure throughput with gradient checkpointing on/off

**Resources:**
- [YaRN Paper](https://arxiv.org/abs/2309.00071)
- [RingAttention Paper](https://arxiv.org/abs/2310.01889)
- [DeepSpeed ZeRO Paper](https://arxiv.org/abs/1910.02054)
- [Megatron-LM Paper](https://arxiv.org/abs/1909.08053)
- [Flash Attention 2 Paper](https://arxiv.org/abs/2307.08691)
- [HuggingFace Accelerate Docs](https://huggingface.co/docs/accelerate/)

---

### Day 38 — Research Workflow, Staying Current & Community
**Key idea:** The field changes monthly, so build a sustainable filter: a few trusted feeds, a fast paper-reading method, and a note system that turns reading into reusable knowledge. Benchmarks and leaderboards are useful signals but can be contaminated or gamed; verify on your own tasks.

**Topics (8 hrs):**
- Reading a ML paper efficiently: abstract → results table → intro → method → appendix
- ArXiv workflow: cs.AI, cs.CL, cs.LG categories, Arxiv daily digest email setup
- Paper tools: Connected Papers (citation graph), Semantic Scholar (open access), Elicit (AI literature review)
- Replication culture: code availability, reproducibility checklists, Hugging Face Papers linking papers to models and datasets (Papers With Code has been retired and redirects there)
- Key conferences and deadlines: NeurIPS, ICML, ICLR, ACL, EMNLP, COLM
- Research blogs: Lilian Weng (lilianweng.github.io), Sebastian Raschka, Karpathy, Hugging Face blog
- Model leaderboards: LMArena, formerly LMSYS Chatbot Arena (human preference), LiveBench (regularly refreshed questions to limit contamination), and task-specific leaderboards; know each one's blind spots
- Community participation: Hugging Face Discord, EleutherAI Discord, r/MachineLearning, r/LocalLLaMA
- Open source contribution: model cards, evaluation contributions, documentation PRs
- Personal knowledge system: Zettelkasten with Obsidian for papers, Anki for key formulas, weekly review
- Building in public: blog posts on experiments, sharing ablations on X/Twitter, contributing to HF datasets
- **Lab:** Set up a personal research pipeline — daily ArXiv digest → Obsidian permanent notes → weekly synthesis blog draft; create 20 Anki cards from this week's topics

**Resources:**
- [How to Read a Paper — Keshav](https://web.stanford.edu/class/ee384m/Handouts/HowtoReadPaper.pdf)
- [Arxiv Sanity Preserver](https://arxiv-sanity-lite.com/)
- [Hugging Face Papers Feed](https://huggingface.co/papers)
- [Latent Space Podcast](https://www.latent.space/)
- [Ahead of AI — Sebastian Raschka](https://magazine.sebastianraschka.com/)

---

### Day 39 — Capstone: Design
**Key idea:** Good AI system design starts from the user task and the evaluation, then picks models and architecture to meet quality, latency, and cost targets. Write down the state schema, tool contracts, failure modes, and success metrics before writing code.

**Full day (8 hrs) — Choose one project and complete full system design:**

---

**Option A — Autonomous Research Agent**
- Multi-step agent browses web + executes code + reads documents to answer complex research questions
- **Architecture**: LangGraph — supervisor node routes to search subgraph, code subgraph, document subgraph
- **Models**: a reasoning model for task decomposition (planning), a fast small model for tool execution steps
- **Memory**: mem0 for cross-session user context; Qdrant for document corpus (semantic search)
- **Evaluation**: GAIA Level 1 + 2 task completion rate; LLM-as-judge scoring for answer quality
- **Deployment**: FastAPI (streaming SSE) + LangGraph + LiteLLM + Langfuse + Docker Compose

**Option B — Multi-Agent Software Engineering Assistant**
- Multi-agent system that handles the full cycle: understand issue → explore codebase → write fix → write tests → review
- **Agents**: planner + explorer + coder + test_writer + reviewer (CrewAI or OpenAI Agents SDK)
- **Tools**: GitHub MCP server, E2B code sandbox, tree-sitter codebase explorer, documentation search
- **Models**: a strong coding model for code understanding and edits, a reasoning model for planning, a cheaper model for review passes
- **Evaluation**: SWE-bench Lite subset (50 tasks); track resolve rate vs. cost
- **Deployment**: GitHub Actions webhook → agent pipeline → auto-PR with LangSmith tracing

**Option C — Intelligent Customer Operations Platform**
- Production-grade multi-agent customer support system with full safety + escalation
- **Agents**: router → FAQ agent, order-lookup agent, refund agent, escalation handler
- **RAG**: product catalog + policy docs with GraphRAG (multi-hop queries) + Qdrant hybrid search
- **Memory**: Zep for customer history, entity extraction, preference tracking across sessions
- **Safety**: LlamaGuard 3 on I/O + NeMo Guardrails for topic boundary enforcement
- **Evaluation**: task completion rate, escalation accuracy, RAGAs faithfulness, response latency
- **Deployment**: LangGraph + FastAPI SSE + Redis (session state) + Langfuse + Grafana dashboard

**Day 39 deliverables:**
- System architecture diagram with data flow
- LangGraph state schema and graph structure diagram
- All Pydantic data models defined
- All tool JSON schemas written
- Evaluation plan with metrics, dataset, and success criteria
- Skeleton code structure (empty functions with docstrings)

---

### Day 40 — Capstone: Build & Deploy
**Key idea:** Ship a thin, end-to-end slice first (one happy path working with tracing and an eval), then harden it. A capstone you can demo, measure, and explain trade-offs for is worth far more in interviews than a broad but fragile one.

**Full day (8 hrs) — Implement, evaluate, and deploy:**

**Implementation checklist:**
- [ ] Core agent loop working end-to-end on 5 test cases
- [ ] All tools implemented, tested in isolation, and error-handled
- [ ] Memory layer integrated: short-term (session) + long-term (vector)
- [ ] Streaming responses via SSE to a simple HTML/JS frontend
- [ ] Human-in-the-loop at one critical decision point
- [ ] Input + output guardrails active
- [ ] Full observability: Langfuse / LangSmith tracing on every run
- [ ] Evaluation harness running and producing a score
- [ ] Dockerfile + docker-compose for reproducible setup
- [ ] README with architecture diagram, setup steps, and eval results

**Resources:**
- [LangGraph Templates](https://github.com/langchain-ai/langgraph-example)
- [OpenAI Agents SDK Examples](https://github.com/openai/openai-agents-python/tree/main/examples)
- [E2B Code Interpreter Docs](https://e2b.dev/docs)
- [Langfuse Self-Hosted](https://langfuse.com/docs/deployment/self-host)
- [Modal — Serverless GPU Deployment](https://modal.com/)
- [Hugging Face Spaces](https://huggingface.co/spaces)

---

## Supplementary Resources

### Essential Books
| Book | Author | Focus |
|------|--------|-------|
| Build a Large Language Model (From Scratch) | Sebastian Raschka | LLM internals from zero |
| AI Engineering | Chip Huyen | LLM applications in production |
| Designing ML Systems | Chip Huyen | Production ML and agent systems |
| NLP with Transformers | Tunstall, Werra, Wolf | Practical NLP with HuggingFace |
| Deep Learning | Goodfellow, Bengio, Courville | Theoretical foundations |
| Probabilistic ML | Kevin Murphy (free PDF) | Advanced probabilistic ML |

### Essential Courses
| Course | Platform | Focus |
|--------|----------|-------|
| LLM Bootcamp | Full Stack Deep Learning | LLM systems end-to-end |
| Building AI Agents | DeepLearning.AI | Agent development |
| LangChain for LLM App Dev | DeepLearning.AI | LangChain + RAG |
| Multi AI Agent Systems | DeepLearning.AI (CrewAI) | Multi-agent |
| CS224N — NLP with Deep Learning | Stanford YouTube | NLP + Transformers |
| CS336 — Language Modeling from Scratch | Stanford 2024 | Build LLMs from zero |
| Practical Deep Learning | Fast.ai | Applied DL foundations |

### Must-Read Papers
| Paper | Year | Why |
|-------|------|-----|
| Attention Is All You Need | 2017 | Foundation of all LLMs |
| BERT | 2018 | Encoder model paradigm |
| GPT-3 | 2020 | Few-shot learning, scale |
| InstructGPT (RLHF) | 2022 | How models are aligned |
| Chinchilla | 2022 | Compute-optimal training |
| LoRA | 2021 | Dominant fine-tuning method |
| FlashAttention | 2022 | Efficient attention training/inference |
| ReAct | 2022 | Foundation of agent loops |
| Generative Agents | 2023 | Memory + multi-agent |
| DeepSeek-R1 | 2025 | RL for reasoning models |
| MemGPT | 2023 | Agent memory architecture |
| Self-RAG | 2023 | Agentic retrieval |

### Communities & Newsletters
- [Latent Space Podcast](https://www.latent.space/) — Weekly AI engineering deep dives
- [Ahead of AI — Sebastian Raschka](https://magazine.sebastianraschka.com/) — Research breakdowns
- [The Batch — DeepLearning.AI](https://www.deeplearning.ai/the-batch/) — Weekly news
- [Hugging Face Discord](https://discord.com/invite/hugging-face-879548962464493619) — Open-source LLM community
- [EleutherAI Discord](https://discord.com/invite/eleutherai) — Research-focused open-source
- [r/LocalLLaMA](https://www.reddit.com/r/LocalLLaMA/) — Open model news
- [r/MachineLearning](https://www.reddit.com/r/MachineLearning/) — Research discussion

---

## Review questions

These span the whole plan. Each week guide has 30 deeper scenario questions; use these as a final cross-week check or a warm-up before interviews.

**1. A LLaMA-3-8B-style model has 32 layers, 8 KV heads, and head dimension 128. How much KV cache does one 8,192-token sequence need in BF16, and why does it matter?**
Per token the cache stores a key and a value for every layer and KV head: 2 x 32 x 8 x 128 values x 2 bytes = 131,072 bytes (128 KiB). For 8,192 tokens that is 1 GiB per sequence. That memory, not the weights, usually caps how many concurrent requests a GPU can serve, which is why GQA (fewer KV heads), KV-cache quantisation, and PagedAttention matter so much in production.

```python
layers, kv_heads, head_dim, bytes_per = 32, 8, 128, 2
per_token = 2 * layers * kv_heads * head_dim * bytes_per
print(per_token, "bytes/token;", per_token * 8192 / 2**30, "GiB for 8K tokens")
```

```text
131072 bytes/token; 1.0 GiB for 8K tokens
```

**2. Why does LoRA cut trainable parameters so sharply, and what does the rank r control?**
LoRA freezes the weight W and learns an update BA, where B is d x r and A is r x d. For d = 4096 and r = 16 that is 2 x 4096 x 16 = 131,072 parameters instead of about 16.8 million for the full matrix (under 1%). Rank r bounds how expressive the update can be: low ranks suit format and style changes, higher ranks help when the task is far from the base model's behaviour, at the cost of more memory and greater overfitting risk.

**3. A team wants the model to "know" their internal documentation. Fine-tune, RAG, or both?**
Start with RAG. Fine-tuning is good at changing behaviour, tone, and output format but is an unreliable, hard-to-update way to store facts, and it cannot cite sources. RAG keeps knowledge fresh (re-index rather than retrain), supports access control per document, and lets you show provenance. Fine-tuning becomes worth adding when you need a consistent format or domain style that prompting cannot reach, or when you want to distil a large model's behaviour into a cheaper one.

**4. Why is LLM decoding usually memory-bandwidth bound, and which optimisations follow from that?**
Generating one token for one sequence requires reading every weight from GPU memory but performs only about two FLOPs per weight read, so the GPU waits on memory rather than compute. Optimisations therefore either read fewer bytes (weight and KV quantisation), amortise each read over more work (continuous batching, speculative decoding verifying several tokens per pass), or avoid redundant work (prefix caching).

**5. What is the minimum safe design for an agent loop in production?**
A bounded loop: maximum steps, wall-clock timeout, and token or cost budget, each producing a clear terminal state. Tool calls are validated against schemas before execution, run with least privilege, and their errors are returned to the model as observations rather than crashing the loop. Side-effecting tools are idempotent or require approval, state is checkpointed so runs can resume, and every step is traced.

**6. How do you evaluate an agent whose outputs vary run to run?**
Treat it statistically. Build a versioned golden set of tasks with checkable outcomes, run each task several times, and report success rate with variance rather than a single pass. Add trajectory metrics (steps taken, unnecessary tool calls, cost) and LLM-as-judge scores for open-ended answers, calibrated against a sample of human labels. Run the suite in CI and block releases when the score drops beyond an agreed threshold.

**7. When is a multi-agent design worse than a single agent?**
When the task does not decompose into roles with genuinely different tools, prompts, or models. Each extra agent adds model calls, latency, cost, and handoff points where context gets lost or misread, and failures become harder to attribute. A single agent with well-designed tools is the default; split into an orchestrator and workers when subtasks are parallelisable or need isolation (for example separate permissions).

**8. Why is prompt injection hard to solve, and how do you limit its impact?**
The model receives instructions and data in the same token stream, so text inside a web page, email, or tool result can look like an instruction and there is no reliable way to make the model ignore it. Mitigations are architectural: treat all retrieved and tool content as untrusted, give tools least privilege, require human approval for irreversible or sensitive actions, keep secrets out of the context, filter inputs and outputs, and monitor for unusual tool-call patterns.

**9. Explain the difference between total and active parameters in an MoE model and its effect on serving.**
Total parameters are everything stored; active parameters are those used for a given token (the shared layers plus the few experts the router selects). Compute per token scales with active parameters, so an MoE can be as fast per token as a much smaller dense model, but all experts must sit in memory, and expert-parallel serving adds communication. MoE is attractive when you have the memory and high throughput needs; a dense model is simpler when memory is the constraint.

**10. In a system-design interview you are asked to design a customer-support agent. What do you cover in the first five minutes?**
Clarify the task and success metrics (resolution rate, escalation accuracy, latency, cost per conversation) and the risk profile (which actions are reversible, such as refunds). Then sketch the layers: gateway with auth and rate limits, orchestrator with a router to specialised flows, RAG over policy and product docs, tools for order lookup with least privilege, memory for customer history, guardrails on input and output, human escalation, and tracing plus an offline eval set. Close with the main failure modes and how you would detect each.

---

*Stay current: [Hugging Face Papers](https://huggingface.co/papers) is a good daily feed for new research. The field moves weekly, so re-check model names and API features against official docs before relying on them.*
