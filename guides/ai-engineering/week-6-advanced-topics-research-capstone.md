# Week 6 — Advanced Topics, Cutting-Edge Research & Capstone

> **Goal:** Understand reasoning models and test-time compute, MoE and state space architectures, and distributed training, build a sustainable research habit, then design and ship an end-to-end capstone agent.
>
> **Daily structure:** 8 hours split across reading, hands-on coding, building, and reflection. Each day has a schedule, key concepts, worked examples for the hands-on blocks, resources, and a checkpoint. Prerequisite: [Week 5](week-5-multi-agent-evaluation-production.md) (multi-agent systems, evaluation, observability, safety, production design).

---

## Day 35 — Reasoning Models & Test-Time Compute

### Day 35 schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | DeepMind test-time compute scaling paper: why more inference compute → better outputs; analyse cost vs quality curves |
| **Hour 2** | 📖 Core Reading | DeepSeek-R1 paper (deep dive): GRPO pure RL training, cold-start problem and fix, distillation pipeline to smaller models; o1 system card insights |
| **Hour 3** | 💻 Hands-on Coding | Set up benchmark suite: prepare 50 MATH-500 problems, 50 HumanEval coding problems, 10 multi-step planning tasks with ground truth |
| **Hour 4** | 💻 Hands-on Coding | Benchmark o3-mini: run all tasks with reasoning_effort=low/medium/high; measure accuracy, token usage, latency, cost per task |
| **Hour 5** | 💻 Hands-on Lab | Benchmark DeepSeek-R1-Distill-7B (local): run same tasks; parse `<think>` traces; measure accuracy vs cost (local GPU cost); compare with o3-mini |
| **Hour 6** | 🔨 Build Project | Benchmark GPT-4o on same tasks: compare accuracy; plot cost/accuracy Pareto curve across all 3 models; identify optimal model per task type |
| **Hour 7** | 🔨 Build Project | Build hybrid agent: o3-mini for planning node (needs reasoning), GPT-4o mini for execution nodes (tool calls); measure total cost vs single-model approach |
| **Hour 8** | 📝 Review & Notes | Create reasoning model comparison table (o3-mini vs R1 vs GPT-4o); Anki cards for: GRPO algorithm, PRM, test-time scaling, Best-of-N, reasoning_effort |

### Day 35 key concepts

**Test-time compute: spend inference, not parameters.** For a fixed model you can buy accuracy at inference time in two directions. *Sequential*: let the model think longer (longer chains of thought, self-revision). *Parallel*: sample many candidate answers and aggregate them (majority vote, also called self-consistency) or pick the best with a verifier (best-of-N). Search methods combine both: expand partial solutions step by step and keep the branches a process reward model (PRM) scores highest. The DeepMind test-time scaling paper's key result is that the best strategy depends on problem difficulty, so allocating compute adaptively per prompt beats a fixed best-of-N budget, and on easier problems a smaller model with more inference compute can match a much larger one.

**Reasoning models internalise this.** o-series models, DeepSeek-R1 and QwQ are trained with reinforcement learning on tasks with *verifiable rewards* (RLVR): a math answer that can be checked, code that must pass tests. The policy learns that long, self-checking reasoning ("wait, let me verify...") earns reward. Output is a hidden or visible reasoning trace followed by the answer; reasoning tokens are billed as output tokens, so cost and latency scale with how hard the model decides to think. Parameters like `reasoning_effort` (OpenAI) or thinking budgets (other providers) cap that spend.

**GRPO in one paragraph.** PPO needs a learned value model (critic) to estimate a baseline, which roughly doubles memory and is hard to train on text. GRPO drops the critic: for each prompt it samples a group of G responses, scores them, and uses the group statistics as the baseline, so the advantage of response i is (r_i − mean(r)) / std(r). Responses better than their siblings are reinforced, worse ones suppressed, with a KL penalty to a reference model to limit drift. DeepSeek-R1-Zero showed reasoning behaviour emerging from this with only rule-based rewards (answer correctness plus format); R1 added a small cold-start SFT stage first to fix readability and language mixing, then distilled the result into smaller dense models.

