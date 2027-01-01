# Week 2 — Deep Learning Architectures & Transformer Internals

> **Goal:** Master attention mechanisms, Transformer architecture from first principles, and understand the full landscape of modern LLMs (encoder, decoder, multimodal).
>
> **Daily structure:** 8 hours split across reading, hands-on coding, building, and reflection.

---

## Day 8 — Attention Mechanisms (Complete)

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Read "The Illustrated Transformer" by Jay Alammar — study every diagram carefully; understand Q, K, V intuition |
| **Hour 2** | 📖 Core Reading | Read "Attention Is All You Need" paper: sections 1-3 (model architecture), focus on scaled dot-product attention formula and multi-head attention |
| **Hour 3** | 💻 Hands-on Coding | Implement scaled dot-product attention from scratch: `Attention(Q,K,V) = softmax(QK^T / √d_k)V`; verify with PyTorch |
| **Hour 4** | 💻 Hands-on Coding | Implement multi-head attention: split into h heads, project Q/K/V, compute attention per head, concatenate, final linear projection |
| **Hour 5** | 💻 Hands-on Lab | Add causal masking for decoder self-attention: upper triangular mask → -inf before softmax; verify no future token leakage |
| **Hour 6** | 🔨 Build Project | Visualise attention patterns using BertViz: load BERT, feed sentences, visualise which tokens attend to which across layers and heads |
| **Hour 7** | 🔨 Build Project | Analyse attention head specialisation: identify positional heads, syntactic heads (verb→subject), semantic heads; document findings |
| **Hour 8** | 📝 Review & Notes | Create Anki cards for: attention formula, why divide by √d_k, multi-head vs single-head, cross-attention vs self-attention |

### Topics Covered
- Seq2seq limitations: fixed-length context vector bottleneck
- Bahdanau (additive) attention: alignment scores, context vector
- Luong (multiplicative) attention: dot, general, concat score functions
- Self-attention: query, key, value projections — geometric intuition
- Scaled dot-product attention: why divide by √d_k, numerical stability
- Multi-head attention: projection, concatenation, why multiple heads
- Attention head analysis: positional, syntactic, semantic heads
- Efficient attention variants: sparse, local window, linear attention
- Cross-attention in encoder-decoder models