**Outcome vs process rewards.** An outcome reward model (ORM) scores only the final answer; a PRM scores each step, which gives denser feedback and better reranking of candidate solutions (OpenAI's "Let's Verify Step by Step"), at the cost of needing step-level labels.

**Failure modes.** *Overthinking*: thousands of tokens on trivial questions (route easy queries elsewhere or lower the effort). *Unfaithful reasoning*: the visible trace is not guaranteed to be the actual cause of the answer, so don't treat it as an audit log. *Weak instruction following on formats* in some reasoning models: validate outputs.

**When to pay for reasoning.** Multi-step math, planning with constraints, debugging and algorithmic code, and any task where a wrong answer is expensive and correctness is checkable. Not for extraction, classification, short chat, or anything latency-critical. The common production shape is hybrid: a reasoning model plans or verifies, a fast model executes the many simple steps.

### Day 35 worked examples

**Why parallel sampling helps: self-consistency (Hour 1).** Simulated: a model that is right 45% of the time, with wrong answers spread across many values.

```python
import random
from collections import Counter

def sample_answer(rng: random.Random, p_correct: float = 0.45) -> str:
    return "42" if rng.random() < p_correct else str(rng.randint(0, 99))

def accuracy(strategy, n_trials=2000, seed=0):
    rng = random.Random(seed)
    return sum(strategy(rng) == "42" for _ in range(n_trials)) / n_trials

single = lambda rng: sample_answer(rng)
def majority_of(n):
    return lambda rng: Counter(sample_answer(rng) for _ in range(n)).most_common(1)[0][0]

for name, strat in [("1 sample", single), ("vote@5", majority_of(5)), ("vote@15", majority_of(15))]:
    print(f"{name:9s} accuracy={accuracy(strat):.2f}")
```

```text
1 sample  accuracy=0.45
vote@5    accuracy=0.78
vote@15   accuracy=1.00
```

Voting works here because errors are *uncorrelated* (scattered). When the model is systematically wrong (the same wrong answer most of the time), voting amplifies the error, which is why verifiers and PRMs matter on hard problems.

**pass@k and GRPO advantages (Hours 3 and 8).** The unbiased pass@k estimator from the HumanEval paper, and the GRPO group-relative advantage.

```python
from math import comb

import numpy as np

def pass_at_k(n: int, c: int, k: int) -> float:
    """n samples generated, c of them correct: probability at least one of k random samples is correct."""
    if n - c < k:
        return 1.0
    return 1.0 - comb(n - c, k) / comb(n, k)

print(round(pass_at_k(20, 5, 1), 3), round(pass_at_k(20, 5, 5), 3))

rewards = np.array([1.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 0.0])   # G=8 samples, rule-based 0/1 reward
adv = (rewards - rewards.mean()) / (rewards.std() + 1e-6)
print(np.round(adv, 2))
```

```text
0.25 0.806
[ 1.29 -0.77 -0.77  1.29  1.29 -0.77 -0.77 -0.77]
```

Note that if all 8 samples get the same reward, every advantage is 0 and the prompt teaches nothing. GRPO training data should be hard enough that the model sometimes fails and sometimes succeeds.

**Measuring reasoning effort and hidden tokens (Hour 4).**

```python
# pip install openai
import time

from openai import OpenAI

client = OpenAI()
problem = "How many positive integers n < 1000 are divisible by 7 but not by 11?"
for effort in ("low", "medium", "high"):
    t0 = time.perf_counter()
    r = client.chat.completions.create(model="o3-mini", reasoning_effort=effort,
                                       messages=[{"role": "user", "content": problem}])
    u = r.usage
    print(effort, f"{time.perf_counter() - t0:.1f}s",
          "output_tokens=", u.completion_tokens,
          "reasoning_tokens=", u.completion_tokens_details.reasoning_tokens,
          "answer=", r.choices[0].message.content.strip()[-40:])
```

(The correct answer is 130: 142 multiples of 7 below 1000, minus 12 multiples of 77.) Record accuracy, reasoning tokens and latency per effort level for your whole benchmark, then plot accuracy against cost; the "knee" of that curve is the setting to ship.

**Topics covered**

- Test-time compute scaling: more inference compute → better outputs
- o1/o3/o4-mini: internal CoT, RLVR training, reasoning_effort
- DeepSeek-R1: GRPO, cold-start, distillation pipeline
- QwQ-32B: open reasoning model
- Reasoning failure modes: overthinking, unfaithful reasoning
- When reasoning models win: multi-step math, complex planning, code debugging
- Cost analysis: hidden reasoning tokens are billed as output and can multiply cost and latency per request
- Hybrid architecture: reasoning model for planning, fast model for execution
- Process Reward Models (PRM): step-level reward signals
- Best-of-N sampling + verifier

**Resources**

- [DeepSeek-R1 Paper](https://arxiv.org/abs/2501.12948) — RL for reasoning
- [Scaling LLM Test-Time Compute — DeepMind](https://arxiv.org/abs/2408.03314) — Test-time scaling
- [OpenAI o1 System Card](https://openai.com/index/openai-o1-system-card/) — Safety analysis
- [QwQ-32B Model Card](https://huggingface.co/Qwen/QwQ-32B) — Open-weight reasoning model
- [Let's Verify Step by Step — OpenAI](https://arxiv.org/abs/2305.20050) — Process reward models (PRM800K)
- [Self-Consistency Paper](https://arxiv.org/abs/2203.11171) — Majority voting over sampled reasoning paths

**Checkpoint ✅**

- [ ] Benchmarked o3-mini, DeepSeek-R1, GPT-4o on MATH + HumanEval
- [ ] Plotted cost/accuracy Pareto curve across models
- [ ] Built hybrid agent with reasoning + fast model
- [ ] Can explain GRPO and when reasoning models justify their cost

---

## Day 36 — MoE, State Space Models & Alternative Architectures

### Day 36 schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | MoE fundamentals: gating network, top-k routing, expert capacity, token dropping; Switch Transformer: single expert per token |
| **Hour 2** | 📖 Core Reading | Mamba paper: selective SSM (input-dependent B, C, Δ), hardware-aware parallel scan, linear complexity; Mamba-2: state space duality with attention |
| **Hour 3** | 💻 Hands-on Coding | Analyse MoE routing: load Mixtral-8x7B config, study expert routing statistics; visualise which experts activate for different input domains |
| **Hour 4** | 💻 Hands-on Coding | Study SSM theory: implement simplified S4 state equation `x'(t) = Ax(t) + Bu(t); y(t) = Cx(t) + Du(t)`; discretise with bilinear (S4) and zero-order hold (Mamba) |
| **Hour 5** | 💻 Hands-on Lab | Run Mamba-2 model: install mamba-ssm, generate text, measure perplexity on long documents (4K, 8K, 16K, 32K tokens); compare throughput vs same-size Transformer |
| **Hour 6** | 🔨 Build Project | Long-context benchmark: compare Mamba-2 vs Transformer on needle-in-a-haystack test at different context lengths; plot accuracy vs length |
| **Hour 7** | 🔨 Build Project | Analyse architecture trade-offs: create comprehensive comparison table (attention vs SSM vs hybrid) covering training cost, inference cost, long-context, quality |
| **Hour 8** | 📝 Review & Notes | Create architecture taxonomy diagram; Anki cards for: MoE routing, expert capacity, SSM equations, Mamba selectivity, Jamba hybrid |

### Day 36 key concepts

**Mixture of Experts: decouple knowledge capacity from compute per token.** An MoE layer replaces the single feed-forward block with E expert FFNs plus a small router. For each token the router produces a score per expert, keeps the top-k, and mixes those experts' outputs weighted by the router probabilities. Only k experts run, so compute per token tracks the *active* parameters while knowledge capacity tracks the *total* parameters. Mixtral 8x7B has about 47B total but roughly 13B active parameters per token; DeepSeek-V3 has 671B total and about 37B active. The catch is memory: all experts must be resident (or offloaded and fetched), so MoE models are cheap in FLOPs but expensive in GPU memory and in all-to-all communication when experts are spread over devices.

**Load balancing is the central training problem.** Routers drift toward a few favourite experts (they get better, so they get picked more), leaving others undertrained: *expert collapse*. Remedies: an auxiliary loss that penalises uneven routing (Switch Transformer uses E · Σ f_i · P_i, where f_i is the fraction of tokens sent to expert i and P_i the mean router probability), a *capacity factor* that caps tokens per expert (overflow tokens are dropped and skip the layer via the residual connection), and DeepSeek-V3's auxiliary-loss-free approach that adjusts per-expert bias terms used only for selection. Fine-grained experts (many small ones) plus always-on *shared experts* for common knowledge, as in DeepSeek's MoE design, improve specialisation.

**State space models: a recurrence you can also train in parallel.** An SSM maps an input sequence to an output through a hidden state: h_t = Ā h_{t−1} + B̄ x_t and y_t = C h_t, where Ā and B̄ come from discretising continuous parameters (A, B) with a step size Δ (zero-order hold in Mamba; S4 used the bilinear transform). When the parameters are fixed over time (S4) the whole map is a convolution with kernel K_k = C Ā^k B̄, which trains in parallel; at inference it runs as a recurrence with O(1) work and memory per token: no KV cache.

**Mamba's selectivity.** Mamba makes Δ, B and C functions of the input, so the model can decide per token what to write into state and what to forget, which fixed LTI models cannot. That breaks the convolution trick, so Mamba uses a hardware-aware parallel scan. Mamba-2 reformulates the selective SSM as a structured form of (masked, linear) attention, allowing matrix-multiply-friendly kernels.

**Why attention still dominates.** An SSM compresses the entire past into a fixed-size state, while attention keeps every token and can look any of them up. Tasks that need exact recall from a long context (copying, retrieving a specific fact, many-shot in-context learning) favour attention. Hybrids such as Jamba interleave a few attention layers with many Mamba layers (plus MoE), getting most of the long-context efficiency while keeping recall.

| Property | Dense Transformer | MoE Transformer | SSM (Mamba) | Hybrid (e.g. Jamba) |
|----------|-------------------|-----------------|-------------|---------------------|
| Training compute per token | All params | Active params only | Linear in length | Mostly linear |
| Inference memory growth | KV cache grows with context | KV cache plus all experts resident | Constant state | Small KV cache (few attention layers) |
| Exact long-range recall | Strong | Strong | Weaker | Strong-ish |
| Ecosystem maturity | Highest | High | Growing | Growing |

### Day 36 worked examples

**Top-k routing, load statistics, capacity and the balance loss (Hour 3).**

```python
import numpy as np

rng = np.random.default_rng(0)
T, D, E, k = 1000, 16, 8, 2                      # tokens, hidden dim, experts, experts per token
W = rng.normal(size=(D, E)) * 0.5                # router weights
X = rng.normal(size=(T, D)) + np.array([1.0] + [0] * (D - 1))   # slightly skewed inputs

logits = X @ W
probs = np.exp(logits - logits.max(1, keepdims=True))
probs /= probs.sum(1, keepdims=True)
topk = np.argsort(-probs, axis=1)[:, :k]          # chosen experts per token

counts = np.bincount(topk.ravel(), minlength=E)
f = counts / (T * k)                              # fraction of routed slots per expert
P = probs.mean(0)                                 # mean router probability per expert
aux_loss = E * np.sum(f * P)                      # Switch-style balance loss; 1.0 = perfectly uniform
capacity = int(1.25 * T * k / E)                  # capacity factor 1.25
dropped = int(np.maximum(counts - capacity, 0).sum())
print("tokens per expert:", counts)
print("aux loss:", round(aux_loss, 3), "| capacity:", capacity, "| dropped slots:", dropped)
```

```text
tokens per expert: [207 310  96 257 190 268 351 321]
aux loss: 1.101 | capacity: 312 | dropped slots: 48
```

Expert 2 is starved while experts 6 and 7 overflow their capacity; the auxiliary loss above 1.0 is the gradient signal that pushes the router back toward balance.

**An SSM as both a recurrence and a convolution (Hour 4).** Diagonal A, zero-order-hold discretisation; the two computations agree for a time-invariant SSM.

```python
import numpy as np

rng = np.random.default_rng(0)
N, L, dt = 4, 16, 0.1                         # state size, sequence length, step size
A = -np.exp(rng.normal(size=N))               # negative real diagonal -> stable
B, C = rng.normal(size=N), rng.normal(size=N)
x = rng.normal(size=L)

A_bar = np.exp(dt * A)                        # ZOH: exp(ΔA)
B_bar = (A_bar - 1.0) / A * B                 # ZOH for diagonal A: (exp(ΔA) - 1) / A · B

h, y_rec = np.zeros(N), []
for t in range(L):                            # recurrent mode: O(1) state per step (inference)
    h = A_bar * h + B_bar * x[t]
    y_rec.append(C @ h)

K = np.array([C @ (A_bar**k * B_bar) for k in range(L)])                     # kernel K_k = C Ā^k B̄
y_conv = np.array([sum(K[k] * x[t - k] for k in range(t + 1)) for t in range(L)])  # convolutional mode
print(np.allclose(y_rec, y_conv))
```

```text
True
```

Mamba breaks this equivalence on purpose: once Δ, B and C depend on x_t, there is no single kernel K, which is why it needs a parallel scan instead of a convolution.

**Inspecting a real MoE config (Hour 3).** Config files are small, so no GPU is needed (the repository may require accepting the model licence and logging in with a Hugging Face token).

```python
from transformers import AutoConfig

cfg = AutoConfig.from_pretrained("mistralai/Mixtral-8x7B-v0.1")
print(cfg.num_local_experts, cfg.num_experts_per_tok, cfg.num_hidden_layers, cfg.hidden_size)
# 8 experts, 2 per token, 32 layers, hidden size 4096
```

**Topics covered**

- MoE fundamentals: gating, top-k routing, expert capacity, load balancing
- Switch Transformer: single expert routing
- Mixtral 8x7B: 2-expert routing, shared attention
- DeepSeek-V3 MoE: 256 fine-grained routed experts + 1 shared expert, 8 routed experts per token, auxiliary-loss-free balancing
- Expert specialisation and collapse
- SSM theory: continuous-time equations, HiPPO matrix, discretisation
- S4: structured state spaces, DPLR representation
- Mamba: selective SSM, hardware-aware scan, linear complexity
- Mamba-2: state space duality with attention
- Jamba: Transformer + Mamba hybrid
- When SSMs beat attention: very long sequences, streaming

**Resources**

- [Switch Transformer Paper](https://arxiv.org/abs/2101.03961) — Single-expert MoE
- [Mixtral Paper](https://arxiv.org/abs/2401.04088) — Sparse MoE
- [Mamba Paper](https://arxiv.org/abs/2312.00752) — Selective SSM
- [Mamba-2 Paper](https://arxiv.org/abs/2405.21060) — SSM-attention duality
- [Jamba Paper](https://arxiv.org/abs/2403.19887) — Hybrid architecture
- [The Annotated S4](https://srush.github.io/annotated-s4/) — S4 code walkthrough
- [Albert Gu — Mamba Talk (YouTube)](https://www.youtube.com/results?search_query=albert+gu+mamba+talk) — Author presentation

**Checkpoint ✅**

- [ ] Analysed MoE routing patterns in Mixtral
- [ ] Implemented simplified SSM equations
- [ ] Benchmarked Mamba-2 vs Transformer on long-context tasks
- [ ] Can explain when SSMs beat attention and vice versa

---

## Day 37 — Distributed Training, Long Context & Pretraining at Scale

### Day 37 schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | DeepSpeed ZeRO paper: Stage 1 (optimizer), Stage 2 (+gradients), Stage 3 (+parameters); FSDP as PyTorch ZeRO-3 equivalent |
| **Hour 2** | 📖 Core Reading | YaRN paper: RoPE extension for long context; RingAttention: split sequence across GPUs; Flash Attention 2 tiling algorithm |
| **Hour 3** | 💻 Hands-on Coding | Set up FSDP training: configure `FullyShardedDataParallel` with auto_wrap_policy, mixed precision (BF16), activation checkpointing |
| **Hour 4** | 💻 Hands-on Coding | Profile memory: compare DDP vs FSDP on same model — measure peak GPU memory, throughput (tokens/sec), communication overhead |
| **Hour 5** | 💻 Hands-on Lab | Implement gradient checkpointing: trade compute for memory; measure memory savings vs training speed impact; find optimal checkpoint interval |
| **Hour 6** | 🔨 Build Project | Long-context experiment: apply YaRN RoPE scaling to extend context; test on passkey retrieval at 16K, 32K, 64K; measure accuracy degradation |
| **Hour 7** | 🔨 Build Project | Flash Attention integration: replace standard attention with Flash Attention 2; measure training throughput improvement and memory savings |
| **Hour 8** | 📝 Review & Notes | Create distributed training strategy decision tree; Anki cards for: ZeRO stages, FSDP config, 3D parallelism, gradient checkpointing, YaRN formula |

### Day 37 key concepts

**Where training memory goes.** With mixed-precision Adam, each parameter costs about 16 bytes of *model state*: 2 bytes for the BF16 weights, 2 for BF16 gradients, and 12 for the FP32 optimizer state (master weights plus Adam's two moments). A 7B model therefore needs about 112 GB before a single activation is stored, more than one 80 GB GPU. Activations then scale with batch size × sequence length × layers, which is what activation (gradient) checkpointing attacks: store only some layer inputs and recompute the rest during the backward pass, trading roughly one extra forward pass of compute for a large memory reduction.

**Data parallelism and ZeRO.** Plain DDP replicates all model state on every GPU and all-reduces gradients. ZeRO removes the redundancy in stages: stage 1 shards optimizer states, stage 2 also shards gradients, stage 3 also shards the parameters themselves (gathered layer by layer just before use and freed after). PyTorch FSDP implements the ZeRO-3 idea (`FULL_SHARD`) and also offers `SHARD_GRAD_OP` (ZeRO-2-like) and hybrid sharding (shard within a node, replicate across nodes). ZeRO-3 adds communication: parameters are all-gathered in forward and again in backward, and gradients are reduce-scattered, roughly 1.5 times DDP's volume, which is why fast interconnects and overlapping communication with compute matter.

**Model parallelism.** *Tensor parallelism* (Megatron-LM) splits individual matrix multiplies across GPUs and needs collective communication inside every layer, so keep it within a node on NVLink. *Pipeline parallelism* places groups of layers on different GPUs; it communicates little but suffers "bubbles" where stages idle, with bubble fraction (p − 1) / (m + p − 1) for p stages and m micro-batches, so you need many micro-batches. *3D parallelism* combines TP inside nodes, PP across nodes, and DP (or FSDP) over the replicas. Sequence/context parallelism (RingAttention and relatives) splits very long sequences across GPUs.

**FlashAttention** computes exact attention but tiles Q, K and V through on-chip SRAM so the full n × n score matrix is never written to GPU memory. FLOPs are about the same; the speed-up comes from far less memory traffic, and attention memory becomes linear in sequence length. FlashAttention-2 improved parallelism and work partitioning; FlashAttention-3 targets Hopper features including FP8.

**Long context is a memory problem at inference too.** KV cache size = 2 (K and V) × layers × KV heads × head dim × tokens × bytes. Grouped-query attention (fewer KV heads than query heads) shrinks it proportionally. Extending context of a RoPE model beyond its training length requires rescaling positions: position interpolation squeezes positions uniformly, NTK-aware scaling changes the rotary base so high-frequency dimensions are preserved, and YaRN interpolates different frequency bands differently and adjusts attention temperature, usually followed by a short fine-tune at the longer length. Even when a model accepts a long context, accuracy can drop for facts in the middle ("lost in the middle"), so measure with needle and multi-needle tests.

**Mixed precision.** BF16 has the same exponent range as FP32, so it rarely overflows and does not need loss scaling; FP16 has more mantissa precision but a narrow range and needs dynamic loss scaling. Prefer BF16 on hardware that supports it.

### Day 37 worked examples

**Back-of-envelope memory calculator (Hour 4).** Do this before launching any job.

```python
GiB = 1024**3

def training_memory_gib(params_b: float, n_gpus: int, zero_stage: int) -> float:
    """Model states only (no activations) for mixed-precision Adam: 2 + 2 + 12 bytes/param."""
    p = params_b * 1e9
    weights, grads, optim = 2 * p, 2 * p, 12 * p
    if zero_stage >= 1:
        optim /= n_gpus
    if zero_stage >= 2:
        grads /= n_gpus
    if zero_stage >= 3:
        weights /= n_gpus
    return (weights + grads + optim) / GiB

for stage in (0, 1, 2, 3):
    print(f"7B on 8 GPUs, ZeRO-{stage}: {training_memory_gib(7, 8, stage):6.1f} GiB/GPU")

def kv_cache_gib(layers, kv_heads, head_dim, seq_len, batch=1, bytes_per=2):
    return 2 * layers * kv_heads * head_dim * seq_len * batch * bytes_per / GiB

print(f"Llama-3-8B-style KV cache @128K tokens: {kv_cache_gib(32, 8, 128, 131072):.1f} GiB")
print(f"same model without GQA (32 KV heads):  {kv_cache_gib(32, 32, 128, 131072):.1f} GiB")
```

```text
7B on 8 GPUs, ZeRO-0:  104.3 GiB/GPU
7B on 8 GPUs, ZeRO-1:   35.9 GiB/GPU
7B on 8 GPUs, ZeRO-2:   24.4 GiB/GPU
7B on 8 GPUs, ZeRO-3:   13.0 GiB/GPU
Llama-3-8B-style KV cache @128K tokens: 16.0 GiB
same model without GQA (32 KV heads):  64.0 GiB
```

Sharding the optimizer state alone (ZeRO-1) gives the biggest single drop, because the optimizer state is 75% of model state.

**FSDP with BF16, transformer-block wrapping and activation checkpointing (Hour 3).** Launch with `torchrun --nproc_per_node=8 train.py`.

```python
# train.py (essentials only)
import functools
import os

import torch
import torch.distributed as dist
from torch.distributed.algorithms._checkpoint.checkpoint_wrapper import apply_activation_checkpointing
from torch.distributed.fsdp import FullyShardedDataParallel as FSDP
from torch.distributed.fsdp import MixedPrecision, ShardingStrategy
from torch.distributed.fsdp.wrap import transformer_auto_wrap_policy
from transformers import AutoModelForCausalLM
from transformers.models.llama.modeling_llama import LlamaDecoderLayer

dist.init_process_group("nccl")
torch.cuda.set_device(int(os.environ["LOCAL_RANK"]))

model = AutoModelForCausalLM.from_pretrained("meta-llama/Llama-3.2-1B", torch_dtype=torch.bfloat16)
wrap = functools.partial(transformer_auto_wrap_policy, transformer_layer_cls={LlamaDecoderLayer})
model = FSDP(
    model,
    auto_wrap_policy=wrap,                                  # one FSDP unit per decoder layer
    sharding_strategy=ShardingStrategy.FULL_SHARD,          # ZeRO-3 equivalent
    mixed_precision=MixedPrecision(param_dtype=torch.bfloat16, reduce_dtype=torch.bfloat16,
                                   buffer_dtype=torch.bfloat16),
    device_id=torch.cuda.current_device(),
)
apply_activation_checkpointing(model, check_fn=lambda m: isinstance(m, LlamaDecoderLayer))
optim = torch.optim.AdamW(model.parameters(), lr=2e-5)     # create the optimizer AFTER wrapping

torch.cuda.reset_peak_memory_stats()
# ... training loop: loss = model(**batch).loss; loss.backward(); optim.step(); optim.zero_grad()
print(f"peak memory: {torch.cuda.max_memory_allocated() / 2**30:.1f} GiB")
```

Newer PyTorch releases also provide FSDP2 (`fully_shard`), a per-parameter sharding API that composes more easily with tensor parallelism; the concepts are the same.

**FlashAttention and YaRN in Hugging Face Transformers (Hours 6-7).**

```python
import torch
from transformers import AutoModelForCausalLM

model = AutoModelForCausalLM.from_pretrained(
    "Qwen/Qwen2.5-7B-Instruct",
    torch_dtype=torch.bfloat16,
    attn_implementation="flash_attention_2",     # needs the flash-attn package and a supported GPU
    rope_scaling={"type": "yarn", "factor": 4.0, "original_max_position_embeddings": 32768},
)
model.gradient_checkpointing_enable()            # for fine-tuning at long lengths
```

The `rope_scaling` keys follow the model's documentation (Qwen2.5 documents this YaRN setting for 128K context); other model families use different keys, so check the model card.

**Topics covered**

- Long context: KV cache memory, lost-in-the-middle, attention sink
- RoPE extensions: NTK-aware, dynamic NTK, YaRN, LongRoPE
- LongLoRA: shift short attention for context extension
- RingAttention: split sequence across GPUs
- Data Parallelism, Tensor Parallelism, Pipeline Parallelism
- FSDP: PyTorch ZeRO-3, shard params + grads + optimizer
- 3D Parallelism: DP + TP + PP combined
- DeepSpeed ZeRO: Stage 1/2/3, Infinity offload
- Flash Attention 1/2/3: tiling, BF16/FP8
- Gradient checkpointing: memory-compute trade-off
- Mixed precision: BF16 vs FP16, loss scaling

**Resources**

- [YaRN Paper](https://arxiv.org/abs/2309.00071) — Long context extension
- [RingAttention Paper](https://arxiv.org/abs/2310.01889) — Distributed attention
- [DeepSpeed ZeRO Paper](https://arxiv.org/abs/1910.02054) — Memory optimisation
- [Megatron-LM Paper](https://arxiv.org/abs/1909.08053) — Tensor parallelism
- [Flash Attention 2 Paper](https://arxiv.org/abs/2307.08691) — Efficient attention
- [HuggingFace Accelerate Docs](https://huggingface.co/docs/accelerate/) — Distributed training
- [PyTorch FSDP Tutorial](https://pytorch.org/tutorials/intermediate/FSDP_tutorial.html) — Official guide

**Checkpoint ✅**

- [ ] Set up FSDP training and profiled memory savings vs DDP
- [ ] Implemented gradient checkpointing with optimal interval
- [ ] Tested YaRN RoPE scaling for long-context extension
- [ ] Integrated Flash Attention 2 and measured throughput improvement

---

## Day 38 — Research Workflow, Staying Current & Community

### Day 38 schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Read "How to Read a Paper" (Keshav); practice 3-pass method on a recent NeurIPS/ICML paper: abstract → figures/results → full read |
| **Hour 2** | 📖 Core Reading | Survey key leaderboards: LMArena / Chatbot Arena (pairwise human preference, Elo-style ratings), LiveBench (regularly refreshed questions), task-specific boards (SWE-bench); note what each measures and how it can mislead |
| **Hour 3** | 💻 Hands-on Coding | Set up ArXiv daily digest: configure email alerts for cs.AI, cs.CL, cs.LG; set up Semantic Scholar API alerts for key authors |
| **Hour 4** | 💻 Hands-on Coding | Set up Obsidian knowledge base: create templates for paper notes (problem, method, results, limitations, connections); import 5 papers from this course |
| **Hour 5** | 💻 Hands-on Lab | Create 20 Anki cards from Week 5-6 topics: focus on formulas, architecture diagrams, key comparisons; schedule daily review |
| **Hour 6** | 🔨 Build Project | Write first blog post draft: pick a topic from this course (e.g., "Building Self-RAG from Scratch" or "GRPO Explained"); outline + 1000 words |
| **Hour 7** | 🔨 Build Project | Explore community: join Hugging Face Discord, EleutherAI Discord, r/LocalLLaMA; identify 3 open-source projects to potentially contribute to |
| **Hour 8** | 📝 Review & Notes | Set up weekly research review ritual; create personal learning roadmap for next 3 months; document knowledge gaps and areas for deeper study |

### Day 38 key concepts

**Read papers in passes, and decide early.** Keshav's three-pass method: pass one (5-10 minutes) reads title, abstract, introduction, section headings and conclusion to decide whether the paper matters to you; pass two reads figures, tables and the method carefully while skipping proofs; pass three re-derives the work as if you were the author, which is only worth it for papers you will build on. Most papers should stop after pass one.

**Read results like a reviewer.** Ask: is the baseline tuned as hard as the new method? Are there error bars or multiple seeds? Could the benchmark be contaminated (test data in pretraining)? Is the gain within noise for that test-set size? Which ablation shows the claimed component is what helps? Does it hold on more than one benchmark and model size? A large claimed improvement with a weak baseline and one seed is a hypothesis, not a result.

**Leaderboards measure different things.** Chatbot Arena (LMArena) ranks models by crowd-sourced pairwise human preference, which rewards style and helpfulness as well as correctness. Static benchmarks measure specific skills but saturate and leak into training data. Live benchmarks (such as LiveBench) refresh questions to limit contamination. None of them is your task: keep a private eval set that reflects your production traffic, and treat public rankings as a shortlist.

**Build a system you will keep using.** A small, regular habit (a weekly hour to triage new papers, one deep read, one short note) compounds more than occasional binges. Notes should capture the problem, the key idea in one sentence, the evidence, the limitations, and how it connects to what you already know. Spaced repetition (Anki) is for facts and formulas you want instantly; writing (blog posts, internal docs) is for understanding.

### Day 38 worked examples

**Fetch the newest papers in a category from the arXiv API (Hour 3).** Standard library only.

```python
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

ATOM = {"a": "http://www.w3.org/2005/Atom"}
params = urllib.parse.urlencode({
    "search_query": "cat:cs.CL AND abs:agent",
    "sortBy": "submittedDate", "sortOrder": "descending", "max_results": 5,
})
with urllib.request.urlopen(f"http://export.arxiv.org/api/query?{params}") as resp:
    feed = ET.fromstring(resp.read())

for entry in feed.findall("a:entry", ATOM):
    title = " ".join(entry.find("a:title", ATOM).text.split())
    link = entry.find("a:id", ATOM).text
    published = entry.find("a:published", ATOM).text[:10]
    print(published, title, link)
```

Run it from a daily scheduled job and append new entries to a triage list; arXiv asks API clients to keep request rates modest.

**Check whether a claimed improvement is real (Hour 1 skill).** A paired bootstrap over per-example results gives a confidence interval on the difference; use it on papers' released predictions and on your own experiments.

```python
import random

def paired_bootstrap(a: list[int], b: list[int], iters: int = 10_000, seed: int = 0):
    """a, b: per-example scores (1 = correct) for systems A and B on the SAME examples."""
    rng = random.Random(seed)
    n = len(a)
    diffs = []
    for _ in range(iters):
        idx = [rng.randrange(n) for _ in range(n)]
        diffs.append(sum(b[i] - a[i] for i in idx) / n)
    diffs.sort()
    lo, hi = diffs[int(0.025 * iters)], diffs[int(0.975 * iters)]
    return sum(b) / n - sum(a) / n, (lo, hi)

rng = random.Random(42)
n = 100
baseline = [1 if rng.random() < 0.70 else 0 for _ in range(n)]
new = [(1 if rng.random() < 0.35 else 0) if x == 0 else (0 if rng.random() < 0.04 else 1) for x in baseline]
delta, (lo, hi) = paired_bootstrap(baseline, new)
print(f"baseline={sum(baseline)/n:.2f} new={sum(new)/n:.2f} delta={delta:+.2f} 95% CI=({lo:+.2f}, {hi:+.2f})")
```

```text
baseline=0.74 new=0.83 delta=+0.09 95% CI=(+0.02, +0.16)
```

The interval excludes zero, so the gain is unlikely to be noise, but with only 100 examples the true improvement could be anywhere from 2 to 16 points.

**Paper note template (Hour 4).**

```markdown
# Paper title (venue, year)
- Link / code:
- Problem (1 sentence):
- Key idea (1 sentence):
- Method (3-5 bullets):
- Evidence: main result vs strongest baseline, seeds/error bars, ablations
- Limitations and threats to validity:
- Connections: builds on [[...]], contradicts [[...]]
- What I would try / how it applies to my work:
```

**Topics covered**

- Reading ML papers efficiently: 3-pass method
- ArXiv workflow: categories, daily digest, tracking
- Paper tools: Connected Papers, Semantic Scholar, Elicit
- Key conferences: NeurIPS, ICML, ICLR, ACL, EMNLP, COLM
- Research blogs: Lilian Weng, Sebastian Raschka, Karpathy
- Model leaderboards: LMArena (Chatbot Arena), LiveBench, task-specific leaderboards; contamination and saturation
- Community: HuggingFace Discord, EleutherAI, Reddit
- Knowledge management: Zettelkasten with Obsidian, Anki
- Building in public: blogging, sharing experiments

**Resources**

- [How to Read a Paper — Keshav](https://web.stanford.edu/class/ee384m/Handouts/HowtoReadPaper.pdf) — Paper reading method
- [Arxiv Sanity Preserver](https://arxiv-sanity-lite.com/) — Curated papers
- [Hugging Face Papers Feed](https://huggingface.co/papers) — Daily papers
- [Latent Space Podcast](https://www.latent.space/) — AI engineering podcast
- [Ahead of AI — Sebastian Raschka](https://magazine.sebastianraschka.com/) — Research newsletter
- [The Batch — DeepLearning.AI](https://www.deeplearning.ai/the-batch/) — Weekly AI news
- [Connected Papers](https://www.connectedpapers.com/) — Citation graph explorer
- [Obsidian](https://obsidian.md/) — Knowledge management

**Checkpoint ✅**

- [ ] Set up ArXiv daily digest and Semantic Scholar alerts
- [ ] Created Obsidian knowledge base with paper note templates
- [ ] Created 20 Anki cards and started review schedule
- [ ] Wrote first blog post draft on a course topic

---

## Day 39 — Capstone: Design

### Day 39 schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📋 Project Selection | Review 3 capstone options; choose one based on your interests and career goals; define specific scope and constraints |
| **Hour 2** | 📐 Architecture Design | Draw full system architecture diagram: all components, data flows, API boundaries; choose specific technologies for each layer |
| **Hour 3** | 📐 Architecture Design | Design LangGraph state schema and graph structure: define nodes, edges, conditional routing, human-in-the-loop points |
| **Hour 4** | 💻 Data Models | Define all Pydantic data models: request/response schemas, tool input/output schemas, memory schemas, evaluation schemas |
| **Hour 5** | 💻 Tool Schemas | Write all tool JSON schemas with detailed descriptions: design for maximum LLM selection accuracy; include error response schemas |
| **Hour 6** | 📋 Evaluation Plan | Define metrics (task completion, latency, cost, quality), create evaluation dataset (20+ test cases), set success criteria thresholds |
| **Hour 7** | 💻 Skeleton Code | Create project structure: empty functions with type hints and docstrings, test file stubs, configuration files, Dockerfile skeleton |
| **Hour 8** | 📝 Documentation | Write Architecture Decision Record (ADR) explaining all technology choices; create README skeleton with architecture diagram |

### Day 39 key concepts

**Design in the order that reduces risk.** Requirements and constraints first (users, latency budget, cost per task, data sensitivity), then the *evaluation set*, then the architecture. Writing 20+ test cases before any code forces you to define "done", exposes ambiguous requirements, and gives you a baseline the moment the first prototype runs. Architecture choices should be justified against those tests and constraints, which is exactly what an ADR records.

**Keep the agent state small and typed.** The LangGraph state is the contract between nodes. Put in it only what later nodes need (the question, the plan, accumulated findings, the draft, review feedback, counters for loop limits), give each field a single owner node, and use reducers (for example list concatenation) for fields that several parallel nodes append to. Large artefacts (documents, files) belong in storage, referenced by ID.

**Design tools for the model, not for the API.** Each tool should do one clear thing, have a name and description that say when to use it (and when not to), take few, well-typed arguments with enums where possible, and return compact, structured results including actionable errors ("order not found; ask the user for the order number"). Tool-selection accuracy depends more on these descriptions than on the prompt.

**Decide where humans sit.** Put human-in-the-loop at irreversible or high-cost actions (sending, paying, merging, deleting), not everywhere. Each interrupt should show the human exactly what will happen and let them approve, edit, or reject.

**Pick a capstone that exercises the whole stack** but has a narrow enough scope to finish in two days: one primary user flow, three to six tools, one human checkpoint, and an eval you can run in minutes.

```mermaid
flowchart TD
    S["START"] --> P["plan (reasoning model)"]
    P --> R["research (fast model + tools)"]
    R --> W["write draft"]
    W --> V{"review passes?"}
    V -->|"no, under 3 attempts"| R
    V -->|"yes"| H["human approval (interrupt)"]
    V -->|"no, 3 attempts reached"| H
    H --> E["END"]
```

### Day 39 worked examples

**Typed state, tool schema and graph skeleton (Hours 3-5).**

```python
# pip install langgraph pydantic
import operator
from typing import Annotated, Literal, TypedDict

from langgraph.graph import END, START, StateGraph
from pydantic import BaseModel, Field

class SearchArgs(BaseModel):
    """Search the web for recent, citable sources. Use for facts newer than the model's training data."""
    query: str = Field(description="Specific search query, 3-12 words")
    recency: Literal["day", "week", "month", "any"] = "any"
    max_results: int = Field(default=5, ge=1, le=10)

print(SearchArgs.model_json_schema())         # paste into the tool definition the LLM sees

class State(TypedDict):
    question: str
    plan: list[str]
    findings: Annotated[list[str], operator.add]   # reducer: parallel nodes append
    draft: str
    review: str
    attempts: int

def plan(state: State) -> dict:
    return {"plan": [f"find sources on: {state['question']}"], "attempts": 0}

def research(state: State) -> dict:
    return {"findings": [f"stub finding for {step}" for step in state["plan"]]}

def write(state: State) -> dict:
    return {"draft": " ".join(state["findings"]), "attempts": state["attempts"] + 1}

def review(state: State) -> dict:
    return {"review": "ok" if state["findings"] else "need more sources"}

def route(state: State) -> str:
    return "done" if state["review"] == "ok" or state["attempts"] >= 3 else "revise"

g = StateGraph(State)
for name, fn in [("plan", plan), ("research", research), ("write", write), ("review", review)]:
    g.add_node(name, fn)
g.add_edge(START, "plan")
g.add_edge("plan", "research")
g.add_edge("research", "write")
g.add_edge("write", "review")
g.add_conditional_edges("review", route, {"revise": "research", "done": END})
app = g.compile()          # add checkpointer=... and interrupt_before=[...] for human-in-the-loop

print(app.invoke({"question": "State of open-weight reasoning models"})["draft"])
```

**Eval case format (Hour 6).** JSON Lines, one case per line, with deterministic checks where possible and a rubric where not.

```json
{"id": "r-001", "input": "Compare FSDP and DeepSpeed ZeRO-3 for a 13B fine-tune on 8 GPUs",
 "must_contain": ["ZeRO-3", "FSDP"], "max_steps": 12, "max_cost_usd": 0.20,
 "rubric": "Mentions sharding of params, grads and optimizer state; gives a recommendation with a reason"}
```

**ADR template (Hour 8).**

```markdown
# ADR-003: Use LangGraph for orchestration
Status: Accepted (2026-01-10)
Context: Need conditional loops, human approval with pause/resume, and per-node tracing.
Decision: LangGraph StateGraph with a Postgres checkpointer.
Alternatives considered: CrewAI (less control over branching), custom asyncio (no persistence for free).
Consequences: + resumable runs, explicit state; - framework lock-in, team must learn graph model.
Revisit when: we need cross-service orchestration (consider a durable workflow engine).
```

### Day 39 capstone options

#### Option A — Autonomous Research Agent
- Multi-step agent: web search + code execution + document analysis
- **Architecture**: LangGraph supervisor → search/code/document subgraphs
- **Models**: o3-mini (planning), GPT-4o mini (execution)
- **Memory**: mem0 (cross-session) + Qdrant (document corpus)
- **Evaluation**: GAIA Level 1+2, LLM-as-judge
- **Deploy**: FastAPI (SSE) + LangGraph + LiteLLM + Langfuse + Docker

#### Option B — Multi-Agent SWE Assistant
- Full cycle: understand issue → explore codebase → fix → test → review
- **Agents**: planner + explorer + coder + test_writer + reviewer
- **Tools**: GitHub MCP, E2B sandbox, tree-sitter, doc search
- **Models**: Claude Sonnet (code), o3-mini (planning), GPT-4o mini (review)
- **Evaluation**: SWE-bench Lite (50 tasks), resolve rate vs cost
- **Deploy**: GitHub webhook → agent pipeline → auto-PR + LangSmith

#### Option C — Intelligent Customer Operations Platform
- Multi-agent support: router → FAQ + order-lookup + refund + escalation
- **RAG**: product catalog + policy docs with GraphRAG + Qdrant hybrid
- **Memory**: Zep for customer history, entity extraction, preferences
- **Safety**: LlamaGuard 3 + NeMo Guardrails
- **Evaluation**: task completion, escalation accuracy, RAGAs, latency
- **Deploy**: LangGraph + FastAPI SSE + Redis + Langfuse + Grafana

**Deliverables**

- [ ] System architecture diagram with data flow
- [ ] LangGraph state schema and graph structure diagram
- [ ] All Pydantic data models defined
- [ ] All tool JSON schemas written
- [ ] Evaluation plan with metrics, dataset, and success criteria
- [ ] Skeleton code structure (empty functions with type hints)
- [ ] Architecture Decision Record (ADR)

**Resources**

- [C4 Model — Architecture Diagramming](https://c4model.com/) — System design visualisation
- [ADR Templates](https://adr.github.io/) — Decision record format
- [Pydantic Docs](https://docs.pydantic.dev/) — Data model library
- [12-Factor App](https://12factor.net/) — Production app principles

**Checkpoint ✅**

- [ ] Selected capstone project and defined scope
- [ ] Created complete architecture diagram
- [ ] Defined all data models and tool schemas
- [ ] Created evaluation plan with 20+ test cases

---

## Day 40 — Capstone: Build & Deploy

### Day 40 schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 💻 Core Agent Loop | Implement the main agent loop: state management, tool dispatch, conditional routing; verify on 5 test cases end-to-end |
| **Hour 2** | 💻 Tool Implementation | Implement all tools with error handling: test each in isolation with unit tests, handle edge cases (timeout, invalid input, API errors) |
| **Hour 3** | 💻 Memory Integration | Wire up memory layer: short-term (session state in Redis) + long-term (vector store in Qdrant); verify persistence across sessions |
| **Hour 4** | 💻 Streaming & Frontend | Build SSE streaming endpoint with FastAPI; create simple HTML/JS frontend that displays streamed agent output in real-time |
| **Hour 5** | 💻 Safety & HITL | Add input/output guardrails (LlamaGuard or NeMo); implement human-in-the-loop at one critical decision point |
| **Hour 6** | 💻 Observability | Instrument with Langfuse/LangSmith: trace every node, log tool calls, track cost per run; verify traces are visible in dashboard |
| **Hour 7** | 🔨 Evaluation & Deploy | Run evaluation harness on full test set; compute final scores; write Dockerfile + docker-compose; verify reproducible setup |
| **Hour 8** | 📝 Final Documentation | Complete README: architecture diagram, setup steps, evaluation results, cost analysis, known limitations, future improvements |

### Day 40 key concepts

**Build a thin vertical slice first.** Get one request flowing end to end (API → agent → one tool → answer → trace) before adding the second tool, memory, or streaming. Integration problems (auth, serialisation, async boundaries, timeouts) show up only when components meet, so meet them early. Then add capabilities one at a time and re-run the eval after each.

**The eval harness is the definition of done.** Run it locally and in CI, record pass rate, cost per task and p95 latency, and compare against the thresholds you set on Day 39. A change that improves one metric and regresses another is a decision to document, not a silent merge.

**Reproducibility.** Pin dependency versions, pin model versions (dated model IDs, not floating aliases), keep prompts in version control, and make `docker compose up` the only setup step. Configuration comes from environment variables, never from code (12-factor), and secrets never enter images or logs.

**Ship the README as a product page.** Architecture diagram, a 60-second quick start, evaluation results with cost, known limitations, and what you would do next. Interviewers and reviewers read this first.

### Day 40 worked examples

**docker-compose for the app and its stateful dependencies (Hour 7).**

```yaml
# docker-compose.yml
services:
  api:
    build: .
    ports: ["8000:8000"]
    env_file: .env                      # OPENAI_API_KEY, LANGFUSE_* etc. (not committed)
    environment:
      REDIS_URL: redis://redis:6379/0
      QDRANT_URL: http://qdrant:6333
    depends_on: [redis, qdrant]
  redis:
    image: redis:7
  qdrant:
    image: qdrant/qdrant
    ports: ["6333:6333"]
    volumes: ["qdrant_data:/qdrant/storage"]
volumes:
  qdrant_data:
```

```dockerfile
# Dockerfile
FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY src/ src/
USER nobody
CMD ["uvicorn", "src.app:app", "--host", "0.0.0.0", "--port", "8000"]
```

**Browser client for the SSE endpoint (Hour 4).**

```html
<pre id="out"></pre>
<script>
  const out = document.getElementById("out");
  const es = new EventSource("/chat?q=" + encodeURIComponent("Where is my order?"));
  es.onmessage = (e) => {
    const ev = JSON.parse(e.data);
    if (ev.type === "token") out.textContent += ev.text;
    if (ev.type === "done") es.close();      // otherwise EventSource auto-reconnects
  };
</script>
```

**Eval harness that fails CI below threshold (Hour 7).**

```python
# eval/run_eval.py   ->   python eval/run_eval.py --min-pass 0.85 --max-cost 0.10
import argparse
import json
import pathlib
import statistics
import sys
import time

from src.agent import run_agent        # returns an object with .answer, .cost_usd, .steps

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--min-pass", type=float, default=0.85)
    ap.add_argument("--max-cost", type=float, default=0.10)
    args = ap.parse_args()

    cases = [json.loads(l) for l in pathlib.Path("eval/cases.jsonl").read_text().splitlines() if l.strip()]
    results = []
    for case in cases:
        t0 = time.perf_counter()
        out = run_agent(case["input"])
        ok = all(s.lower() in out.answer.lower() for s in case.get("must_contain", []))
        ok = ok and out.steps <= case.get("max_steps", 99)
        results.append({"id": case["id"], "ok": ok, "cost": out.cost_usd,
                        "latency": time.perf_counter() - t0})

    pass_rate = sum(r["ok"] for r in results) / len(results)
    mean_cost = statistics.mean(r["cost"] for r in results)
    p95 = sorted(r["latency"] for r in results)[int(0.95 * (len(results) - 1))]
    print(json.dumps({"pass_rate": round(pass_rate, 3), "mean_cost_usd": round(mean_cost, 4),
                      "p95_latency_s": round(p95, 2),
                      "failed": [r["id"] for r in results if not r["ok"]]}, indent=2))
    return 0 if pass_rate >= args.min_pass and mean_cost <= args.max_cost else 1

if __name__ == "__main__":
    sys.exit(main())
```

**Implementation checklist**

- [ ] Core agent loop working end-to-end on 5+ test cases
- [ ] All tools implemented, tested in isolation, and error-handled
- [ ] Memory layer integrated: short-term (session) + long-term (vector)
- [ ] Streaming responses via SSE to HTML/JS frontend
- [ ] Human-in-the-loop at one critical decision point
- [ ] Input + output guardrails active
- [ ] Full observability: Langfuse/LangSmith tracing on every run
- [ ] Evaluation harness running and producing scores
- [ ] Dockerfile + docker-compose for reproducible setup
- [ ] README with architecture diagram, setup, and eval results

**Resources**

- [LangGraph Templates](https://github.com/langchain-ai/langgraph-example) — Starter projects
- [OpenAI Agents SDK Examples](https://github.com/openai/openai-agents-python/tree/main/examples) — Agent examples
- [E2B Code Interpreter Docs](https://e2b.dev/docs) — Sandboxed execution
- [Langfuse Self-Hosted](https://langfuse.com/docs/deployment/self-host) — Self-host observability
- [Modal — Serverless GPU](https://modal.com/) — GPU deployment
- [Hugging Face Spaces](https://huggingface.co/spaces) — Free hosting
- [Docker Compose Docs](https://docs.docker.com/compose/) — Multi-container setup

**Checkpoint ✅**

- [ ] Agent works end-to-end with tools, memory, and streaming
- [ ] Guardrails and HITL are functional
- [ ] Evaluation scores meet defined thresholds
- [ ] Docker setup runs with `docker-compose up`
- [ ] README is complete and comprehensive

---

## Week 6 Summary

### Key Concepts Mastered
| Day | Core Concept | Key Takeaway |
|-----|-------------|--------------|
| 35 | Reasoning Models | Test-time compute (longer reasoning, voting, verifiers) buys accuracy on checkable multi-step tasks; GRPO trains it without a critic; route only hard queries to reasoning models |
| 36 | Alternative Architectures | MoE gives better quality per FLOP; SSMs (Mamba) have linear complexity but attention still wins for most NLP tasks |
| 37 | Distributed Training | FSDP (ZeRO-3) enables training models that don't fit on one GPU; Flash Attention is essential for efficient training |
| 38 | Research Workflow | 3-pass paper reading + Obsidian + Anki = sustainable knowledge accumulation; community engagement accelerates learning |
| 39 | Capstone Design | Requirements and an eval set first, then architecture; small typed state, model-friendly tools, and human approval only at irreversible steps |
| 40 | Capstone Build | Integration is harder than individual components; streaming + observability + safety = production-ready |

### Final Course Deliverables
- [ ] Comprehensive capstone project with full documentation
- [ ] Architecture Decision Record (ADR)
- [ ] Evaluation report with benchmark scores
- [ ] Docker deployment with reproducible setup
- [ ] Blog post on a course topic
- [ ] Obsidian knowledge base with 30+ paper notes
- [ ] 100+ Anki cards covering the full curriculum

---

## What's Next: Post-Course Roadmap

### Immediate (Weeks 7-8)
- Refine capstone project based on self-evaluation
- Write 2-3 blog posts sharing learnings
- Contribute to one open-source project (HuggingFace, LangGraph, or MCP server)

### Short-term (Months 2-3)
- Build a portfolio of 3 polished AI projects
- Take Stanford CS336 (Language Modeling from Scratch) for deeper pretraining knowledge
- Read 2 papers per week and add to Obsidian knowledge base

### Long-term (Months 4-6)
- Publish original experiments or benchmarks
- Develop expertise in a niche (reasoning, multi-agent, multimodal)
- Prepare for AI engineering interviews with system design practice

### Essential Books for Continued Learning
| Book | Author | Focus |
|------|--------|-------|
| Build a Large Language Model (From Scratch) | Sebastian Raschka | LLM internals |
| AI Engineering | Chip Huyen | Production LLM apps |
| Designing ML Systems | Chip Huyen | ML systems at scale |
| NLP with Transformers | Tunstall, Werra, Wolf | Practical HuggingFace |
| Deep Learning | Goodfellow, Bengio, Courville | Theoretical foundations |

### Stay Current
- [Hugging Face Papers](https://huggingface.co/papers) — Daily
- [Latent Space Podcast](https://www.latent.space/) — Weekly
- [Ahead of AI Newsletter](https://magazine.sebastianraschka.com/) — Monthly
- [LMArena (Chatbot Arena)](https://lmarena.ai/) — Track model rankings by human preference

---

## Review questions

### Reasoning Models & Advanced Architectures (Q1–Q10)

**1. Your company wants to use OpenAI's o1/o3 reasoning model for a production application. It's 10× more expensive and 5× slower than GPT-4o. When does the cost/latency trade-off make sense?**

**When reasoning models are worth it**: (1) **High-value, low-volume tasks**: Legal contract analysis ($500/contract value vs $0.50 extra model cost), medical diagnosis support, complex financial modeling. The cost of a wrong answer far exceeds the model cost. (2) **Multi-step reasoning tasks**: Mathematical proofs, multi-hop research questions, complex code generation with algorithmic reasoning. OpenAI reported o1 at 83% on AIME 2024 (consensus over 64 samples; about 74% single-sample) versus about 12% for GPT-4o. For tasks where accuracy is binary (right/wrong, not degrees of quality), the reasoning model's accuracy advantage is decisive. (3) **Batch processing**: If results aren't needed in real-time, use o3-mini (faster, cheaper) with the Batch API (50% discount). A 5-second response time doesn't matter for overnight processing. **When NOT to use**: (1) **Simple tasks**: Classification, extraction, summarization — GPT-4o or GPT-4o-mini handles these equally well. Reasoning overhead is wasted. (2) **Latency-sensitive**: Real-time chatbots, autocomplete, interactive applications. 10+ second response times are unacceptable for interactive use. (3) **High-volume**: illustratively, 1M requests/day at $0.06/request = $60K/day, versus about $1.5K/day on a small fast model. **Architecture**: Route by task complexity. Use a classifier: simple queries → GPT-4o-mini, medium → GPT-4o, complex reasoning → o3-mini. Only 5-10% of queries should hit the reasoning model. **Cost math** (launch list prices; check current pricing): if 10% of queries need o3-mini ($1.10/M input, $4.40/M output) and 90% use GPT-4o-mini ($0.15/$0.60), the blended per-token price is about 0.1 × 1.10 + 0.9 × 0.15 ≈ $0.25/M input, roughly 78% cheaper than sending everything to o3-mini, before counting the reasoning tokens o3-mini would spend on easy queries.

---

**2. You're evaluating DeepSeek-R1 (open-source reasoning model) vs OpenAI o1. DeepSeek-R1 is free to self-host but requires significant GPU resources. Compare them for a coding assistant use case.**

**DeepSeek-R1**: Architecture: trained with pure RL (GRPO) on reasoning tasks. Available as distilled versions (1.5B, 7B, 8B, 14B, 32B, 70B from Qwen and Llama bases) and the full 671B MoE model. Performance: matches or exceeds o1-preview on math (AIME: 79.8%) and coding (Codeforces: 96.3 percentile for 671B). Open-weights (MIT license). **For a coding assistant**: (1) **DeepSeek-R1-Distill-32B**: Best balance for self-hosting. Runs on 2× A100 40GB (or 1× A100 80GB with quantization). Quality approaches o1-preview on coding tasks. Cost: a fixed infrastructure bill regardless of volume. Break-even = monthly GPU cost ÷ API cost per request, computed with your real token counts (reasoning traces are long, which raises the API cost per request). (2) **Reasoning trace exposure**: DeepSeek-R1 shows its full reasoning in `<think>` tags. This is valuable for debugging and for users who want to see the model's thought process. o1 hides reasoning tokens. (3) **Customization**: Can fine-tune R1 distilled models on your codebase patterns. Can't fine-tune o1. (4) **Latency**: Self-hosted R1-32B with vLLM: ~2-5s for coding tasks. o1 API: ~5-15s (variable). Self-hosted can be faster. (5) **Quality comparison**: For production coding assistant: o1 is more reliable on diverse tasks. R1 excels on competitive programming but may struggle on enterprise code patterns it wasn't trained on. (6) **Recommendation**: Start with o1 API for quality validation. Once you confirm reasoning models improve your use case, evaluate R1 self-hosted for cost reduction. Use R1 distilled models for cost-sensitive, high-volume scenarios.

---

**3. A researcher proposes using Chain-of-Thought (CoT) prompting as an alternative to reasoning models like o1. "Why pay 10× more when CoT does the same thing?" Explain the difference.**

**Fundamental difference**: CoT prompting adds "Let's think step by step" to a standard model. Reasoning models (o1, R1) are trained with RL specifically to reason — their reasoning is internalized, not prompted. (1) **Training vs prompting**: CoT with GPT-4o: the model generates reasoning text because you asked it to. It's still using the same weights trained for next-token prediction. The reasoning is a "performance": it pattern-matches what step-by-step reasoning looks like. o1/R1: trained with RL where the reward signal is correctness of the final answer. The model learned that longer, more careful reasoning leads to correct answers. The reasoning is functional, not performative. (2) **Quality difference**: On AIME 2024, OpenAI reported roughly 12% for GPT-4o, 83% for o1 (with consensus voting) and 96.7% for o3. The gap is enormous for hard reasoning tasks. CoT helps on medium-difficulty problems but plateaus. Reasoning models scale — they can "think longer" for harder problems (more reasoning tokens = better accuracy). (3) **Compute-time scaling**: o1/o3 can allocate more inference-time compute to harder problems. The model generates more reasoning tokens when the problem is harder. A prompted model was never trained to spend more tokens on harder problems, so its reasoning length adapts poorly to difficulty. (4) **Self-correction**: Reasoning models can backtrack within their reasoning: "Wait, that's wrong. Let me reconsider..." GPT-4o with CoT rarely self-corrects — it commits to its first reasoning path. (5) **When CoT is sufficient**: Simple reasoning (2-3 steps), classification with justification, well-defined domains where the model has strong pretraining knowledge. For these, CoT closes 80% of the gap at 10% of the cost. (6) **Cost-effective approach**: Use CoT with GPT-4o for most tasks. Reserve reasoning models for tasks where CoT demonstrably fails (verified on your evaluation set).

---

**4. You're designing a Mixture-of-Experts (MoE) model. How do you decide the number of experts, experts per token, and routing strategy?**

**Design decisions**: (1) **Number of experts**: More experts = more total parameters = more knowledge capacity, but only active parameters determine compute cost. DeepSeek-V3: 256 experts (fine-grained). Mixtral: 8 experts. Trade-off: more experts give finer specialization but require more memory (all experts loaded). Rule of thumb: start with 8-16 for models <100B total params, 64-256 for larger models. (2) **Experts per token (top-k)**: Mixtral: top-2 of 8. DeepSeek-V3: top-8 of 256. Higher k = more compute per token but better quality. Lower k = faster but may miss relevant expert knowledge. Top-2 is a common choice. Top-1 (Switch Transformer) minimises compute and communication and works with good load balancing, but each token gets less capacity and a routing mistake has no second expert to soften it. (3) **Routing strategy**: (a) **Token-choice routing**: Each token picks its top-k experts. Simple but causes load imbalance — popular experts get overloaded. (b) **Expert-choice routing**: Each expert picks its top-k tokens. Guarantees load balance but some tokens may not be selected by any expert. (c) **DeepSeek's auxiliary loss-free balancing**: Uses a bias term added to router logits. The bias is updated to balance load without affecting the training loss. Avoids the quality degradation of auxiliary loss-based balancing. (4) **Load balancing**: Without balancing, 1-2 experts receive most tokens (expert collapse). All other experts are wasted. Solutions: auxiliary balance loss (adds a penalty for imbalanced routing), expert capacity factor (limits tokens per expert, drops excess). (5) **Shared experts**: Each DeepSeek-V3 MoE layer has 1 shared expert (always active) plus 256 routed experts, of which 8 are selected per token. The shared expert handles common patterns, freeing routed experts for specialization. (6) **Memory vs compute**: 256 experts × expert_params = total params in memory. But only top-8 active = compute of a much smaller model. MoE is "memory-rich, compute-efficient."

---

**5. Your team is excited about State Space Models (SSMs) like Mamba as a "replacement for Transformers." Should you switch your production system from a Transformer-based LLM to Mamba? Evaluate the trade-offs.**

**SSM/Mamba advantages**: (1) **Linear complexity**: Mamba processes sequences in O(n) time and memory vs Transformer's O(n²) for attention. For very long sequences (100K+ tokens), this is dramatically faster. (2) **No KV cache**: SSMs don't have key-value caches that grow with sequence length. Memory usage during generation is constant regardless of context length. This eliminates the KV cache bottleneck that limits Transformer throughput. (3) **Fast inference**: Constant-time per token generation (no attention over growing context). Throughput stays constant regardless of sequence position. **Transformer advantages**: (1) **In-context learning**: Transformers excel at learning from examples in the prompt (few-shot, RAG). The attention mechanism directly compares query tokens to context tokens. SSMs compress context into a fixed-size state — they can "forget" important details from early in the context. (2) **Retrieval tasks**: "Find the information from paragraph 3 that answers question X" requires looking back at specific positions. Attention does this naturally. SSMs must encode all relevant information into the state as they process — they can't "look back." (3) **Quality at scale**: Pure SSM language models have been released mostly at small to mid scale (for example 7B models such as Falcon Mamba and Codestral Mamba), and the largest SSM-based models are hybrids such as Jamba. None has displaced frontier Transformers on general quality. (4) **Ecosystem**: All major LLMs (GPT-4o, Claude, LLaMA, Gemini) are Transformers. Tools, optimizations (Flash Attention, vLLM), and fine-tuning infrastructure are Transformer-oriented. **Hybrid approaches**: Jamba (AI21) combines Transformer layers with Mamba layers. Mamba layers handle long-range dependencies efficiently; Transformer layers handle retrieval and in-context learning. **Recommendation**: Don't switch. Transformers with long-context optimizations (Flash Attention, GQA, sliding window) handle most production needs. Watch SSMs for specialized use cases (very long documents, streaming data) and adopt when/if they reach Transformer quality at scale.

---

**6. Explain how GRPO (Group Relative Policy Optimization) works and why DeepSeek used it instead of PPO for training R1.**

**PPO's problem**: PPO (Proximal Policy Optimization) used in standard RLHF requires a critic/value model that estimates the expected reward for each state. This critic: (1) Is expensive — almost as large as the policy model (doubles GPU memory). (2) Is hard to train well — value estimation in language is noisy. (3) Creates training instability — bad value estimates lead to bad policy updates. **GRPO's solution**: Eliminate the critic entirely. Instead of estimating a baseline with a value model, use the group of sampled responses AS the baseline. Algorithm: (1) Given a prompt, sample a group of G responses from the policy (e.g., G = 16-64). (2) Score all G responses; for R1 the rewards were rule-based (answer correctness and output format), though a learned reward model also works. (3) Compute advantage for each response: `A_i = (r_i - mean(r)) / std(r)`. The advantage is relative to the group — no critic needed. (4) Update the policy to increase probability of high-advantage responses and decrease low-advantage ones. (5) Apply KL penalty against the reference model to prevent drift. **Why it works**: (1) The group mean serves as a natural baseline — responses better than average get positive advantage, worse get negative. (2) No value model to train = half the GPU memory, simpler training loop. (3) Variance reduction through group statistics is surprisingly effective. **DeepSeek's implementation**: R1-Zero applied GRPO directly to the base model with no SFT at all, and learned to reason through trial and error. R1 then added a small "cold-start" SFT set of long reasoning examples before RL to fix readability and language mixing, followed by further RL and SFT rounds. Emergent behaviors: self-verification ("let me check"), self-correction ("wait, that's wrong"), and extended reasoning chains appeared naturally from the RL objective. **Trade-off**: GRPO needs a whole group of samples per prompt, increasing generation compute per training step. But removing the critic more than compensates.

---

**7. Your company runs inference on multiple model architectures (dense Transformer, MoE, and SSM). How do you design a unified serving infrastructure?**

**Unified serving architecture**: (1) **Abstraction layer**: Deploy a model gateway (LiteLLM, custom) that presents a uniform OpenAI-compatible API regardless of backend. Clients call `/v1/chat/completions` — they don't know or care about the model architecture. (2) **Architecture-specific backends**: (a) **Dense Transformers** (LLaMA, Mistral 7B): vLLM with PagedAttention. Standard KV cache management. (b) **MoE** (Mixtral, DeepSeek-V3): vLLM with expert parallelism. All experts loaded in memory. Consider expert offloading for memory-constrained setups. DeepSeek-V3 (671B) needs 8× H100 for BF16. (c) **SSM/Mamba and hybrids**: Serving support arrived later than for Transformers; recent vLLM releases support Mamba-family and hybrid models such as Jamba, but verify your exact model and version. Memory management is simpler (a fixed-size state per sequence instead of a growing KV cache). (3) **Resource allocation**: Dense 7B: 1× A100 (16GB weights + KV cache). MoE 8×7B: about 94 GB of BF16 weights (46.7B params), so 2× A100 80GB, or 1× with 4-bit quantisation; compute per token is like a ~13B dense model. Mamba 3B: 1× A100 or even high-end consumer GPU. (4) **Routing**: Smart model selection based on task: long-context document processing → Mamba (efficient at length). General chat/reasoning → Dense Transformer. Knowledge-intensive → MoE (more capacity per FLOP). (5) **Monitoring**: Unified metrics across architectures: tokens/sec, latency, memory utilization. Architecture-specific metrics: KV cache usage (Transformer), expert load balance (MoE), state size (SSM). (6) **Containerization**: Each model in its own Docker container with architecture-specific dependencies. Kubernetes for orchestration, GPU scheduling, and auto-scaling.

---

**8. You're training a model and need to decide between standard fine-tuning, RLHF (PPO), DPO, and GRPO. Create a decision framework.**

**Decision framework**: (1) **SFT (Supervised Fine-Tuning)**: Use when: you have (instruction, desired_output) pairs. Goal: teach the model a new task, format, or domain. Requires: 1K-100K labeled examples. Result: model learns to produce outputs like your examples. Limitation: can only be as good as your data — doesn't discover novel solutions. Always start here. (2) **DPO (Direct Preference Optimization)**: Use when: you have preference pairs (chosen > rejected). Goal: align the model to prefer certain response styles, improve quality beyond SFT. Requires: 5K-50K preference pairs. Apply AFTER SFT. Simpler than PPO — no reward model or RL loop. Best for: style alignment, safety improvement, quality refinement. Limitation: offline algorithm — uses fixed preference data, can't explore. (3) **PPO (RLHF)**: Use when: you need online exploration — the model generates responses and gets feedback in real-time. Goal: optimize for a complex reward signal that's hard to capture in static data. Requires: trained reward model + significant compute (policy + value + reward models). Best for: complex, nuanced behaviors that emerge through exploration. Limitation: training instability, expensive (3-4 model copies), reward hacking risk. (4) **GRPO**: Use when: you want RL-like training without the complexity of PPO. Goal: same as PPO but without a critic model. Requires: a reward signal (often a rule-based verifier for math or code) + ability to sample many responses per prompt. Best for: reasoning tasks where correctness is verifiable (math, code). Limitation: higher sample cost (a group of samples per prompt, commonly 8-64). **Typical pipeline**: SFT (teach the task) → DPO (refine quality) → done for most applications. Add PPO/GRPO only for reasoning-heavy tasks where exploration discovers novel solutions.

---

**9. During distributed training of a 70B model across 8 GPUs, you notice GPU utilization is only 40%. The remaining 60% is communication overhead. How do you diagnose and fix this?**

**Diagnosis**: Low GPU utilization during distributed training means GPUs spend more time waiting for data transfer than computing. **Communication bottleneck analysis**: (1) **Tensor Parallelism (TP)**: Splits each layer across GPUs. In Megatron-style TP each transformer layer needs two all-reduces in the forward pass (after attention and after the MLP) and two in the backward pass; with 80 layers that is about 320 all-reduces per step, each on the critical path. If GPUs are connected via PCIe (32GB/s) instead of NVLink (900GB/s for H100), communication dominates. Diagnosis: check `nvidia-smi topo -m` — NVLink connections show "NV#", PCIe shows "PIX/PHB". (2) **Data Parallelism (DP) / FSDP**: Gradients are all-reduced after each step. With 70B parameters, gradients are about 140 GB in BF16 (280 GB in FP32) that must be reduced every step; at PCIe-class bandwidth (tens of GB/s) that alone costs several seconds per step. (3) **Pipeline Parallelism (PP)**: Bubbles — GPUs sit idle waiting for their pipeline stage. Bubble fraction = (p-1)/(p-1+m) where p=pipeline stages, m=micro-batches. With p=8, m=8: 47% bubble overhead. **Fixes**: (1) **NVLink/InfiniBand**: Ensure GPUs are connected via NVLink (intra-node) and InfiniBand (inter-node). H100 NVLink offers up to 900 GB/s of total bandwidth per GPU, versus tens of GB/s per direction over PCIe: an order of magnitude or more. (2) **Increase micro-batch size**: Larger batches amortize communication cost. If batch = 1: compute 5ms, communicate 10ms (33% util). If batch = 8: compute 40ms, communicate 10ms (80% util). (3) **Overlap communication with computation**: ZeRO Stage 3 overlaps gradient communication with backward pass of next layer. Flash Attention reduces per-layer compute time, making overlap harder — may need to tune bucket sizes. (4) **Mixed parallelism strategy**: Use TP within a node (NVLink is fast) and DP/PP across nodes (minimize inter-node communication). (5) **Gradient compression**: Use FP16 or even INT8 for gradient communication. 2-4× less data to transfer. (6) **Reduce TP degree**: TP=8 requires 8-way AllReduce per layer. TP=4 + DP=2 reduces per-layer communication. Find optimal TP/DP/PP combination for your hardware topology.

---

**10. Your 7B model trains well on 8 GPUs but fails when scaling to 64 GPUs (8 nodes). Training loss spikes and doesn't converge. What's happening?**

**Common multi-node training failures**: (1) **Learning rate scaling**: With 64 GPUs, effective batch size is 8× larger. The linear scaling rule (multiply LR by 8 when going from 8 to 64 GPUs) is an SGD-era heuristic; for Adam-style optimizers square-root scaling or re-tuning is more common, and too-high LR causes loss spikes. Fix: use LR warmup — start at low LR, linearly increase over 1000-2000 steps to the target LR. This gives the model time to adjust to the large batch. (2) **Gradient synchronization errors**: If AllReduce operations fail silently or have numerical precision issues across nodes, gradients become inconsistent. Diagnosis: log gradient norms per GPU — they should be nearly identical. If they diverge, there's a communication issue. Fix: verify NCCL version compatibility across nodes, check InfiniBand health. (3) **Batch size too large**: Very large batches (>1M tokens) can cause optimization difficulties. The gradient estimate becomes too smooth — the model doesn't explore the loss landscape well. Fix: gradient accumulation — each GPU processes small micro-batches, accumulate gradients, AllReduce less frequently. (4) **Mixed precision instability**: BF16 training is more numerically stable than FP16, but at scale, loss scaling issues emerge. Check for NaN/Inf in gradients. Fix: use BF16 (not FP16), apply gradient clipping (max_norm=1.0), use loss scaling for FP16. (5) **Data loading bottleneck**: 64 GPUs need 64× the data throughput. If data loading can't keep up, some GPUs get stale or empty batches. Fix: pre-tokenized data in memory-mapped format (numpy mmap), distributed data sampler, multiple data loading workers per GPU. (6) **Network topology**: Ensure NCCL ring AllReduce uses optimal topology. On multi-node: hierarchical AllReduce (reduce within node via NVLink, then across nodes via InfiniBand). NCCL picks ring or tree algorithms automatically; `NCCL_DEBUG=INFO` shows the detected topology, and `NCCL_ALGO` can override the algorithm while debugging.

---

### Research Workflow & Staying Current (Q11–Q16)

**11. A new paper claims a 50% improvement over the previous SOTA on a popular benchmark. You're deciding whether to adopt their method. What's your evaluation checklist?**

**Evaluation checklist**: (1) **Reproduce the baseline**: Does their reported baseline match the official published results? If their baseline is 10% lower than the published number, their "improvement" may just be a correctly-run baseline. Red flag: they reimplemented the baseline instead of using official code. (2) **Benchmark validity**: (a) Is the benchmark contaminated? If test data leaked into training data (common with MMLU, GSM8K), results are meaningless. Check if they tested for contamination. (b) Is the benchmark saturated? If SOTA is already 98%, a 50% error reduction (99%) may not generalize. (c) Do they test on multiple benchmarks? Single-benchmark improvements often don't transfer. (3) **Evaluation methodology**: (a) Do they report confidence intervals or multiple runs? A single run could be a lucky seed. (b) Is the evaluation setup identical (same splits, same metrics, same post-processing)? (c) Did they tune hyperparameters on the test set? (even indirect tuning through many submissions). (4) **Cost and complexity**: What's the compute cost? If the method requires 10× more compute for 50% quality improvement, is it practical? What's the implementation complexity? Can it be integrated into existing systems? (5) **Ablation studies**: Do they show which component causes the improvement? If they changed 5 things simultaneously, you don't know what works. (6) **Reproducibility**: Is the code released? Are the models available? Can you run their experiments yourself? If not, be skeptical. (7) **Independent verification**: Wait 2-4 weeks for the community to reproduce. Check Twitter/X, Papers With Code discussions, and independent blog posts. (8) **Practical impact**: Even if the improvement is real, does it matter for your use case? Run their method on YOUR data and measure improvement on YOUR metrics.

---

**12. You need to read and understand 5 research papers per week to stay current. How do you efficiently extract value from papers?**

**Efficient paper reading system**: (1) **Triage (2 min per paper)**: Read title + abstract + figures. Ask: is this relevant to my work? Does it introduce a genuinely new idea or is it incremental? Score 1-5 on relevance. Only deep-read 4-5 scored papers. Use Hugging Face Daily Papers or Semantic Scholar alerts for discovery. (2) **Three-pass reading**: Pass 1 (10 min): Introduction + conclusion + figure/table captions. Understand: what problem, what solution, what results. Pass 2 (20 min): Method section + key experiments. Understand: how does it work, is the evaluation convincing? Pass 3 (30 min, only for important papers): Implementation details, proofs, ablations. For reproduction. (3) **Note-taking template**: For each paper: `Problem: [one sentence]. Key insight: [one sentence]. Method: [3-5 bullet points]. Results: [key numbers vs baselines]. Limitations: [what they don't address]. Relevance to me: [how I could use this].` Store in Obsidian/Notion with tags. (4) **Paper discussion group**: Weekly 30-min meeting where each person presents one paper in 5 minutes. Forces you to distill the key insight. Exposes you to papers outside your area. (5) **Implementation learning**: For the most impactful paper each week, implement the key algorithm or run their code. Reading gives 30% understanding, implementing gives 80%. (6) **Connect papers**: Maintain a knowledge graph of papers. Link related work: "Paper A's method is an improvement on Paper B, which was inspired by Paper C." This builds conceptual understanding, not just factoid knowledge. (7) **Tools**: Semantic Scholar for search + alerts, Connected Papers for citation graphs, ChatGPT/Claude for explaining dense math sections, Zotero for reference management.

---

**13. You want to contribute to open-source AI research but have limited compute (one A100 GPU). What research directions are feasible?**

**Feasible research with 1× A100**: (1) **Fine-tuning and alignment**: QLoRA fine-tuning of 7B-70B models is entirely feasible. Research directions: new fine-tuning techniques, data mixture optimization, alignment methods (DPO variants), training on specialized domains. (2) **Evaluation and benchmarking**: Create new benchmarks for underserved areas (multilingual, domain-specific, safety). Run existing models on your benchmark. This requires only inference, which is cheap. High-impact: benchmarks like MMLU, MT-Bench, and GAIA became widely cited. (3) **Inference optimization**: Quantization research (new quantization methods, quality analysis), speculative decoding improvements, KV cache compression. Test on models that fit on 1 GPU. (4) **Prompting and reasoning**: New prompting techniques, chain-of-thought analysis, in-context learning studies. Requires only API calls or inference on small models. (5) **Data-centric research**: Data quality analysis, training data curation techniques, synthetic data generation and filtering. The Phi series showed data quality beats model size — this is a rich area. (6) **Small model research**: Push the quality frontier for 1B-3B models. Models that run on phones/edge devices are commercially important. Fine-tune SmolLM, Phi-3.5-mini, or Qwen2.5-1.5B on specific tasks. (7) **Agent architecture**: Design and evaluate agent architectures (memory systems, tool use patterns, planning algorithms). Inference-only research using API-based models. (8) **Reproduction studies**: Reproduce and validate claims from high-profile papers. Extremely valuable for the community and teaches you deeply. (9) **Distillation**: Distill capabilities from large models (GPT-4o, R1) into smaller models. Requires generating training data from the teacher (API cost) and training the student (fits on 1 GPU).

---

**14. You read about a promising technique in a paper and want to test if it works for your production system. Design an experiment pipeline.**

**Experiment pipeline**: (1) **Hypothesis**: State clearly what you expect: "Technique X will improve metric Y by Z% on our task." Example: "Replacing our RAG retriever with ColBERT will improve NDCG@10 by 15% on our legal search benchmark." (2) **Baseline**: Run the current production system on your evaluation set. Record all metrics: quality (accuracy, F1, NDCG), latency, cost, throughput. This is your baseline. Document: model version, prompt version, data version. (3) **Minimal implementation**: Implement the technique with minimal changes. Don't refactor, don't optimize — just make it work. If it requires significant engineering, implement a simplified version first to validate the concept. (4) **Controlled evaluation**: Same evaluation set, same metrics, same judging criteria. Only one variable changes (the technique). If you change the technique AND the model AND the prompt, you can't attribute improvement. (5) **Statistical significance**: Run experiments multiple times (for non-deterministic models). Report mean ± std. For A/B comparisons, use paired t-test or bootstrap confidence intervals. Minimum: 100 test examples. Preferred: 500+. (6) **Ablations**: If the technique has multiple components, test each independently. Understand which part drives the improvement. (7) **Cost-benefit analysis**: Improvement: +15% NDCG. Cost: +200ms latency, +30% compute cost. Is this trade-off acceptable? Present to stakeholders with data. (8) **Gradual rollout**: If results are positive: deploy to 5% of traffic (canary). Monitor production metrics for 1 week. If stable: 25% → 50% → 100%. (9) **Documentation**: Record everything: hypothesis, method, results, conclusions, code changes. Even negative results are valuable — prevent future teams from repeating failed experiments.

---

**15. Your manager asks you to "build something with the latest AI model" (vague request). How do you turn this into a concrete, valuable project?**

**Framework for turning vague requests into valuable projects**: (1) **Identify business pain points**: Don't start with the technology — start with problems. Interview 3-5 team members/stakeholders: "What takes the most time in your daily work? What repetitive tasks frustrate you? Where do errors happen most?" Look for: manual data processing, repetitive writing, information retrieval, decision-making with insufficient data. (2) **Match problems to AI capabilities**: Map identified problems to what current AI models do well: (a) Text generation: report writing, email drafting, documentation. (b) Information extraction: parsing documents, categorizing tickets, extracting data from PDFs. (c) Search/retrieval: internal knowledge base Q&A, code search, document discovery. (d) Reasoning: data analysis, troubleshooting, decision support. (3) **Evaluate feasibility**: For each candidate project, score: (a) Business value (1-5): how much time/money saved? (b) Technical feasibility (1-5): can current models do this? (c) Data availability (1-5): do we have the data needed? (d) Risk (1-5): what happens if the AI is wrong? Pick the highest (value × feasibility × data) with acceptable risk. (4) **Build an MVP in 1 week**: Use existing APIs (OpenAI, Anthropic) — don't self-host for MVP. Build the simplest version: single prompt + API call + basic UI (Streamlit/Gradio). Demo to 3 users, collect feedback. (5) **Measure impact**: Track: time saved per task, error rate reduction, user satisfaction, cost. Present ROI to manager with specific numbers. (6) **Iterate**: Improve based on user feedback. Add features that users actually need, not what seems technically impressive.

---

**16. You need to present your AI project to non-technical executives. How do you communicate the value, limitations, and risks effectively?**

**Communication framework**: (1) **Lead with business impact**: "This system reduces document review time from 4 hours to 15 minutes per case, saving $200K annually." Don't lead with "We implemented RAG with hybrid retrieval and cross-encoder reranking." Executives care about: revenue impact, cost savings, risk reduction, competitive advantage. (2) **Demo over description**: Show the system working on a real example. Let them try it. Seeing is believing. Prepare 3 demo scenarios: one easy (wow factor), one medium (realistic), one edge case (to show you've thought about limitations). (3) **Honest limitations**: "The system is correct 92% of the time. For the remaining 8%, it gracefully escalates to a human reviewer." Frame limitations as managed risks, not showstoppers. Show you have monitoring and fallback mechanisms. (4) **Risk framing**: Don't say "The model hallucinates." Say "Like any AI system, it can occasionally generate incorrect information. We've implemented three verification layers to catch errors before they reach customers, and we monitor quality continuously." (5) **Cost transparency**: Total cost: infrastructure ($X/month) + API calls ($Y/month) + maintenance (Z hours/week). ROI: savings ($A/month) / cost ($B/month) = payback period. Compare to alternatives: hiring more staff, manual process, competitor solutions. (6) **Roadmap**: Phase 1 (now): MVP with human oversight. Phase 2 (3 months): Expanded scope, reduced human review for simple cases. Phase 3 (6 months): Full automation for standard cases, human-in-the-loop for complex ones. (7) **Avoid**: Technical jargon (transformers, embeddings, fine-tuning), overpromising ("AI will replace X"), and fear-based framing ("if we don't do this, competitors will").

---

### Capstone & System Design (Q17–Q24)

**17. Design an end-to-end AI-powered customer support system that handles 10,000 queries/day. Walk through the architecture from user message to response.**

**Architecture**: (1) **Ingestion layer**: User message arrives via API (REST/WebSocket). API gateway (Kong/AWS ALB): rate limiting (100 req/min per user), authentication (JWT), request validation. (2) **Intent classification**: Lightweight classifier (fine-tuned DeBERTa or GPT-4o-mini) categorizes the query: FAQ (40%), account inquiry (25%), technical issue (20%), complaint (10%), other (5%). Different intents route to different handling pipelines. (3) **FAQ pipeline** (40% of traffic): Semantic search against FAQ knowledge base (500 articles). If similarity > 0.85, return the FAQ answer directly (no LLM call). Sub-100ms response. Cost: ~$0/query. (4) **RAG pipeline** (45% of traffic): For account inquiries and technical issues. Retrieve context: customer profile from CRM, relevant knowledge base articles, recent interaction history. Generate response with GPT-4o-mini. Guardrails: PII filter on output, competitor mention filter, tone checker. (5) **Escalation pipeline** (15% of traffic): Complex complaints, angry customers (sentiment detection), queries the model can't answer (low confidence). Route to human agent with full context summary. (6) **Conversation management**: Redis for session state (TTL=2 hours). Conversation summary after 6 messages. Long-term memory (Qdrant) for cross-session user context. (7) **Observability**: Langfuse for LLM tracing, Prometheus/Grafana for infrastructure, PagerDuty for alerts. Metrics: resolution rate, average handling time, CSAT, cost per conversation. (8) **Cost estimate**: 10K queries/day. 40% FAQ (free) + 45% RAG (GPT-4o-mini, ~$0.002/query = $9/day) + 15% escalation (human cost). Total AI cost: ~$270/month. Infrastructure: $500/month. Total: ~$770/month for handling 7,000 queries/day automatically.

---

**18. Design a system that monitors your company's brand mentions across social media and generates a daily sentiment report. Include all components from data collection to report delivery.**

**System design**: (1) **Data collection**: (a) Twitter/X API (or third-party like Brandwatch): stream mentions of company name, product names, key executives. (b) Reddit API: monitor relevant subreddits. (c) News API (NewsAPI.org, Google News): track press mentions. (d) RSS feeds for industry blogs. Store raw data in a message queue (Kafka/Redis Streams) for processing. (2) **Processing pipeline**: (a) Deduplication: hash-based dedup for cross-platform reposts. (b) Language detection: filter to supported languages. (c) Relevance filter: classifier to remove false positives (mentions of common words that happen to match your brand). (3) **Sentiment analysis**: Two-stage: (a) Fine-tuned DeBERTa for fast classification (positive/negative/neutral) — handles 90% of mentions at 5ms each. (b) GPT-4o-mini for nuanced analysis on the remaining 10% (sarcasm, mixed sentiment, comparative). Output: `{text, source, sentiment, confidence, topics, urgency}`. (4) **Topic extraction**: Cluster mentions by topic using embedding similarity: product quality, customer service, pricing, competitor comparison. Use LLM to generate topic labels for each cluster. (5) **Alert system**: Real-time alerts for: (a) Sentiment spike (>2 std dev negative increase in 1 hour). (b) Viral mention (>1000 engagements). (c) Crisis keywords (lawsuit, recall, data breach). Alert via Slack/PagerDuty to PR team. (6) **Daily report generation**: LLM (GPT-4o) generates narrative report from structured data: "Today's sentiment: 72% positive (+3% from yesterday). Key themes: [topic1] drove positive sentiment. [topic2] concerns emerged. Recommended actions: [list]." Include charts (matplotlib/plotly). (7) **Delivery**: Email report at 9am. Slack summary with key metrics. Dashboard (Streamlit/Grafana) for real-time exploration. (8) **Cost**: APIs: ~$500/month. LLM processing (10K mentions/day): ~$50/month. Infrastructure: ~$200/month. Total: ~$750/month.

---

**19. You're building an AI coding assistant specifically for your company's internal codebase. It should understand your custom frameworks, internal APIs, and coding conventions. Design the system.**

**Architecture**: (1) **Code indexing**: (a) Parse entire codebase with tree-sitter: extract functions, classes, modules, imports, docstrings. (b) Embed code chunks with CodeBERT or StarCoder-based embeddings. Store in vector DB (Qdrant). (c) Build a symbol index: function_name → file, line, signature, docstring. (d) Index internal documentation (Confluence, READMEs) separately. Update indices nightly via CI/CD hook. (2) **Context engineering for completions**: When developer is editing, gather context: (a) Current file (full content). (b) Open editor tabs (relevant files). (c) Imported modules (function signatures from internal packages). (d) Semantic search: embed the current function/cursor context → retrieve 3 most similar functions from the codebase. (e) Internal API docs for referenced modules. Pack all into ~6000 tokens of context. (3) **Model selection**: Option A: GPT-4o API with RAG context (best quality, data leaves infra). Option B: Self-hosted DeepSeek-Coder-33B or CodeLlama-34B with QLoRA fine-tuning on internal code (data stays local). Fine-tune on: 50K (file_context → next_function) pairs from git history. (4) **IDE integration**: VS Code extension using the Language Server Protocol. Features: inline completion (fill-in-the-middle), chat (explain code, generate tests), command palette (refactor, add docstring). (5) **Coding conventions enforcement**: Include `.coding-standards.md` in every prompt. The model follows: naming conventions, error handling patterns, logging format, test structure. Validate output against linting rules (pre-configured ruff/eslint). (6) **Feedback loop**: Track: acceptance rate per suggestion, time saved (if measurable), user satisfaction survey monthly. Low-acceptance suggestions → analyze patterns → improve retrieval or fine-tuning data. (7) **Security**: Code doesn't leave the network (self-hosted model or enterprise API agreement). No training on your code by the provider. Access control: the assistant only sees repos the developer has access to.

---

**20. Design an automated document processing pipeline that takes insurance claim PDFs, extracts structured data, validates claims, and generates a summary for adjusters.**

**Pipeline architecture**: (1) **Document ingestion**: Upload endpoint (REST API) accepts PDFs. Store originals in S3 with metadata. Validate: file type, size (<50MB), not corrupted. (2) **Document classification**: First, classify the document type: claim form, medical report, police report, repair estimate, photo evidence. Use a fine-tuned document classifier (LayoutLMv3 or GPT-4o-mini with first-page text). Route to type-specific processing. (3) **Data extraction**: (a) OCR layer: Azure Document Intelligence or AWS Textract for scanned documents. Returns structured text with layout information. (b) Table extraction: Microsoft Table Transformer for extracting tabular data (medical bills, repair estimates). (c) Field extraction: GPT-4o with structured output (Pydantic schema): `class ClaimExtraction(BaseModel): claimant_name: str; policy_number: str; incident_date: date; incident_description: str; damage_type: str; claimed_amount: Decimal; injuries: list[str]; witnesses: list[str]`. (d) Multi-document fusion: When a claim has 5 PDFs, extract from each and merge into unified claim record. Resolve conflicts (date format differences, name variations). (4) **Validation**: (a) Policy lookup: verify policy_number exists and is active in the policy database. (b) Coverage check: is the damage_type covered under the policy? (c) Amount validation: is claimed_amount within policy limits? (d) Fraud signals: duplicate claims (same claimant, similar incident), inconsistent dates, known fraud patterns. Flag suspicious claims for manual review. (5) **Summary generation**: GPT-4o generates adjuster-friendly summary: incident overview, extracted data table, coverage assessment, red flags, recommended action. Include confidence scores for each extracted field. (6) **Human-in-the-loop**: Adjusters review AI-extracted data, correct errors (feedback loop for model improvement), approve or escalate. (7) **Metrics**: Extraction accuracy (F1 per field), processing time per claim, adjuster time saved, false positive rate for fraud detection.

---

**21. Design a real-time AI meeting assistant that joins video calls, transcribes, identifies action items, and sends follow-up emails.**

**System design**: (1) **Audio capture**: Join meeting via bot participant (Recall.ai or custom bot using meeting SDK). Capture audio stream in real-time. Support: Zoom, Google Meet, Teams via respective APIs/SDKs. Audio format: 16kHz mono PCM. (2) **Real-time transcription**: Stream audio chunks (30-second segments) to Whisper-large-v3 (self-hosted for privacy) or Deepgram/AssemblyAI API. Speaker diarization: identify who is speaking (pyannote.audio or API-based). Output: timestamped, speaker-labeled transcript segments. Latency: <5 seconds behind real-time. (3) **Live processing** (during meeting): (a) Topic tracking: every 5 minutes, summarize current discussion topics. Display in sidebar UI. (b) Key point extraction: identify decisions, questions, and important statements. (c) Action item detection: fine-tuned classifier or GPT-4o-mini prompt: "Identify action items from this transcript segment. An action item has: an owner, a task, and optionally a deadline." (4) **Post-meeting processing** (within 5 minutes of meeting end): (a) Full meeting summary: GPT-4o generates structured summary from full transcript: attendees, topics discussed, key decisions, open questions. (b) Action items: consolidated, deduplicated list with owners and deadlines. (c) Follow-up email draft: personalized per attendee — their action items highlighted. (5) **Email delivery**: Generate per-attendee email via GPT-4o-mini. Include: meeting summary, their specific action items, links to full transcript. Send via SendGrid/SES API. Require user confirmation before sending (human-in-the-loop). (6) **Storage**: Transcript, summary, and action items stored in database. Searchable: "What did we decide about X in last week's meeting?" RAG over meeting history. (7) **Privacy/compliance**: Announce "This meeting is being recorded and transcribed by AI" at start. Comply with recording consent laws (varies by jurisdiction). Encrypt transcripts at rest. Retention policy: auto-delete after 90 days unless pinned.

---

**22. Design an AI system that helps doctors by analyzing patient medical records and suggesting possible diagnoses. What unique challenges does the medical domain present?**

**Unique medical challenges**: (1) **Regulatory**: FDA may classify as a "Clinical Decision Support" system. If the system provides specific diagnoses that a doctor relies on without independent judgment, it may need FDA clearance (Class II medical device). Solution: frame as "informational tool" that suggests possibilities, not diagnoses. Display: "For informational purposes only. Clinical judgment required." (2) **Liability**: If the AI misses a diagnosis and the patient is harmed, who is liable? The doctor, the hospital, the AI vendor? Solution: clear disclaimers, audit trail of all AI suggestions vs doctor decisions, malpractice insurance that covers AI-assisted decisions. (3) **Accuracy requirements**: Medical errors can be fatal. A 95% accuracy rate means 1 in 20 patients gets wrong information. Need: very high sensitivity (don't miss conditions) even at cost of lower specificity (false positives OK — they just mean more tests). (4) **Architecture**: (a) Ingest patient records (EHR via HL7 FHIR API). (b) Extract: symptoms, lab results, medications, history. (c) RAG over medical knowledge bases (UpToDate, clinical guidelines, drug interactions). (d) Generate differential diagnosis list with supporting evidence. (e) Present to doctor with confidence levels and reasoning. (5) **Model selection**: Use a medical-specialized model: Med-PaLM 2, GPT-4 with medical system prompt, or fine-tuned LLaMA on medical texts. NEVER rely on a base model's medical knowledge — it's unreliable. Ground everything in retrieved clinical guidelines. (6) **HIPAA compliance**: Patient data must be protected. Encrypt at rest and in transit. No patient data sent to external APIs (self-host models or use BAA-covered APIs). Audit logging of all data access. Minimum necessary data principle. (7) **Evaluation**: Test on established medical benchmarks (MedQA, USMLE questions). But benchmark performance doesn't guarantee clinical utility. Prospective study: run alongside doctors for 3 months, measure: agreement rate, cases where AI caught something doctor missed, false alarm rate.

---

**23. You're designing an AI tutoring system for high school math. It should adapt to the student's level, provide hints instead of answers, and track progress. Design the architecture.**

**Architecture**: (1) **Student modeling**: Track per student: current topic, mastery level per topic (0-100%), common error patterns, learning pace, preferred explanation style. Store in PostgreSQL. Update after every interaction. (2) **Adaptive problem selection**: (a) Knowledge graph of math topics (algebra → linear equations → systems of equations → matrices). (b) Mastery-based progression: advance to next topic when mastery > 80%. (c) Spaced repetition: revisit mastered topics with decreasing frequency. (d) Difficulty calibration: if student gets 3 in a row correct, increase difficulty. 2 wrong in a row, decrease. (3) **Hint system (not answer-giving)**: LLM system prompt: "You are a Socratic math tutor. NEVER give the answer directly. Instead: Level 1 hint: Rephrase the problem to highlight the key concept. Level 2 hint: Suggest the first step. Level 3 hint: Walk through the method with a similar (not identical) problem. Only if the student is still stuck after 3 hints, show the solution step by step." Track hint level per problem. (4) **Solution verification**: Student submits their work (typed or handwritten via OCR). GPT-4o with vision analyzes their work step-by-step: identifies the exact step where they went wrong. "Your setup is correct, but in step 3 you added instead of subtracted. Here's why that changes the answer..." (5) **Progress dashboard**: For student: mastery per topic, streak, areas for improvement. For teacher/parent: class-level progress, students needing attention, common misconceptions. (6) **Safety**: Content filtering for a minor user audience. No storing unnecessary personal data. Parental consent for data collection. Age-appropriate language. (7) **Engagement**: Gamification: points for problems solved, streaks for daily practice. But avoid: time pressure (causes anxiety), ranking against peers (discourages struggling students). (8) **Model**: GPT-4o-mini for conversation (cost-effective for high-volume student interactions). GPT-4o for complex step-by-step solution analysis. Fine-tune on math tutoring conversations for better pedagogical behavior.

---

**24. Design a content moderation system that reviews user-generated content (text, images) for a social media platform with 1 million posts per day.**

**Architecture**: (1) **Intake pipeline**: Posts enter a Kafka queue. Each post has: text, images (0-5), metadata (user_id, timestamp, post_type). (2) **Tier 1 — Fast filters (all posts, <50ms)**: (a) Regex/keyword filter: block known slurs, spam URLs, phone numbers for scams. (b) Perceptual hashing (pHash): compare images against known CSAM/terrorist content databases (Microsoft PhotoDNA). Fast lookup against hash databases. (c) Spam classifier: lightweight ML model (logistic regression on TF-IDF) flags obvious spam. This catches 60% of violations instantly. (3) **Tier 2 — ML classifiers (remaining 40%, <500ms)**: (a) Text: fine-tuned DeBERTa multi-label classifier: hate speech, harassment, self-harm, violence, spam, adult content. Trained on platform-specific labeled data. (b) Images: CLIP-based classifier for: nudity, violence, gore, drugs. Fine-tuned on platform policy violations. (c) Combined: text + image context (meme understanding — image says one thing, text says another). Use a VLM (GPT-4o-mini vision) for multimodal posts flagged as borderline. (4) **Tier 3 — LLM review (borderline cases, 5% of posts)**: Posts where Tier 2 confidence is 40-70% get full LLM review. GPT-4o with platform policy in system prompt: "Does this post violate any of these policies: [list]? Consider context, intent, and cultural nuances. Explain your reasoning." (5) **Human review (1% of posts)**: Cases LLM can't decide, appeals from users, random sample for quality assurance. Human moderators with full context. Their decisions become training data for Tier 2 classifiers. (6) **Feedback loops**: False positive/negative reports from users. Weekly retraining of Tier 2 classifiers on new human-labeled data. A/B test policy changes on a subset of content. (7) **Scale**: 1M posts/day = ~12 posts/second. Tier 1: single CPU server handles this. Tier 2: 2-4 GPU servers for ML inference. Tier 3: 50K LLM calls/day × $0.002 = $100/day. Total cost: ~$5K/month infrastructure + $3K/month LLM API. (8) **Metrics**: Precision (% of removals that are actual violations), recall (% of violations caught), latency (time from post to decision), appeal overturn rate.

---

### Career & Interview Preparation (Q25–Q30)

**25. An interviewer asks: "How would you design an AI system from scratch?" Walk through your thought process and what questions you'd ask before designing.**

**Structured approach**: (1) **Clarify requirements** (ask the interviewer): (a) What problem does it solve? (Don't assume — "AI system" is vague). (b) Who are the users? (Internal team, customers, developers). (c) What are the inputs and outputs? (Text, images, structured data). (d) What's the scale? (100 users or 100M users). (e) What's the latency requirement? (Real-time or batch). (f) What's the accuracy requirement? (90% acceptable or 99.9% required). (g) What's the budget? (Startup vs enterprise). (h) Any compliance requirements? (HIPAA, GDPR, SOC2). (2) **High-level architecture**: Draw a simple diagram: User → API → Processing → Model → Response. Identify the key components. (3) **Model selection**: Based on the task: (a) Classification → fine-tuned encoder (DeBERTa). (b) Generation → LLM (GPT-4o or self-hosted). (c) Search → embeddings + vector DB. (d) Explain your reasoning: "I'd use X because of Y trade-off." (4) **Data pipeline**: Where does the data come from? How is it stored? How is it preprocessed? How do you handle data quality? (5) **Evaluation**: What metrics? How do you test? What's the baseline? How do you monitor in production? (6) **Production considerations**: Scaling, caching, fallbacks, monitoring, cost management. (7) **Iterate**: Start with the simplest version that could work. Identify the riskiest assumption. Test it first. **Meta-advice**: The interviewer cares about your thought PROCESS, not a perfect design. Ask clarifying questions, make trade-offs explicit, acknowledge what you don't know, and explain why you'd choose one approach over another.

---

**26. An interviewer asks: "Tell me about a time an ML model failed in production. What happened and how did you fix it?" How should you structure this answer?**

**STAR framework for ML failures**: (1) **Situation** (30 seconds): "We deployed a sentiment analysis model for customer support ticket routing. It achieved 93% accuracy on our test set." (2) **Task** (15 seconds): "After 2 weeks in production, the operations team noticed 15% of urgent tickets were being misclassified as low-priority, causing delayed responses to upset customers." (3) **Action** (2 minutes — the bulk): "I investigated in three steps: (a) **Data analysis**: Compared production data distribution to training data. Found that customers were using emojis and abbreviations much more than our training data. 'Not great 😤' was classified as positive (the model focused on 'great'). (b) **Root cause**: Our training data was from formal customer surveys, but production data was from chat — different register, vocabulary, and communication patterns. Data distribution shift. (c) **Fix**: I collected 2000 misclassified production examples, had the support team label them, and augmented the training data. Also added emoji/abbreviation preprocessing. Retrained the model. Additionally, I implemented a confidence threshold — predictions below 70% confidence route to a human reviewer instead of automatic routing. (d) **Prevention**: Set up automated data drift monitoring (compare weekly production data embeddings to training data distribution). Created a weekly model quality report with sample-based evaluation." (4) **Result** (30 seconds): "Misclassification of urgent tickets dropped from 15% to 3%. The confidence-based routing caught 80% of remaining errors. We established a monthly retraining cadence." **Key principles**: Be specific (numbers, metrics), show systematic debugging, explain what you learned, describe what you changed to prevent recurrence.

---

**27. How do you handle the "build vs buy" decision for AI capabilities in your organization?**

**Decision framework**: (1) **Buy (use APIs/SaaS) when**: (a) The capability is commoditized (general text generation, translation, basic classification). (b) Time-to-market matters more than customization. (c) Your team lacks ML expertise. (d) The volume is low enough that per-API-call pricing is acceptable. (e) You don't have sensitive data that can't leave your infrastructure. Examples: OpenAI API for general chatbot, AWS Textract for OCR, Pinecone for vector search. (2) **Build (self-host/fine-tune) when**: (a) You need deep customization that APIs can't provide. (b) Data privacy requirements prohibit external API calls (healthcare, defense, finance). (c) Volume is high enough that API costs exceed infrastructure costs. Break-even: typically at $10K-20K/month in API spend. (d) The capability is a core differentiator for your product. (e) You need full control over model updates and behavior. Examples: self-hosted LLaMA for regulated industry, custom fine-tuned model for domain-specific tasks. (3) **Hybrid approach** (most common): Use APIs for prototyping and validation. Build when you've proven value and need to optimize cost/control. Use APIs as fallback for self-hosted models. Example: Prototype with GPT-4o → validate with users → fine-tune Mistral 7B → self-host for production → keep GPT-4o as fallback. (4) **Evaluation criteria**: Cost (monthly), quality (benchmark on your data), latency, privacy compliance, maintenance burden, vendor lock-in risk, scalability ceiling. (5) **Hidden costs of building**: ML engineers ($150-250K/year each), GPU infrastructure ($5-20K/month), maintenance (model updates, data pipeline, monitoring), opportunity cost (engineers building infra instead of features).

---

**28. You're asked to lead an AI initiative at a company with no ML infrastructure. How do you build the team and roadmap?**

**Phase 1 — Foundation (Months 1-3)**: (1) **Team**: Hire/designate 1-2 people: an ML engineer (can fine-tune models, build pipelines) and a backend engineer (can build APIs, deploy services). You don't need a data scientist yet. (2) **First project**: Pick a high-impact, low-risk project using existing APIs (OpenAI, AWS). Example: internal document search (RAG), automated report generation, ticket classification. Ship an MVP in 4-6 weeks. (3) **Infrastructure**: Start simple: cloud GPUs on-demand (AWS/GCP), managed services (OpenAI API, Pinecone), GitHub for code, basic monitoring. Don't build custom infrastructure yet. **Phase 2 — Validation (Months 4-6)**: (1) Measure impact of Phase 1 project. Present ROI to leadership. (2) Start second project based on learnings. (3) Establish: evaluation pipeline, prompt versioning, cost tracking. (4) Begin exploring self-hosting for cost/privacy reasons if needed. **Phase 3 — Scale (Months 7-12)**: (1) **Team growth**: Add ML engineer (fine-tuning specialist), data engineer (data pipelines), product manager (AI product strategy). Total: 4-6 people. (2) **Infrastructure**: Set up GPU cluster (if self-hosting) or establish enterprise API agreements. Implement: CI/CD for ML, experiment tracking (Weights & Biases), observability (Langfuse). (3) **Governance**: AI usage policy, data privacy guidelines, model evaluation standards, incident response plan. **Key principles**: (1) Start with bought capabilities, build when validated. (2) Show value early and often — this secures budget and executive support. (3) Don't hire a 10-person AI team before proving the first project works. (4) Invest in evaluation early — you can't improve what you can't measure.

---

**29. What are the most important trends in AI engineering right now, and how should practitioners prepare?**

**Durable trends (as of this writing)**: (1) **Reasoning models**: o1, o3, DeepSeek-R1 show that inference-time compute can dramatically improve reasoning. Prepare: learn RL-based training (GRPO, PPO), understand when reasoning models are worth the cost, practice routing queries by complexity. (2) **Agents going to production**: teams are moving from agent prototypes to production deployments. Prepare: master LangGraph or similar frameworks, learn agent evaluation, understand human-in-the-loop patterns, build robust error handling. (3) **Open-source catching up**: DeepSeek-V3, LLaMA 3.1, Qwen2.5 are competitive with closed models. Prepare: learn self-hosting (vLLM, TensorRT-LLM), quantization, fine-tuning. Self-hosting skills are increasingly valuable. (4) **Multimodal as default**: Vision, audio, and text in unified models. Prepare: understand CLIP architecture, VLM capabilities, build applications that use multiple modalities (document understanding, video analysis). (5) **Context engineering**: prompt engineering has broadened into context engineering. What information to put in the prompt matters more than how you phrase it. Prepare: master RAG, tool use, memory systems, dynamic context assembly. (6) **Evaluation as a discipline**: As AI moves to production, evaluation becomes critical. Prepare: learn RAGAs, LLM-as-judge, red teaming, continuous monitoring. Companies are hiring for "AI evaluation" roles. (7) **Regulation**: EU AI Act, state-level regulations (NYC Local Law 144), sector-specific rules. Prepare: understand compliance requirements, implement audit trails, document AI systems. (8) **Smaller models, better quality**: Phi-3, SmolLM, Qwen2.5-1.5B show small models can be excellent for specific tasks. Prepare: learn distillation, domain-specific fine-tuning, edge deployment.

---

**30. Reflecting on the entire 6-week study plan, design your ideal AI engineering portfolio project that demonstrates breadth and depth across all topics covered.**

**Project: "AI Research Assistant" — an end-to-end system that reads research papers, answers questions, and generates literature reviews.** This project touches every week's content: **Week 1 (Foundations)**: Implement the embedding model's cosine similarity search from scratch using NumPy. Understand the math behind attention and embeddings. **Week 2 (Transformers)**: Use Sentence-BERT for paper embeddings, understand tokenization effects on scientific text, compare encoder (retrieval) and decoder (generation) models. **Week 3 (APIs & Fine-tuning)**: Build the API layer with streaming, implement hybrid search (dense + BM25), fine-tune a small model with QLoRA on paper Q&A pairs, optimize inference with quantization. **Week 4 (Agents)**: Build a ReAct agent that can: search ArXiv, retrieve from your paper database, extract key information, synthesize findings. Implement memory so it remembers previous research sessions. Build with LangGraph. **Week 5 (Multi-agent & Production)**: Create a multi-agent pipeline: Searcher (finds papers), Analyzer (extracts key findings), Writer (generates literature review), Reviewer (checks for accuracy/completeness). Add: evaluation pipeline (RAGAs metrics), observability (Langfuse), safety guardrails (prevent hallucinated citations), production deployment (FastAPI + Docker). **Week 6 (Advanced)**: Add reasoning model routing (use o3-mini for complex analysis questions, GPT-4o-mini for simple lookups). Implement the system as an MCP server. Write up as a blog post/paper. **Deliverables**: (1) GitHub repo with clean code, tests, and documentation. (2) Live demo (Streamlit or Gradio). (3) Technical blog post explaining architecture decisions and trade-offs. (4) Evaluation report showing retrieval quality (NDCG), answer faithfulness (RAGAs), and cost analysis. **This single project demonstrates**: RAG, agents, multi-agent systems, fine-tuning, embeddings, evaluation, production engineering, and system design — exactly what an AI engineering interview covers.

### Concept checks (Q31–Q36)

**31. Why does a 7B model not fit for full fine-tuning on a single 80 GB GPU, even though its BF16 weights are only about 14 GB?**
Mixed-precision Adam needs about 16 bytes per parameter of model state: BF16 weights (2), BF16 gradients (2), and FP32 master weights plus two Adam moments (12). That is about 112 GB before activations. Options: shard across GPUs (ZeRO/FSDP), offload optimizer state to CPU, use an 8-bit optimizer, or switch to parameter-efficient fine-tuning (LoRA/QLoRA), where only small adapter matrices need gradients and optimizer state.

**32. In GRPO, what happens to the learning signal for a prompt where all sampled responses get the same reward?**
The group-normalised advantages (r_i − mean) / std are all zero, so that prompt contributes no policy gradient (only the KL term). Training data should be at the edge of the model's ability, where some samples succeed and some fail; curricula and filtering out always-solved or never-solved prompts improve sample efficiency.

**33. Mixtral 8x7B is called "8x7B", yet it has about 47B parameters and uses about 13B per token. Explain both numbers.**
Only the feed-forward blocks are replicated per expert; attention, embeddings and norms are shared, so the total is well below 8 × 7B = 56B. Each token goes through 2 of the 8 experts per layer, so active parameters are the shared parts plus two experts' FFNs, about 13B. Compute per token follows active parameters; memory follows total parameters.

**34. Why can a Mamba model generate with constant memory per token, and what does it give up for that?**
It carries a fixed-size recurrent state instead of a KV cache that grows with every token, so each new token costs the same regardless of context length. The cost is that everything about the past must be compressed into that state, which makes exact recall of arbitrary earlier tokens (copying, retrieving a specific fact from a long document) weaker than attention. Hybrids add a few attention layers to restore recall.

**35. FlashAttention does not reduce attention FLOPs. Why is it faster?**
Standard attention is memory-bandwidth bound: it writes and reads the n × n score and probability matrices to GPU high-bandwidth memory. FlashAttention tiles the computation so blocks of Q, K and V stay in fast on-chip SRAM, uses an online softmax to combine tiles, and never materialises the full matrix. Less memory traffic means higher speed, and memory use becomes linear in sequence length.

**36. A paper reports +3 points on a 500-question benchmark from a single run. What would you need before trusting it?**
Variance estimates (multiple seeds or a bootstrap confidence interval; on 500 questions near 70% accuracy, the standard error is about 2 points, so +3 is borderline), a baseline tuned with equal effort, evidence against test-set contamination, ablations showing which change matters, and results on at least one other benchmark or model size. Then reproduce on your own data before adopting it.