### Resources
- [The Illustrated Transformer — Jay Alammar](https://jalammar.github.io/illustrated-transformer/) — Best visual explanation
- [Attention Is All You Need](https://arxiv.org/abs/1706.03762) — The foundational paper
- [BertViz — Attention Visualisation](https://github.com/jessevig/bertviz) — Interactive tool
- [Annotated Transformer — Harvard NLP](https://nlp.seas.harvard.edu/annotated-transformer/) — Line-by-line code walkthrough
- [Lilian Weng — Attention Mechanisms](https://lilianweng.github.io/posts/2018-06-24-attention/) — Comprehensive survey
- [Jay Alammar — The Illustrated Attention](https://jalammar.github.io/visualizing-neural-machine-translation-mechanics-of-seq2seq-models-with-attention/) — Attention before Transformers

### Checkpoint ✅
- [ ] Implemented scaled dot-product attention + multi-head attention from scratch
- [ ] Can explain why we divide by √d_k (prevent softmax saturation)
- [ ] Visualised attention patterns and identified head specialisation
- [ ] Understand causal masking mechanics

---

## Day 9 — Transformer Architecture End-to-End

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Study full encoder stack architecture: embedding → positional encoding → N × (MHA + Add&Norm + FFN + Add&Norm) |
| **Hour 2** | 📖 Core Reading | Read RoPE paper (sections 1-3) and FlashAttention paper (algorithm description); understand SwiGLU from Shazeer's paper |
| **Hour 3** | 💻 Hands-on Coding | Implement sinusoidal positional encoding: `PE(pos,2i) = sin(pos/10000^{2i/d})`, `PE(pos,2i+1) = cos(pos/10000^{2i/d})`; visualise the encoding matrix |
| **Hour 4** | 💻 Hands-on Coding | Implement RoPE: rotation matrix in complex number form, apply to Q and K; verify that dot product depends only on relative position |
| **Hour 5** | 💻 Hands-on Lab | Implement KV cache: during autoregressive generation, cache K and V; measure memory growth: `cache_size = 2 × n_layers × n_heads × seq_len × d_head × dtype_bytes` |
| **Hour 6** | 🔨 Build Project | Follow Karpathy's nanoGPT tutorial: build GPT from scratch — token embedding, position embedding, transformer blocks, output head |
| **Hour 7** | 🔨 Build Project | Train nanoGPT on tiny-shakespeare (~1M chars): configure training, monitor loss curves, generate text samples at different temperatures |
| **Hour 8** | 📝 Review & Notes | Create architecture comparison table: pre-norm vs post-norm, SwiGLU vs ReLU FFN, sinusoidal vs RoPE vs ALiBi; Anki cards |

### Topics Covered
- Full encoder stack: embedding + positional encoding + N × (MHA + FFN + LayerNorm)
- Full decoder stack: masked self-attention + cross-attention + causal masking
- Sinusoidal positional encoding — mathematical derivation
- RoPE (Rotary Position Embedding) — complex number rotation, relative position
- ALiBi — attention with linear biases, extrapolation beyond training length
- Pre-norm vs. post-norm: why pre-norm trains more stably at scale
- SwiGLU FFN: gating mechanism, parameter count
- KV cache: derivation, autoregressive generation, memory cost formula
- FlashAttention: tiling algorithm, IO complexity analysis

### Resources
- [Andrej Karpathy — nanoGPT](https://github.com/karpathy/nanoGPT) — Build GPT from scratch
- [Karpathy — Let's build GPT (YouTube)](https://www.youtube.com/watch?v=kCc8FmEb1nY) — 2-hour walkthrough
- [RoPE Paper](https://arxiv.org/abs/2104.09864) — Rotary position embeddings
- [FlashAttention Paper](https://arxiv.org/abs/2205.14135) — IO-aware attention
- [SwiGLU — Noam Shazeer](https://arxiv.org/abs/2002.05202) — Gated FFN
- [Transformer Architecture Deep Dive — Lilian Weng](https://lilianweng.github.io/posts/2023-01-27-the-transformer-family-v2/) — Comprehensive survey

### Checkpoint ✅
- [ ] Built nanoGPT from scratch and trained on tiny-shakespeare
- [ ] Implemented RoPE and understand why it enables relative position encoding
- [ ] Can derive KV cache memory formula for a given model
- [ ] Understand FlashAttention's tiling strategy at a high level

---

## Day 10 — Tokenisation & LLM Pretraining

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | BPE paper (Sennrich et al.): understand the merge algorithm, vocabulary construction from byte-level; read tiktoken source overview |
| **Hour 2** | 📖 Core Reading | Chinchilla scaling laws paper: IsoFLOP curves, compute-data-model trade-offs; Kaplan et al. for original scaling laws |
| **Hour 3** | 💻 Hands-on Coding | Implement BPE tokeniser from scratch: start with character-level, count bigram frequencies, merge most frequent pair, repeat; build encode/decode |
| **Hour 4** | 💻 Hands-on Coding | Compare tokenisation across models: use tiktoken (GPT-4), SentencePiece (LLaMA), HuggingFace tokenizers (BERT) on same text; count tokens per word in English, Chinese, code |
| **Hour 5** | 💻 Hands-on Lab | Analyse vocabulary: fertility rate (tokens per word), OOV handling, cross-lingual coverage; test on 5 languages |
| **Hour 6** | 🔨 Build Project | Set up data curation pipeline: download a small subset of Common Crawl; implement deduplication with MinHash; apply quality filters (perplexity, heuristic rules) |
| **Hour 7** | 🔨 Build Project | Train a tiny 50M parameter LM using nanoGPT on curated data: configure model dimensions, batch size, sequence length; monitor perplexity during training |
| **Hour 8** | 📝 Review & Notes | Create comparison table: BPE vs WordPiece vs Unigram; Anki cards for: scaling laws formulas, Chinchilla optimal ratio, BPE algorithm steps |

### Topics Covered
- Byte-pair encoding (BPE): full merge algorithm, vocabulary construction
- WordPiece: BERT tokenisation, subword regularisation
- SentencePiece: unigram language model, language-agnostic
- tiktoken: OpenAI's implementation, cl100k_base vs o200k_base
- Vocabulary size trade-offs: fertility rate, OOV, cross-lingual coverage
- Pretraining objectives: causal LM (GPT), masked LM (BERT), span corruption (T5)
- Data curation: Common Crawl, C4, The Pile, FineWeb, deduplication, quality filtering
- Sequence packing and bin packing
- Scaling laws (Kaplan et al.) and Chinchilla

### Resources
- [BPE Paper — Sennrich et al.](https://arxiv.org/abs/1508.07909) — Original subword paper
- [Chinchilla Scaling Laws](https://arxiv.org/abs/2203.15556) — Compute-optimal training
- [Kaplan et al. Scaling Laws](https://arxiv.org/abs/2001.08361) — Original scaling laws
- [tiktoken GitHub](https://github.com/openai/tiktoken) — OpenAI's fast tokeniser
- [FineWeb Paper](https://arxiv.org/abs/2406.17557) — Modern data curation
- [Karpathy — Let's build the GPT Tokenizer (YouTube)](https://www.youtube.com/watch?v=zduSFxRajkE) — BPE from scratch
- [HuggingFace Tokenizers docs](https://huggingface.co/docs/tokenizers/) — Fast tokeniser library

### Checkpoint ✅
- [ ] Implemented BPE tokeniser from scratch with encode/decode
- [ ] Compared tokenisation across models and languages
- [ ] Understand Chinchilla scaling laws and compute-optimal ratio
- [ ] Trained a tiny LM on curated data

---

## Day 11 — LLM Architectures: BERT Family & Encoder Models

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | BERT paper: MLM objective (15% masking: 80% [MASK], 10% random, 10% unchanged), NSP, segment embeddings, pre-training setup |
| **Hour 2** | 📖 Core Reading | RoBERTa paper: why dynamic masking beats static, removing NSP, larger batches + more data; DeBERTa paper: disentangled attention mechanism |
| **Hour 3** | 💻 Hands-on Coding | Load DeBERTa-v3-base with HuggingFace; inspect architecture: embedding layer, attention layers, pooler; print parameter count per component |
| **Hour 4** | 💻 Hands-on Coding | Fine-tune DeBERTa-v3-base on a text classification task (e.g., SST-2 or IMDB): set up Trainer, configure hyperparameters, train for 3 epochs |
| **Hour 5** | 💻 Hands-on Lab | Fine-tune DistilBERT on same task; compare: accuracy, inference latency (ms/sample), model size (MB), throughput (samples/sec) |
| **Hour 6** | 🔨 Build Project | Build semantic similarity system with Sentence-BERT: encode 1000 sentences, build FAISS index, query with cosine similarity, measure retrieval quality |
| **Hour 7** | 🔨 Build Project | Compare Sentence-BERT vs DeBERTa cross-encoder for semantic similarity: measure accuracy vs latency trade-off on STS benchmark subset |
| **Hour 8** | 📝 Review & Notes | Create decision matrix: when to use encoder vs decoder models; Anki cards for: MLM objective, RoBERTa improvements, DeBERTa disentangled attention |

### Topics Covered
- BERT: masked language modelling (MLM), next sentence prediction (NSP), segment embeddings
- BERT fine-tuning patterns: [CLS] classification, token-level NER, span extraction QA
- RoBERTa: dynamic masking, no NSP, larger batch + more data
- ALBERT: factorised embedding, cross-layer parameter sharing
- DeBERTa: disentangled attention, enhanced mask decoder
- DistilBERT: knowledge distillation, teacher-student training
- Sentence-BERT: siamese networks, mean pooling, semantic similarity
- Specialised BERT variants: LegalBERT, BioBERT, CodeBERT
- Encoder vs. decoder model use cases

### Resources
- [BERT Paper](https://arxiv.org/abs/1810.04805) — Foundation of encoder models
- [RoBERTa Paper](https://arxiv.org/abs/1907.11692) — Optimised BERT training
- [DeBERTa Paper](https://arxiv.org/abs/2006.03654) — State-of-the-art encoder
- [Sentence-BERT Paper](https://arxiv.org/abs/1908.10084) — Efficient sentence embeddings
- [HuggingFace Fine-Tuning Tutorial](https://huggingface.co/docs/transformers/training) — Practical guide
- [The Illustrated BERT — Jay Alammar](https://jalammar.github.io/illustrated-bert/) — Visual walkthrough
- [DistilBERT Paper](https://arxiv.org/abs/1910.01108) — Knowledge distillation

### Checkpoint ✅
- [ ] Fine-tuned DeBERTa and DistilBERT, compared accuracy vs latency
- [ ] Built a semantic similarity system with Sentence-BERT + FAISS
- [ ] Can explain disentangled attention in DeBERTa
- [ ] Know when to choose encoder vs decoder models

---

## Day 12 — LLM Architectures: GPT Family & Decoder Models

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | GPT-3 paper: few-shot learning, in-context learning (ICL), prompt sensitivity; "The Illustrated GPT-2" by Jay Alammar |
| **Hour 2** | 📖 Core Reading | LLaMA 3 technical report: GQA derivation, RoPE, SwiGLU, RMSNorm; Phi-4 report: synthetic data pipeline |
| **Hour 3** | 💻 Hands-on Coding | Load LLaMA 3.1 8B (or smaller variant) with `transformers`; inspect architecture: count parameters, identify GQA heads, examine RMSNorm |
| **Hour 4** | 💻 Hands-on Coding | Implement all decoding strategies from scratch: greedy, beam search (width=5), top-k (k=50), top-p/nucleus (p=0.9), min-p, temperature scaling |
| **Hour 5** | 💻 Hands-on Lab | Experiment with decoding: generate 50 outputs per strategy for same prompt; measure diversity (Self-BLEU) and coherence (perplexity) |
| **Hour 6** | 🔨 Build Project | Build a decoding playground: interactive script that lets you tweak temperature, top-k, top-p, repetition penalty and see outputs side-by-side |
| **Hour 7** | 🔨 Build Project | Compare GPT-family architectures: create table of GPT-1 → GPT-2 → GPT-3 → InstructGPT showing innovations at each step; test ICL with 0/1/5-shot |
| **Hour 8** | 📝 Review & Notes | Anki cards for: GQA formula, RMSNorm vs LayerNorm, decoding strategy formulas, Self-BLEU definition |

### Topics Covered
- GPT-1: unsupervised pretraining + task-specific fine-tuning
- GPT-2: zero-shot generalisation, language model as multitask learner
- GPT-3: few-shot learning, in-context learning (ICL)
- InstructGPT: SFT → reward model → PPO pipeline
- LLaMA 3.x: GQA, RoPE, SwiGLU, RMSNorm
- Mistral 7B: sliding window attention, rolling buffer KV cache
- Gemma 2: interleaved local-global attention, logit soft-capping
- Phi-4: synthetic data generation pipeline
- Decoding strategies: greedy, beam search, top-k, top-p, min-p, mirostat
- Sampling parameters: temperature, repetition penalty

### Resources
- [GPT-3 Paper](https://arxiv.org/abs/2005.14165) — Few-shot learning at scale
- [The Illustrated GPT-2 — Jay Alammar](https://jalammar.github.io/illustrated-gpt2/) — Visual walkthrough
- [LLaMA 3 Technical Report](https://arxiv.org/abs/2407.21783) — Modern architecture
- [Phi-4 Technical Report](https://arxiv.org/abs/2412.08905) — Synthetic data quality
- [Gemma 2 Technical Report](https://arxiv.org/abs/2408.00118) — Google's open model
- [Mistral 7B Paper](https://arxiv.org/abs/2310.06825) — Sliding window attention
- [How to generate text — HuggingFace](https://huggingface.co/blog/how-to-generate) — Decoding strategies explained

### Checkpoint ✅
- [ ] Loaded and inspected LLaMA 3 architecture components
- [ ] Implemented all major decoding strategies
- [ ] Measured diversity vs coherence trade-off across strategies
- [ ] Can explain GQA and how it reduces KV cache memory

---

## Day 13 — Open-Source LLMs: DeepSeek, Qwen, Mixtral

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | DeepSeek-V3 technical report: MLA (Multi-head Latent Attention) — KV compression, how it reduces memory; MoE with 256 fine-grained experts |
| **Hour 2** | 📖 Core Reading | DeepSeek-R1 paper: pure RL training with GRPO, cold-start problem, distillation pipeline; Mixtral paper: sparse MoE routing |
| **Hour 3** | 💻 Hands-on Coding | Install Ollama; pull DeepSeek-R1-Distill-7B; explore the API: `/api/generate`, `/api/chat`, streaming, model info |
| **Hour 4** | 💻 Hands-on Coding | Run DeepSeek-R1 on 20 MATH benchmark problems; parse reasoning traces (between `<think>` tags); analyse trace length vs correctness |
| **Hour 5** | 💻 Hands-on Lab | Benchmark DeepSeek-R1 vs GPT-4o-mini: run same 20 MATH problems + 10 coding tasks via API; compare accuracy, latency, cost (local vs API) |
| **Hour 6** | 🔨 Build Project | Set up llama.cpp: download GGUF model, test different quantisation levels (Q4_K_M, Q5_K_S, Q6_K); measure quality degradation vs speed improvement |
| **Hour 7** | 🔨 Build Project | Compare dense vs MoE inference: profile Mixtral 8x7B (if resources allow) or analyse published benchmarks; create trade-off analysis |
| **Hour 8** | 📝 Review & Notes | Create MoE architecture comparison table; Anki cards for: GRPO algorithm, MLA compression, expert routing, dense vs MoE trade-offs |

### Topics Covered
- DeepSeek-V3: Multi-head Latent Attention (MLA), fine-grained MoE (256 experts, 8 active)
- DeepSeek-R1: pure RL training with GRPO, cold-start, distillation
- Mixtral 8x7B: sparse MoE, top-2 routing, shared attention
- Qwen2.5: multilingual tokenisation, 128K context via YaRN
- Phi-3.5-mini and SmolLM: on-device LLMs
- Dense vs. MoE trade-offs
- Running open models: Ollama, LM Studio, llama.cpp GGUF, vLLM

### Resources
- [DeepSeek-V3 Technical Report](https://arxiv.org/abs/2412.19437) — Architecture innovations
- [DeepSeek-R1 Paper](https://arxiv.org/abs/2501.12948) — RL for reasoning
- [Mixtral Paper](https://arxiv.org/abs/2401.04088) — Sparse MoE
- [Qwen2.5 Technical Report](https://arxiv.org/abs/2412.15115) — Multilingual model
- [llama.cpp GitHub](https://github.com/ggerganov/llama.cpp) — CPU/GPU inference
- [Ollama](https://ollama.com/) — Easy local model running
- [LM Studio](https://lmstudio.ai/) — GUI for local models
- [Open LLM Leaderboard](https://huggingface.co/spaces/open-llm-leaderboard/open_llm_leaderboard) — Model comparisons

### Checkpoint ✅
- [ ] Ran DeepSeek-R1 locally and analysed reasoning traces
- [ ] Benchmarked local model vs API model on quality and latency
- [ ] Tested different GGUF quantisation levels
- [ ] Can explain MoE routing and expert collapse risks

---

## Day 14 — Multimodal LLMs & Vision-Language Models

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | CLIP paper: contrastive pretraining, image-text alignment, zero-shot transfer; ViT paper: patch embeddings, class token |
| **Hour 2** | 📖 Core Reading | LLaVA paper: architecture (ViT encoder → MLP connector → LLaMA decoder); Whisper paper: audio encoder-decoder architecture |
| **Hour 3** | 💻 Hands-on Coding | Use CLIP for zero-shot image classification: encode images + text prompts, compute cosine similarity, classify without training |
| **Hour 4** | 💻 Hands-on Coding | Use GPT-4o vision API: send images with structured prompts; experiment with detail levels (low/high/auto); parse structured responses |
| **Hour 5** | 💻 Hands-on Lab | Build document Q&A pipeline with GPT-4o vision: upload academic PDF pages as images, extract tables as JSON, extract figure descriptions |
| **Hour 6** | 🔨 Build Project | Extend document pipeline: process a 20-page PDF, extract all tables + figures + references into structured JSON; evaluate extraction accuracy manually |
| **Hour 7** | 🔨 Build Project | Whisper integration: transcribe audio files with word-level timestamps; build a simple audio Q&A system (transcribe → send to LLM → answer) |
| **Hour 8** | 📝 Review & Notes | Create multimodal model comparison table; Anki cards for: CLIP training objective, LLaVA architecture, ViT patch embedding, Whisper components |

### Topics Covered
- CLIP: contrastive image-text pretraining, zero-shot classification
- ViT: patch embeddings, class token, positional encoding for images
- LLaVA: ViT encoder → MLP connector → LLaMA decoder
- GPT-4o vision: native multimodality, dynamic resolution
- Gemini 1.5 Pro: 1M token context, interleaved modalities
- Document understanding: OCR-free models, Nougat, DocOwl
- Whisper: encoder-decoder, multilingual, timestamps
- Real-time audio: GPT-4o Realtime API

### Resources
- [CLIP Paper](https://arxiv.org/abs/2103.00020) — Contrastive vision-language
- [LLaVA Paper](https://arxiv.org/abs/2304.08485) — Visual instruction tuning
- [Whisper Paper](https://arxiv.org/abs/2212.04356) — Robust speech recognition
- [OpenAI Vision Guide](https://platform.openai.com/docs/guides/vision) — API usage
- [Gemini Multimodal Docs](https://ai.google.dev/gemini-api/docs/vision) — Google's API
- [ViT Paper](https://arxiv.org/abs/2010.11929) — Vision Transformer
- [OpenAI Whisper GitHub](https://github.com/openai/whisper) — Open-source ASR

### Checkpoint ✅
- [ ] Used CLIP for zero-shot image classification
- [ ] Built a document Q&A pipeline extracting structured data from PDFs
- [ ] Integrated Whisper for audio transcription
- [ ] Can explain CLIP's contrastive training objective and LLaVA's architecture

---

## Test an attention mask with a counterexample

For the second query, only the first two values are visible. Give a future token an enormous score. If the result changes, the implementation leaked future information. Subtracting the visible maximum also keeps exponentials in range.

```python
from math import exp
def read(scores, values, visible):
    s = scores[:visible]
    weights = [exp(x - max(s)) for x in s]
    return sum(w * v for w, v in zip(weights, values)) / sum(weights)
for future in (-1000, 1000):
    print(read([0, 0, future], [2, 4, 99], 2))
```

```text
3.0
3.0
```

## Week 2 Summary

### Key Concepts Mastered
| Day | Core Concept | Key Takeaway |
|-----|-------------|--------------|
| 8 | Attention Mechanisms | Multi-head attention lets the model attend to different aspects simultaneously; √d_k scaling prevents softmax saturation |
| 9 | Transformer Architecture | RoPE enables relative position encoding via rotation; KV cache is essential for efficient generation |
| 10 | Tokenisation & Pretraining | BPE is the dominant tokenisation; Chinchilla showed data matters as much as model size |
| 11 | Encoder Models (BERT) | DeBERTa's disentangled attention is SOTA for encoders; Sentence-BERT enables efficient retrieval |
| 12 | Decoder Models (GPT) | GQA reduces KV cache memory; decoding strategy dramatically affects output quality |
| 13 | Open-Source LLMs | MoE gives better quality per FLOP but higher total memory; GRPO enables RL training without critic |
| 14 | Multimodal LLMs | CLIP aligns vision and language in shared space; LLaVA connects ViT to LLM decoder |

### Weekly Project Deliverables
- [ ] Multi-head attention implementation from scratch
- [ ] nanoGPT trained on tiny-shakespeare
- [ ] BPE tokeniser from scratch with cross-lingual analysis
- [ ] DeBERTa vs DistilBERT fine-tuning comparison
- [ ] Semantic similarity system with Sentence-BERT + FAISS
- [ ] Decoding strategy playground with diversity metrics
- [ ] Document Q&A pipeline with GPT-4o vision

### Recommended Reading Order
1. The Illustrated Transformer (Jay Alammar)
2. Attention Is All You Need (paper)
3. Karpathy nanoGPT walkthrough (YouTube)
4. BERT paper + The Illustrated BERT
5. LLaMA 3 Technical Report
6. DeepSeek-V3 and R1 papers
7. CLIP paper

---

## Week 2 — Scenario-Based Interview Questions (30)

### Attention & Transformer Architecture (Q1–Q10)

**Q1: You're building a document summarization system. The input documents are up to 50K tokens, but your Transformer model was pretrained with a 4K context window. Walk through the technical options to handle this, with trade-offs.**

**Answer:** Options: (1) **Chunking + hierarchical summarization**: Split document into 4K chunks, summarize each chunk, then summarize the summaries. Simple but loses cross-chunk context and nuance. Works for extractive-style summaries. (2) **RoPE extension (YaRN/NTK-aware)**: Extend the position encoding from 4K to 50K by scaling the RoPE frequency bases. YaRN applies NTK-aware interpolation + attention temperature scaling. Requires fine-tuning on long-context data (a few thousand examples). Quality degrades gracefully — accuracy drops ~5-10% beyond 2× training length, more beyond 4×. (3) **Sliding window attention (Mistral-style)**: Each token attends to the nearest W tokens (e.g., W=4K). Local context is preserved, but global context is only propagated through intermediate tokens across layers. Good for tasks where local context matters most. (4) **Use a long-context model**: Switch to LLaMA 3.1 (128K), Gemini 1.5 Pro (1M), or Claude (200K). These were pretrained/fine-tuned with long context. Most practical solution for production. (5) **RAG approach**: Embed the document in chunks, retrieve relevant chunks based on the query/task, summarize only relevant sections. Works well when you need specific information, not full-document understanding. **Recommendation**: For production, use a long-context model (option 4). For custom models, YaRN extension (option 2) with continued pretraining on long documents.

---

**Q2: During inference with your GPT-style model, generation becomes progressively slower as the output gets longer. The first token takes 100ms but the 1000th token takes 2 seconds. Explain what's happening and how to fix it.**

**Answer:** The root cause is the KV cache growing linearly with sequence length. During autoregressive generation, at each step the model must: (1) Compute Q for the new token, (2) Append new K, V to the cache, (3) Compute attention between the new Q and ALL cached K, V. The attention computation is O(n) where n is the current sequence length, so each subsequent token is more expensive. KV cache memory = 2 × n_layers × n_kv_heads × seq_len × d_head × dtype_bytes. For LLaMA 3.1 8B with 32 layers, 8 KV heads, d_head=128, BF16: cache = 2 × 32 × 8 × seq_len × 128 × 2 = 131KB per token. At 1000 tokens = 131MB. At 10K tokens = 1.3GB. **Fixes**: (1) **PagedAttention (vLLM)**: Allocate KV cache in non-contiguous blocks like virtual memory — eliminates waste from pre-allocation, enables efficient memory sharing across requests. (2) **Grouped-Query Attention (GQA)**: LLaMA 3 uses 8 KV heads instead of 32 Q heads — 4× reduction in KV cache. (3) **KV cache quantization**: Store K, V in INT8 instead of BF16 — 2× memory reduction with minimal quality loss. (4) **Sliding window KV cache (Mistral)**: Only keep the last W tokens in cache — O(W) memory and compute. (5) **Speculative decoding**: Use a small draft model to generate N candidate tokens, verify all at once with the large model. Reduces the number of large model forward passes.

---

**Q3: You need to fine-tune a BERT model for named entity recognition (NER) on medical text. The pre-trained BERT model doesn't know medical terminology. How do you approach this?**

**Answer:** Multi-step approach: (1) **Start with a domain-adapted model**: Use BioBERT, PubMedBERT, or ClinicalBERT instead of base BERT. These were further pretrained on biomedical text, so their MLM heads already understand medical terminology. PubMedBERT (trained from scratch on PubMed) generally outperforms BioBERT (continued pretraining) for biomedical NER. (2) **If domain model doesn't exist**: Continue pretraining BERT-base on your medical corpus with MLM objective (domain-adaptive pretraining). Use a lower LR (1e-5) and train for 10-50K steps on medical text. This teaches the model medical vocabulary and context patterns. (3) **NER fine-tuning**: Add a token classification head (Linear layer) on top of BERT's token embeddings. Each token gets a BIO tag (B-Disease, I-Disease, O). Use CrossEntropyLoss with class weights (O is very frequent). LR=2e-5 to 5e-5, train 3-10 epochs. (4) **Subword alignment**: BERT tokenizes "myocardial" as ["my", "##oc", "##ard", "##ial"]. For NER, assign the entity label to the first subword token and ignore (or average) the rest during prediction. (5) **DeBERTa-v3 consideration**: DeBERTa-v3's disentangled attention often outperforms BERT variants on NER by 2-3 F1 points. Worth trying even without domain pretraining. (6) **Evaluation**: Use entity-level F1 (seqeval library), not token-level — a partially correct entity span is counted as wrong.

---

**Q4: Your Transformer model's attention visualization shows that in deeper layers, most heads attend to the first token ([CLS] or BOS). Is this a bug? What's happening?**

**Answer:** This is the **attention sink** phenomenon, and it's not a bug — it's a well-documented behavior. Explanation: (1) **Softmax forces a distribution**: Attention weights must sum to 1. When a head doesn't need to attend to anything meaningful (no strong signal), it has to put the probability mass somewhere. The first token serves as a "no-op" sink. (2) **Why the first token**: During pretraining, the first token is always present regardless of content, so the model learns it's a safe default. It acts like a bias term — attending to it effectively means "don't change the representation much." (3) **Positional artifact**: With absolute positional encoding, the first position is distinctive. With RoPE, this is less pronounced but still exists due to training distribution. (4) **StreamingLLM (Xiao et al.)**: This paper showed that keeping the first 4 "attention sink" tokens + a sliding window of recent tokens enables infinite-length generation without quality degradation. The sink tokens stabilize the attention pattern. (5) **Impact**: Sink heads are not wasted — they allow the model to selectively "ignore" when appropriate. Pruning them hurts performance. (6) **Architectural solutions**: ALiBi doesn't have this issue as strongly because its linear bias discourages attending to distant tokens differently. Pre-RoPE models (absolute position) show stronger sink behavior.

---

**Q5: You're choosing between fine-tuning DeBERTa-v3-base (86M params) and using GPT-4o with few-shot prompting for a text classification task with 10K labeled examples. Walk through the decision framework.**

**Answer:** Decision factors: **DeBERTa fine-tuning advantages**: (1) **Latency**: ~5ms per inference (GPU) vs ~500ms for GPT-4o API call. For high-throughput (>100 QPS), this is decisive. (2) **Cost**: After one-time training (~$5 on cloud GPU), inference is ~$0.001 per 1000 samples vs ~$0.01-0.05 per sample for GPT-4o. At 1M predictions/month: DeBERTa ~$10/month vs GPT-4o ~$10K-50K/month. (3) **Privacy**: Data stays on your infrastructure — critical for healthcare, finance, legal. (4) **Determinism**: Same input always produces same output (no temperature/sampling randomness). (5) **Accuracy**: With 10K labeled examples, fine-tuned DeBERTa often matches or beats GPT-4o few-shot for classification (DeBERTa is specifically designed for discriminative tasks). **GPT-4o advantages**: (1) **No training pipeline needed**: Ship in hours, not days. (2) **Flexibility**: Easy to change label taxonomy without retraining. (3) **Explanations**: Can generate reasoning alongside classifications. (4) **Low-data scenarios**: With <100 examples, few-shot GPT-4o wins. **Recommendation for 10K examples**: Fine-tune DeBERTa for production use (cheaper, faster, private). Use GPT-4o for prototyping and as a labeling assistant to expand the dataset. Hybrid: use GPT-4o as a teacher to label additional data, then distill into DeBERTa.

---

**Q6: You need to implement multi-head attention but your GPU has limited memory. Someone suggests reducing the number of heads from 12 to 4 while keeping d_model=768. What are the implications?**

**Answer:** With d_model=768 and 12 heads: d_head = 768/12 = 64. With 4 heads: d_head = 768/4 = 192. **Parameter count**: MHA has 4 projection matrices (Q, K, V, O) each of size d_model × d_model = 768². This is independent of the number of heads — splitting into heads doesn't change total parameters. So memory for weights is identical. **What changes**: (1) **Attention pattern diversity**: 12 heads learn 12 different attention patterns (positional, syntactic, semantic, etc.). With 4 heads, the model has fewer "slots" for distinct patterns. Empirically, reducing from 12 to 4 can drop accuracy 1-3% on NLU benchmarks. (2) **Attention computation memory**: Attention scores are stored as [batch, heads, seq_len, seq_len]. With 4 heads: 4 × seq_len² vs 12 × seq_len². 3× memory savings for attention maps. For seq_len=2048: 12 heads = 192MB, 4 heads = 64MB (BF16). (3) **Better alternatives for memory**: (a) **GQA (Grouped Query Attention)**: Keep 12 Q heads but share K, V across groups (e.g., 4 KV head groups). Same attention diversity, 3× less KV cache. Used in LLaMA 3. (b) **Flash Attention**: Reduces attention memory from O(n²) to O(n) by tiling — keeps full head count without memory penalty. (c) **Gradient checkpointing**: Recompute attention during backward instead of storing. **Recommendation**: Don't reduce heads — use Flash Attention (free lunch) or GQA if KV cache is the bottleneck.

---

**Q7: You're building a machine translation system. Should you use an encoder-decoder Transformer (like T5) or a decoder-only model (like LLaMA)? Justify with architecture-level reasoning.**

**Answer:** **Encoder-decoder (T5/mBART)**: The encoder processes the full source sentence bidirectionally (each token attends to all others), creating rich source representations. The decoder then generates the target autoregressively, using cross-attention to selectively attend to relevant source tokens. **Advantages**: (1) Bidirectional source encoding captures full context — critical for reordering languages (Japanese→English). (2) Cross-attention explicitly learns source-target alignment. (3) Source processing is done once, then reused for every target token — efficient for long source texts. (4) Architecturally designed for seq2seq tasks. **Decoder-only (LLaMA/GPT)**: Format as "Translate: [source] → [target]". The model processes source tokens causally (each source token only sees previous source tokens). **Advantages**: (1) Simpler architecture, one model for many tasks. (2) Benefits from massive pretraining scale (LLaMA 3.1 405B vs T5 11B). (3) In-context learning — works without fine-tuning for many language pairs. **Empirical evidence**: For dedicated MT systems, encoder-decoder still wins at equal parameter count. But large decoder-only models (70B+) match or exceed smaller encoder-decoder models through sheer scale. **Recommendation**: For production MT system: fine-tune NLLB-200 (encoder-decoder, 54B, 200 languages) or mBART. For occasional translation within a general-purpose system: use a decoder-only LLM with few-shot prompting.

---

**Q8: You implemented BPE tokenization and notice that "unhappiness" is tokenized as ["un", "happiness"] but "unhappy" is tokenized as ["unhappy"]. A linguist on your team complains this is inconsistent. Explain why this happens and whether it matters.**

**Answer:** BPE is a statistical algorithm, not a linguistic one. It builds vocabulary through greedy byte-pair merges based on frequency in the training corpus. "unhappy" appears frequently enough to be a single token, but "unhappiness" is rarer, so BPE splits it into the most common subwords: "un" + "happiness" (or "un" + "happ" + "iness" depending on merge order). **Why this happens**: BPE merges are purely frequency-driven. If "unhappy" appeared 10K times but "unhappiness" only 500 times, BPE would create a token for "unhappy" but not "unhappiness." The suffix "-ness" might be a separate token that wasn't merged. **Does it matter?** For modern Transformers: mostly no. (1) The model learns that ["un", "happiness"] and ["unhappy"] have related meanings through pretraining — embedding layers learn subword composition. (2) Contextual embeddings from Transformer layers capture the full word meaning regardless of tokenization. (3) Fertility (tokens per word) affects inference cost but not accuracy much. **When it matters**: (1) Cross-lingual tokenization — BPE trained on English fragments non-Latin scripts heavily (Chinese character → 3-4 tokens vs 1 for English word). This creates unfairness in context window usage. (2) Token-level tasks (NER) require subword-to-word alignment. (3) Very rare words get split into many tokens, which can confuse the model. **Better alternatives**: SentencePiece Unigram model uses a probabilistic approach and can do subword regularization (multiple tokenizations during training), which improves robustness.

---

**Q9: Your model generates repetitive text: "The cat sat on the mat. The cat sat on the mat. The cat sat on the mat..." Explain the root cause and propose solutions with their trade-offs.**

**Answer:** Root cause: Autoregressive models assign high probability to text similar to what they've already generated. Once a pattern starts, the conditional probability of continuing it increases, creating a positive feedback loop. This is exacerbated by: (1) **Greedy/beam search**: Maximizing probability favors repetition because common n-grams get reinforced. (2) **High attention to recent tokens**: The model's attention naturally focuses on recent context. **Solutions**: (1) **Repetition penalty** (α=1.1-1.3): Divide logits of already-generated tokens by α. Simple and effective but can suppress legitimate repetition (e.g., in poetry or dialogue). (2) **Frequency penalty**: Subtract `penalty × count(token)` from logits. Progressively discourages tokens proportional to how often they've appeared. (3) **Presence penalty**: Subtract a fixed penalty for any token that has appeared (regardless of count). Less aggressive than frequency penalty. (4) **Top-p (nucleus) sampling** (p=0.9): Sample from the minimal set of tokens whose cumulative probability ≥ p. Introduces diversity while staying in the plausible distribution. Better than top-k which is vocabulary-size-dependent. (5) **Temperature** (T=0.7-1.0): Higher temperature flattens the distribution, increasing diversity. Too high (>1.5) produces incoherent text. (6) **min-p sampling**: Only consider tokens with probability ≥ min_p × max_probability. Adapts dynamically to the model's confidence. **Best practice**: temperature=0.7 + top_p=0.9 + repetition_penalty=1.1 for creative text. For factual tasks, temperature=0 (greedy) with repetition_penalty=1.1.

---

**Q10: Your company wants to build a chatbot using an open-source LLM. You need to choose between LLaMA 3.1 8B, Mistral 7B, and Qwen2.5 7B. Walk through your evaluation methodology.**

**Answer:** Structured evaluation: (1) **Define task requirements**: What does the chatbot do? (Customer support, coding assistant, general conversation). What languages? What response length? What latency/throughput requirements? (2) **Benchmark on your specific use case**: Create a test set of 100-200 representative queries with expected outputs. Categories: simple factual, multi-turn conversation, instruction following, edge cases, safety. Rate outputs 1-5 on helpfulness, accuracy, safety. (3) **Automated benchmarks**: Run on standard benchmarks relevant to your task: MMLU (knowledge), HumanEval (coding), MT-Bench (conversation), IFEval (instruction following). Compare published scores: LLaMA 3.1 8B generally leads on English reasoning, Qwen2.5 7B excels at multilingual and math, Mistral 7B is strong on coding. (4) **Inference characteristics**: Measure on your target hardware: tokens/sec, TTFT, memory usage. Mistral's sliding window attention uses less KV cache memory. LLaMA 3.1 supports 128K context natively. (5) **Quantization friendliness**: Test at Q4_K_M quantization — some models degrade more than others. LLaMA 3.1 tends to quantize well. (6) **License**: LLaMA 3.1 (Meta Community License — commercial OK with >700M MAU restriction), Mistral 7B (Apache 2.0 — fully permissive), Qwen2.5 (Apache 2.0). (7) **Ecosystem**: LLaMA has the largest community, most fine-tuned variants, best tooling support. (8) **Fine-tuning data**: If you plan to fine-tune, test which base model responds best to your instruction data (run QLoRA on each, compare). **Recommendation process**: Narrow to 2 candidates on benchmarks, then do blind human evaluation on your specific use case with 3 evaluators.

---

### Tokenization & Pretraining (Q11–Q15)

**Q11: Your LLM occasionally generates nonsensical code variable names like "variabl" or "funciton". This doesn't happen with English prose. Diagnose the tokenization issue.**

**Answer:** This is a tokenization artifact. BPE tokenizers split rare words into subword tokens. Code identifiers are often: (1) camelCase or snake_case compounds not in the vocabulary (e.g., "calculateTotalPrice" → ["calculate", "Total", "Price"] or ["calc", "ulate", "T", "otal", "Pr", "ice"]). (2) During generation, the model predicts one subword token at a time. If the first subword tokens suggest "variabl", the model must predict the next token to complete the word. If the probability distribution is spread across ["e", "es", "y"], the model might sample an incorrect completion or truncate. (3) **Why prose doesn't have this issue**: Common English words ("the", "happy", "running") are single tokens or well-established 2-token splits. Code identifiers are more diverse and less frequent in training data. **Fixes**: (1) **Code-specific tokenizer**: Models like CodeLlama use tokenizers trained on code corpora, with common code patterns as single tokens. (2) **Structured output decoding**: Use grammar-constrained generation — restrict the output to valid Python identifiers using a finite-state machine. The Outlines library supports this. (3) **Higher temperature for code is bad**: Use temperature=0 for code generation to maximize the most likely completion. (4) **Post-processing**: Run generated code through a linter and auto-correct obvious typos.

---

**Q12: A researcher claims their 3B parameter model outperforms GPT-3 (175B) on several benchmarks because they used "better data." Is this plausible? What would you investigate?**

**Answer:** Yes, this is plausible and aligns with Chinchilla scaling laws. **Why data quality matters more than model size**: (1) **Chinchilla (Hoffmann et al., 2022)** showed that GPT-3 was significantly undertrained — 175B parameters were trained on only 300B tokens. The compute-optimal ratio is ~20 tokens per parameter, suggesting GPT-3 needed ~3.5T tokens. (2) **Phi series (Microsoft)**: Phi-1.5 (1.3B) matches models 10× its size by training on "textbook-quality" synthetic data — carefully curated, diverse, educational content. (3) **LLaMA 3.1 8B** trained on 15T tokens outperforms many 70B models trained on 2T tokens. **What to investigate**: (1) **Benchmark validity**: Are the benchmarks contaminated? Check if test data appears in the training set (n-gram overlap). Use held-out benchmarks like LiveBench that use new data. (2) **Data composition**: What's in their training data? Synthetic data? Filtered web data? Domain-specific data that overlaps with benchmarks? (3) **Benchmark breadth**: A model can overfit to specific benchmarks. Check performance across diverse tasks — if it excels on MMLU but fails on conversational tasks, the data was likely narrow. (4) **Downstream task performance**: Benchmarks don't always correlate with real-world usefulness. Test on the actual intended use case. (5) **Data quantity**: Even with quality data, 3B models have capacity limits. They'll struggle with tasks requiring broad world knowledge that larger models memorize.

---

**Q13: You need to build a tokenizer for a new language model that will handle English, Chinese, Arabic, and code equally well. What are the key design decisions?**

**Answer:** Key decisions: (1) **Byte-level vs character-level base**: Start with byte-level BPE (like GPT-4's cl100k_base) — this guarantees zero OOV tokens since any byte sequence can be represented. Character-level fails for languages with huge character sets (Chinese has 50K+ common characters). (2) **Vocabulary size**: 100K-200K tokens is the modern standard. Larger vocabulary: fewer tokens per text (faster inference, more context) but larger embedding matrix (memory). Trade-off: cl100k_base uses 100K, LLaMA 3 uses 128K. For 4 diverse languages + code, 128K minimum. (3) **Training data balance**: The BPE merge algorithm must see balanced data across languages. If 80% English, Chinese/Arabic get poor tokenization (high fertility — many tokens per word). Solution: upsample underrepresented languages or use SentencePiece with `--character_coverage=0.9999` to ensure all scripts are covered. (4) **Pre-tokenization**: Define word boundary rules per script. English/Arabic: split on whitespace + punctuation. Chinese/Japanese: split on character boundaries (each character is a potential word). Code: split on whitespace but keep indentation, operators, and brackets as units. (5) **Special tokens**: `<|begin|>`, `<|end|>`, `<|code|>`, language tags `<|en|>`, `<|zh|>`. (6) **Fertility target**: Aim for 1.2-1.8 tokens per word for English, 1.5-2.5 per character for Chinese. Test with: `len(tokenizer.encode(text)) / len(text.split())`. (7) **Normalization**: NFKC Unicode normalization for Arabic (different forms of same character). No case folding (preserve case information).

---

**Q14: Your pretrained language model achieves perplexity 15 on the validation set. Your manager asks what this means practically and whether it's "good." Explain.**

**Answer:** Perplexity = exp(cross-entropy) = exp(average negative log-likelihood per token). Perplexity of 15 means that, on average, the model is as uncertain as choosing uniformly among 15 tokens at each position. With a vocabulary of 100K tokens, this is very selective (15/100K = 0.015%). **Is it good?** Depends on context: (1) **Comparison to SOTA**: GPT-3 achieved perplexity ~15-20 on standard benchmarks (Penn Treebank). LLaMA 2 70B achieves ~5-8 on similar benchmarks. Modern 7B models achieve ~8-12. So perplexity 15 from a smaller model is reasonable but not cutting-edge. (2) **Domain dependence**: Perplexity varies dramatically by domain. News text (predictable, formulaic): PPL ~10. Code (structured, keyword-heavy): PPL ~5-8. Poetry/creative writing (surprising, diverse): PPL ~30-50. Medical text with rare terminology: PPL ~20-40. (3) **Practical implications**: Lower perplexity ≠ always better text. A model that memorizes training data has low perplexity but generates repetitive text. A creative model has higher perplexity but produces more interesting outputs. (4) **What to report alongside**: (a) Perplexity on different domains, (b) downstream task performance (MMLU, HumanEval), (c) human evaluation of generated text quality, (d) calibration — is the model's confidence aligned with its accuracy? (5) **Pitfall**: Perplexity is not comparable across tokenizers — a model with smaller vocabulary has higher perplexity but may generate identical text. Normalize by bits-per-character for fair comparison.

---

**Q15: You're deciding between pretraining a new 7B model from scratch vs. continuing pretraining (CPT) from an existing LLaMA 3.1 8B checkpoint on your domain-specific corpus. What factors determine the decision?**

**Answer:** **Continue pretraining (CPT) from LLaMA 3.1** if: (1) Your domain uses standard natural language (legal, medical, finance) — the general knowledge transfers well. (2) Your domain corpus is <100B tokens — insufficient for training from scratch (Chinchilla optimal for 7B is ~140B tokens). (3) You need to ship quickly — CPT requires 10-100× less compute than pretraining. (4) You want to preserve general capabilities while adding domain knowledge. **CPT details**: LR = 1e-5 to 5e-5 (10× lower than pretraining), train for 5K-50K steps, mix 10-30% general data to prevent catastrophic forgetting of general capabilities. **Train from scratch** if: (1) Your domain is fundamentally different from web text (e.g., DNA sequences, molecular formulas, a new programming language). (2) You have 500B+ tokens of domain data. (3) You need a custom tokenizer (existing tokenizer is inefficient for your domain — e.g., chemical formulas get split into meaningless bytes). (4) You need a different architecture (different attention pattern, smaller/larger model). **Cost comparison**: Pretraining 7B on 140B tokens ≈ 100K GPU-hours (A100) ≈ $200K-500K. CPT on 10B tokens ≈ 5K GPU-hours ≈ $10K-25K. **Recommendation**: Almost always CPT unless you have a very specialized domain + large corpus + budget. For most teams, CPT from LLaMA/Mistral + QLoRA fine-tuning is the pragmatic path.

---

### LLM Architectures (Q16–Q22)

**Q16: You're building a semantic search system and need to choose between Sentence-BERT (bi-encoder) and a cross-encoder for reranking. A colleague says "just use the cross-encoder for everything." Explain why this won't work.**

**Answer:** **Scalability math**: A cross-encoder takes a (query, document) pair as input and outputs a relevance score. For a query against 1M documents: 1M forward passes needed. At 10ms per pass = 10,000 seconds (2.7 hours per query). Completely impractical. **Bi-encoder**: Encode all documents once (offline), store embeddings. At query time: encode query (10ms), compute cosine similarity against all embeddings (< 10ms with FAISS HNSW). Total: ~20ms. The trade-off is accuracy — cross-encoders are ~5-10% more accurate because they see query and document tokens together and can model fine-grained interactions (word overlap, paraphrases, negation). **Solution: two-stage retrieval**: Stage 1 (bi-encoder): Retrieve top-100 candidates with Sentence-BERT or bge-m3. Fast but imprecise. Stage 2 (cross-encoder reranker): Score the 100 candidates with a cross-encoder (e.g., bge-reranker-v2 or Cohere Rerank). 100 × 10ms = 1 second. Return top-10. This gives cross-encoder accuracy at bi-encoder speed. **When to skip reranking**: (1) Latency budget is <100ms total, (2) result quality from bi-encoder alone is sufficient, (3) the query volume is extremely high (>10K QPS). **ColBERT alternative**: Late interaction model — encode query and document separately (bi-encoder speed for storage), but compute fine-grained token-level similarity at query time. 2-5× slower than bi-encoder but approaches cross-encoder quality.

---

**Q17: A client asks you to run LLaMA 3.1 70B on their on-premise server with 4× NVIDIA A100 80GB GPUs. Walk through the deployment architecture.**

**Answer:** **Memory calculation**: LLaMA 3.1 70B in BF16 = 70B × 2 bytes = 140GB. Exceeds single GPU (80GB). Need model parallelism across 4 GPUs. **Option 1 — Tensor Parallelism (TP=4)**: Split each weight matrix across 4 GPUs. Each GPU holds ~35GB of model weights. Remaining ~45GB per GPU for KV cache and activations. KV cache per token (GQA with 8 KV heads): 2 × 80 layers × 8 heads × 128 dim × 2 bytes = 327KB. With 45GB available: supports ~140K tokens of context across requests. Use vLLM with `--tensor-parallel-size 4`. **Option 2 — Quantization + fewer GPUs**: AWQ 4-bit: 70B × 0.5 bytes = 35GB → fits on 1 GPU with room for KV cache. Quality drops ~1-2% on benchmarks. Use 2 GPUs with TP=2 for better throughput. **Deployment stack**: (1) **vLLM**: PagedAttention for efficient KV cache, continuous batching for throughput. Start: `python -m vllm.entrypoints.openai.api_server --model meta-llama/Llama-3.1-70B --tensor-parallel-size 4 --gpu-memory-utilization 0.9`. (2) **OpenAI-compatible API**: vLLM exposes `/v1/chat/completions` endpoint. (3) **Reverse proxy (Nginx)**: TLS termination, rate limiting. (4) **Monitoring**: Prometheus metrics from vLLM + Grafana dashboard (QPS, latency, GPU utilization, KV cache usage). **Throughput estimate**: With TP=4 on A100s, expect ~30-50 tokens/second per request, ~200-400 tokens/second aggregate with continuous batching of 8-16 concurrent requests.

---

**Q18: You fine-tuned a GPT-style model for code generation. It generates syntactically valid Python but frequently produces code that doesn't actually solve the problem (low pass@1 on HumanEval). How do you improve it?**

**Answer:** Systematic improvement: (1) **Diagnosis**: Analyze failure cases — is it misunderstanding the problem (wrong algorithm), making logic errors (right approach, wrong implementation), or producing incomplete code? This determines the fix. (2) **Data quality**: Fine-tuning data quality matters more than quantity. Filter for: code that passes tests, well-documented functions, diverse algorithms. Remove: LeetCode-style memorized solutions (overfit), code with bugs, incomplete snippets. (3) **Best-of-N with execution feedback**: Generate N=10 solutions, execute all against test cases, return the passing one. pass@10 is typically 2-3× higher than pass@1. This is a zero-cost accuracy boost at inference time. (4) **Process Reward Model (PRM)**: Train a verifier that scores each line/step of code. Generate N solutions → rank by PRM score → pick best. Better than random N because it selects structurally sound code. (5) **RLHF/DPO on code**: Create preference pairs: (chosen = code that passes tests, rejected = code that fails). DPO training aligns the model toward correct solutions. (6) **Self-repair loop**: Generate code → execute → if fails, feed error traceback back to the model → regenerate. Most models can fix simple errors when shown the traceback. (7) **Chain-of-thought**: Prompt the model to first plan the algorithm in comments, then implement. This significantly improves complex problem solving. (8) **Test-case generation**: Ask the model to generate test cases first, then write code that passes them. Self-consistency check.

---

**Q19: Your team is debating between using GPT-4o (API) vs. deploying DeepSeek-V3 (open-source, 685B total, 37B active) on your own infrastructure. Frame the decision.**

**Answer:** **GPT-4o (API)**: Pros: (1) No infrastructure management, (2) state-of-the-art quality on most benchmarks, (3) multimodal (vision + audio), (4) structured outputs and function calling are refined, (5) pay-per-token with no fixed costs. Cons: (1) Data leaves your infrastructure — compliance risk for regulated industries, (2) vendor lock-in, (3) rate limits may constrain throughput, (4) cost at scale ($2.50/M input, $10/M output) — 10M requests/month = ~$50K-100K/month. **DeepSeek-V3 (self-hosted)**: Pros: (1) Data stays on-premise — full privacy, (2) no per-token cost after infrastructure investment, (3) customizable — can fine-tune for your domain, (4) no rate limits — scale horizontally, (5) MoE architecture: only 37B active params out of 685B, making inference more efficient than a dense 685B model. Cons: (1) Requires 8× A100 80GB or 8× H100 for BF16 (685B × 2 bytes = 1.37TB, but MoE loads all experts in memory), (2) infrastructure ops team needed, (3) quality may lag GPT-4o by 5-10% on some tasks, (4) hardware cost: 8×H100 ≈ $250K purchase or ~$25K/month cloud rental. **Decision framework**: Self-host if: (a) data privacy is non-negotiable, (b) monthly API spend would exceed $25K, (c) you need custom fine-tuning, (d) you have ML infrastructure expertise. Use API if: (a) speed to market matters, (b) variable/low volume, (c) multimodal is needed, (d) small team without GPU ops experience. **Hybrid**: Use self-hosted for high-volume routine tasks, GPT-4o API for complex/multimodal tasks.

---

**Q20: You're using CLIP for image search. Users complain that searching for "a red car on a snowy road" returns images of red objects and snowy scenes separately, but not images matching the full description. Explain and fix.**

**Answer:** **Root cause**: CLIP was trained with contrastive learning on (image, caption) pairs. It encodes each modality into a shared embedding space where matching pairs are close. However, CLIP's text encoder processes the caption holistically — the embedding is a single point representing the overall meaning. The issue is **compositional understanding**: CLIP struggles with multi-attribute queries because it encodes the overall concept, not attribute-object bindings. "Red car on snowy road" gets mapped near both "red" things and "snowy" things, but the intersection isn't well-represented. **Fixes**: (1) **Re-ranking with a VLM**: Use CLIP for initial retrieval (top-100), then re-rank with a vision-language model (GPT-4o vision, LLaVA) that can verify compositional attributes. Prompt: "Does this image show a red car on a snowy road? Score 1-5." (2) **Negative prompts**: Use CLIP score(image, "red car on snowy road") - 0.3 × score(image, "red car without snow") - 0.3 × score(image, "snowy road without car"). This penalizes partial matches. (3) **SigLIP or EVA-CLIP**: Newer CLIP variants with better compositional understanding. SigLIP uses sigmoid loss instead of softmax, improving fine-grained matching. (4) **Structured queries**: Decompose the query: retrieve images matching "car" AND "snow" using metadata filters, then rank by CLIP similarity to the full query. (5) **Fine-tune CLIP on compositional data**: Train on hard negatives specifically designed to test attribute binding (e.g., "red car" vs "blue car" on same road).

---

**Q21: During BERT fine-tuning, your model overfits severely — train accuracy 99%, val accuracy 70%. You only have 500 labeled examples. What's your strategy?**

**Answer:** With 500 examples, overfitting is expected for an 86M parameter model. Strategy: (1) **Reduce effective model capacity**: (a) Freeze lower BERT layers (first 8 of 12) — only fine-tune top 4 layers + classification head. This reduces trainable params from 86M to ~30M. (b) Add dropout after the pooling layer (0.3-0.5). (c) Use a smaller model: DistilBERT (66M) or TinyBERT (14M). (2) **Regularization**: (a) Weight decay = 0.01-0.1 in AdamW. (b) Label smoothing ε=0.1 — softens targets, reduces overconfidence. (c) Early stopping: monitor val loss, stop when it starts increasing (patience=3 epochs). (3) **Data augmentation for NLP**: (a) Back-translation: translate to French → translate back to English. Creates paraphrases. (b) Synonym replacement (WordNet): randomly replace words with synonyms. (c) Random deletion/insertion of words. (d) EDA (Easy Data Augmentation): combines these. Typically 2-5× the dataset size. (4) **Few-shot learning alternatives**: (a) SetFit: contrastive fine-tuning of Sentence-BERT with 8-64 examples per class, then logistic regression on embeddings. Often beats full BERT fine-tuning at low-data. (b) Pattern-exploiting training (PET): convert classification to cloze task, use BERT's MLM head. (c) GPT-4o labeling: use GPT-4o to label 5000 more examples, then fine-tune on the larger set. (5) **Cross-validation**: With 500 examples, a single 80/20 split is unreliable. Use 5-fold CV to get reliable accuracy estimates.

---

**Q22: Your Whisper transcription system works well for clear English audio but produces garbage for noisy call center recordings with accented speakers. How do you improve it?**

**Answer:** Multi-level approach: (1) **Audio preprocessing**: (a) Noise reduction: apply spectral gating (noisereduce library) to suppress background noise while preserving speech. (b) Voice Activity Detection (VAD): use Silero VAD to identify speech segments, discard silence/noise-only segments. (c) Volume normalization: apply peak normalization to ensure consistent input levels. (d) Resampling: Whisper expects 16kHz — ensure audio is properly resampled. (2) **Model selection**: (a) Use Whisper-large-v3 instead of base/small — significantly better on accented and noisy speech. (b) Try whisper-large-v3-turbo for faster inference with similar quality. (c) For specific accents, fine-tune Whisper on accent-specific data using LoRA (Whisper supports PEFT). (3) **Decoding parameters**: (a) Set `language="en"` explicitly — don't let Whisper auto-detect, which can misidentify accented English as another language. (b) Use `beam_size=5` instead of greedy for better accuracy. (c) Set `condition_on_previous_text=False` for long recordings — prevents error propagation. (d) Use `no_speech_threshold=0.6` (default) to skip noise segments. (4) **Domain adaptation**: Fine-tune Whisper on 10-50 hours of transcribed call center audio. Focus on the specific accents and terminology in your domain. (5) **Post-processing**: (a) LLM-based correction: pass raw transcription through GPT-4o-mini with prompt "Correct any transcription errors in this call center conversation." (b) Custom vocabulary: inject domain-specific terms (product names, jargon) as initial prompt text. (6) **Evaluation**: Compute WER (Word Error Rate) before/after each improvement on a held-out test set of 100 call center recordings with manual transcriptions.

---

### Multimodal & Open-Source LLMs (Q23–Q30)

**Q23: Your team deployed a LLaVA-based document understanding system. It works well for photos but fails on scanned PDFs with tables. The model hallucinates cell values. Diagnose and fix.**

**Answer:** **Root cause**: LLaVA's vision encoder (CLIP ViT) was trained on natural images, not document layouts. It lacks understanding of: (1) Table structure — row/column alignment, cell boundaries, merged cells. (2) Dense text — OCR-quality character recognition is needed but CLIP embeddings capture semantics, not exact characters. (3) Spatial relationships — which value belongs to which header. **Fixes**: (1) **Use a document-specific VLM**: Switch to models designed for documents: (a) **Florence-2** or **Donut** — trained specifically on document understanding tasks. (b) **GPT-4o with vision** — much better at tables than LLaVA because of extensive document training. (c) **Qwen-VL** — strong at OCR and structured document parsing. (2) **OCR + LLM pipeline**: Don't rely on the VLM for character-level reading. Use a dedicated OCR engine (Tesseract, Azure Document Intelligence, AWS Textract) to extract text and table structure first, then pass the structured text to an LLM for reasoning. This separates perception from reasoning. (3) **Image preprocessing for scanned PDFs**: (a) Increase DPI to 300+, (b) binarize (convert to black/white), (c) deskew rotated pages, (d) split tables into individual cells using OpenCV contour detection. (4) **Table-specific models**: Microsoft's Table Transformer detects table structure (rows, columns, headers) from images. Use it to extract structure, then OCR each cell individually. (5) **Grounding verification**: Ask the model to cite exact cell coordinates. If it can't ground its answer to specific regions, it's likely hallucinating.

---

**Q24: You need to evaluate two LLMs for your application. Model A scores higher on MMLU (72 vs 68) but Model B scores higher on MT-Bench (8.2 vs 7.5). Which do you pick?**

**Answer:** These benchmarks measure fundamentally different capabilities: **MMLU** (Massive Multitask Language Understanding): 57 subjects, multiple-choice format. Measures factual knowledge and reasoning across domains (STEM, humanities, social sciences). Correlates with model size and pretraining data quality. Good for: knowledge-intensive tasks, Q&A systems, educational tools. **MT-Bench**: 80 multi-turn conversation questions across 8 categories, scored 1-10 by GPT-4. Measures instruction following, conversation ability, and helpfulness. Good for: chatbots, assistants, customer support. **Decision framework**: (1) **Match benchmark to use case**: Building a conversational assistant? MT-Bench is more relevant — pick Model B. Building a knowledge retrieval system? MMLU is more relevant — pick Model A. (2) **Neither benchmark is sufficient**: Create a custom evaluation on 50-100 examples from YOUR actual use case. Have 3 human evaluators rate responses blind. This trumps any standard benchmark. (3) **Check for contamination**: If Model A's MMLU is unusually high relative to its size, it may have been trained on MMLU test data (common problem). Verify with held-out benchmarks like GPQA or LiveBench. (4) **Consider other benchmarks**: HumanEval (coding), IFEval (instruction following), TruthfulQA (hallucination), BBH (hard reasoning). A model's profile across 5+ benchmarks gives a reliable picture. **Bottom line**: For most real-world applications (chatbots, agents), MT-Bench and human evaluation predict production quality better than MMLU.

---

**Q25: You're using Mixtral 8x7B (MoE). During profiling, you notice GPU memory usage is 90GB even though only 2 of 8 experts are active per token. Explain why.**

**Answer:** **MoE memory reality**: Even though only 2 experts are active per token during inference, ALL 8 experts must be loaded in GPU memory. Why: (1) **Dynamic routing**: The router decides which 2 experts to activate for each token at runtime. Different tokens route to different experts. In a batch of tokens, all 8 experts will likely be activated by at least one token. (2) **Memory breakdown**: Mixtral 8x7B has: 32 layers × 8 experts × (3 matrices per expert: gate, up, down) = 768 expert weight matrices, plus shared attention layers. Total params ≈ 46.7B (not 8×7B = 56B because attention is shared). In BF16: 46.7B × 2 bytes ≈ 93GB. (3) **Compute savings, not memory savings**: MoE saves FLOPs — each token only uses 2/8 experts ≈ 12.8B active parameters per token (comparable to a 13B dense model in compute). But memory holds all 46.7B parameters. (4) **Solutions for memory**: (a) **Quantization**: AWQ 4-bit reduces to ~24GB — fits on a single A100. (b) **Expert offloading**: Keep inactive experts in CPU RAM, load to GPU on demand. Adds latency per token (PCIe bandwidth bottleneck) but reduces GPU memory to ~20GB. Works for low-throughput scenarios. (c) **Tensor parallelism**: Split across 2 GPUs (45GB each). (d) **Expert parallelism**: Assign different experts to different GPUs — each GPU holds 2-4 experts. Requires high-bandwidth interconnect (NVLink) for routing. **Key insight**: MoE = dense model memory cost, but sparse compute cost. It's a "quality per FLOP" optimization, not a memory optimization.

---

**Q26: You're deploying a multilingual chatbot using Qwen2.5 7B. Users in Japan report significantly worse quality compared to English users. The model's published Japanese benchmark scores are good. What's happening?**

**Answer:** Possible causes: (1) **Tokenizer fertility**: Qwen2.5's tokenizer may encode Japanese text with higher fertility (more tokens per character) than English. Japanese uses 3 scripts (hiragana, katakana, kanji) and if the tokenizer wasn't well-balanced, a 4K-token response in English might only be a 2K-character response in Japanese — users get truncated or less detailed answers. Measure: compare tokens per character for both languages. (2) **Effective context reduction**: Higher fertility means the model's context window is effectively smaller for Japanese. A 32K context window might hold 30K English words but only 15K Japanese characters. Multi-turn conversations hit context limits faster. (3) **System prompt in English**: If your system prompt is in English, the model's behavior is anchored in English patterns. Translate the system prompt to Japanese for Japanese users. (4) **Cultural appropriateness**: Japanese communication has specific politeness levels (keigo). Generic responses may feel rude. The model may default to casual register. Fine-tune on Japanese customer service conversations with appropriate honorifics. (5) **RLHF bias**: If RLHF training used primarily English preference data, the model was optimized for English helpfulness patterns. Japanese users may have different expectations for response structure and directness. (6) **Benchmark vs real-world gap**: Benchmarks test knowledge and reasoning in controlled settings. Real-world Japanese queries involve cultural context, implicit communication, and domain-specific terms that benchmarks don't capture. **Fix**: Collect 500 Japanese user conversations, have native speakers rate quality, identify specific failure patterns, then fine-tune with Japanese preference data using DPO.

---

**Q27: You trained a BERT model for sentiment analysis. It achieves 92% accuracy on your test set. But when deployed, users find it classifies "This product is not bad at all" as negative. Diagnose the failure.**

**Answer:** This is a **negation handling** failure — a well-known weakness of bag-of-attention models. **Why it happens**: (1) BERT processes all tokens bidirectionally, but its attention mechanism doesn't explicitly model compositional negation. The tokens "not", "bad" are both present, and the model's attention may weight "bad" heavily while underweighting the negation structure. (2) **Training data bias**: Sentiment datasets are dominated by straightforward examples ("great product", "terrible quality"). Double negations ("not bad"), litotes ("not unpleasant"), and sarcasm are underrepresented. The model learns surface-level word-sentiment associations. (3) **92% accuracy is misleading**: The test set likely has the same distribution as training — mostly straightforward sentiments. The 8% errors probably include many negation cases, but they're drowned out by easy examples. **Fixes**: (1) **Adversarial augmentation**: Create negated versions of training examples: "This is great" → "This is not great." Include double negations: "not bad", "not unhappy." Add these to the training set with correct labels. (2) **Challenge test sets**: Evaluate specifically on negation benchmarks (e.g., SST-2 negation subset, CheckList). Report accuracy separately on negation examples. (3) **DeBERTa-v3**: Its disentangled attention separates position and content information, which empirically handles negation better than BERT (1-3% improvement on negation subsets). (4) **Longer context fine-tuning**: Include examples with complex linguistic structures — conditionals, rhetorical questions, sarcasm. (5) **Ensemble with rule-based**: Detect negation patterns with simple rules (spaCy dependency parsing), flag for special handling.

---

**Q28: You're building a real-time video understanding system. Processing each frame with a VLM takes 500ms. At 30fps, you need to process 30 frames/second. How do you architect this?**

**Answer:** You can't process every frame — that would need 15 seconds of compute per second of video. Architecture: (1) **Keyframe sampling**: Don't process every frame. Options: (a) Fixed interval: process every 30th frame (1 fps). (b) Scene change detection: use pixel difference or perceptual hashing to detect scene changes, process only those frames. (c) Motion-based: use optical flow to identify high-motion segments requiring more attention. Typically reduces to 1-3 fps for analysis. (2) **Lightweight feature extraction on all frames**: Use a small CNN (MobileNet, 5ms per frame) for continuous feature extraction. Only invoke the VLM when the CNN detects something interesting (new object, scene change, anomaly). (3) **Asynchronous pipeline**: Separate video ingestion from analysis. Use a producer-consumer queue: video capture → frame buffer → analysis workers. Workers process frames in parallel on multiple GPUs. (4) **Temporal context aggregation**: Instead of analyzing individual frames, batch 10 consecutive frames as a video clip. Models like Video-LLaVA or LLaVA-NeXT-Video can process video clips directly, providing temporal understanding. (5) **Model optimization**: (a) Quantize the VLM to INT4 (TensorRT) — reduce 500ms to ~150ms. (b) Use a smaller VLM (Phi-3.5-vision, ~100ms per frame). (c) Flash attention + KV cache optimization. (6) **Hybrid architecture**: Real-time: lightweight object detection (YOLO, 5ms) for immediate alerts. Near-real-time: VLM analysis on keyframes (500ms) for detailed understanding. Batch: full video summarization with temporal models for reports. (7) **Edge deployment**: If on-device, use Apple Vision framework or NVIDIA Jetson with optimized models. Ship only interesting clips to cloud for VLM analysis.

---

**Q29: Your fine-tuned GPT-2 model generates fluent text but sometimes produces factually incorrect statements that sound confident. How is this different from "hallucination" in larger models, and what can you do?**

**Answer:** **Difference from large-model hallucination**: GPT-2 (124M-1.5B) has fundamentally less factual knowledge stored in its parameters. Large models (70B+) have memorized vast factual knowledge and hallucinate when they confabulate details. GPT-2 never learned most facts in the first place — it's generating plausible-sounding text based on statistical patterns, not retrieving stored knowledge. **Why it sounds confident**: The language modeling objective trains the model to produce high-probability next tokens. There's no mechanism for epistemic uncertainty — the model doesn't know what it doesn't know. It assigns similar probability to "Paris is the capital of France" and "Paris is the capital of Germany" because both are syntactically valid. **Solutions**: (1) **RAG (Retrieval Augmented Generation)**: Don't rely on parametric knowledge. Retrieve relevant documents, provide them as context, and have the model generate based on evidence. This is the primary solution for factual accuracy. (2) **Constrained generation**: For factual domains, use structured output formats (JSON with specific fields) and validate against a knowledge base. (3) **Calibration**: Train the model to express uncertainty. Fine-tune with examples that include hedging language when facts are uncertain. Add a confidence estimation head. (4) **Smaller models for specific tasks**: Instead of using GPT-2 for general knowledge, fine-tune it narrowly on verified domain data. Within that domain, it will be more accurate. (5) **Post-hoc verification**: Generate, then verify claims against a database or a larger model. Flag uncertain claims. (6) **User expectation management**: Document that the model is a writing assistant, not a knowledge base. Show source attributions when possible.

---

**Q30: You're asked to build a system that takes a user's natural language question about a research paper PDF and returns an answer with page citations. Design the architecture using components from this week's learning.**

**Answer:** End-to-end architecture: **Stage 1 — Document Processing**: (1) Parse PDF with pymupdf or pdfplumber — extract text, tables, and images per page. Track page numbers. (2) For scanned PDFs: OCR with Tesseract or Azure Document Intelligence. (3) For figures/charts: extract images, generate captions using a VLM (GPT-4o-mini vision or LLaVA). Store captions as text with page references. (4) Chunk text into ~500-token chunks with 50-token overlap, preserving page number metadata. **Stage 2 — Embedding & Indexing**: (1) Embed chunks with a bi-encoder (bge-large-en-v1.5 or text-embedding-3-small). (2) Store in a vector database (FAISS for local, Pinecone/Weaviate for production) with metadata: {page_number, chunk_text, source_type: "text"|"table"|"figure_caption"}. (3) Also create a BM25 index for keyword search (hybrid retrieval). **Stage 3 — Query Processing**: (1) Encode user question with the same bi-encoder. (2) Hybrid retrieval: combine dense similarity (top-20) and BM25 (top-20), deduplicate, rerank with a cross-encoder (bge-reranker-v2) to get top-5 chunks. (3) Each retrieved chunk carries its page number. **Stage 4 — Answer Generation**: (1) Construct prompt: "Based on the following excerpts from the paper, answer the question. Cite page numbers. If the information is not in the excerpts, say so.\n\nExcerpts:\n[Page 3]: {chunk1}\n[Page 7]: {chunk2}\n...\n\nQuestion: {user_question}". (2) Generate with GPT-4o-mini or a fine-tuned LLaMA 3.1 8B. (3) Post-process: extract page citations from the response, verify they match retrieved chunk pages. **Stage 5 — Verification**: Cross-check cited page numbers against the retrieved chunks. If the model cites a page not in the retrieved set, flag as potential hallucination. **Tech stack**: LangChain or LlamaIndex for orchestration, Gradio/Streamlit for UI, FastAPI for backend.

## Review questions

**1. Why can masking after softmax change a prediction?**

Future logits still enter the denominator. Mask them before normalization or renormalize the allowed weights.

**2. What if no keys remain?**

Softmax has no valid distribution on an empty set. Skip the padded query or explicitly define a zero output.

**3. Which tensors can generation reuse?**

Earlier keys and values stay fixed under causal attention with unchanged positions and weights. The new query reads those cached tensors.
