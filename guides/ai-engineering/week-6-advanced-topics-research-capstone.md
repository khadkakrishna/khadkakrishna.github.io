# Week 6 — Advanced Topics, Cutting-Edge Research & Capstone

> **Goal:** Explore reasoning models, alternative architectures (MoE, SSMs), distributed training, stay current with research, and build a comprehensive capstone project.
>
> **Daily structure:** 8 hours split across reading, hands-on coding, building, and reflection.

---

## Day 35 — Reasoning Models & Test-Time Compute

### Hour-by-Hour Schedule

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

### Topics Covered
- Test-time compute scaling: more inference compute → better outputs
- o1/o3/o4-mini: internal CoT, RLVR training, reasoning_effort
- DeepSeek-R1: GRPO, cold-start, distillation pipeline
- QwQ-32B: open reasoning model
- Reasoning failure modes: overthinking, unfaithful reasoning
- When reasoning models win: multi-step math, complex planning, code debugging
- Cost analysis: reasoning tokens cost 10-100× more
- Hybrid architecture: reasoning model for planning, fast model for execution
- Process Reward Models (PRM): step-level reward signals
- Best-of-N sampling + verifier

### Resources
- [DeepSeek-R1 Paper](https://arxiv.org/abs/2501.12948) — RL for reasoning
- [Scaling LLM Test-Time Compute — DeepMind](https://arxiv.org/abs/2408.03314) — Test-time scaling
- [Process Reward Models Paper](https://arxiv.org/abs/2305.20050) — Step-level rewards
- [OpenAI o1 System Card](https://openai.com/index/openai-o1-system-card/) — Safety analysis
- [QwQ Technical Report](https://arxiv.org/abs/2504.00043) — Open reasoning model
- [Let's Verify Step by Step — OpenAI](https://arxiv.org/abs/2305.20050) — PRM training
- [Reasoning Models Survey](https://arxiv.org/abs/2407.01502) — Comprehensive overview

### Checkpoint ✅
- [ ] Benchmarked o3-mini, DeepSeek-R1, GPT-4o on MATH + HumanEval
- [ ] Plotted cost/accuracy Pareto curve across models
- [ ] Built hybrid agent with reasoning + fast model
- [ ] Can explain GRPO and when reasoning models justify their cost

---

## Day 36 — MoE, State Space Models & Alternative Architectures

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | MoE fundamentals: gating network, top-k routing, expert capacity, token dropping; Switch Transformer: single expert per token |
| **Hour 2** | 📖 Core Reading | Mamba paper: selective SSM (input-dependent B, C, Δ), hardware-aware parallel scan, linear complexity; Mamba-2: state space duality with attention |
| **Hour 3** | 💻 Hands-on Coding | Analyse MoE routing: load Mixtral-8x7B config, study expert routing statistics; visualise which experts activate for different input domains |
| **Hour 4** | 💻 Hands-on Coding | Study SSM theory: implement simplified S4 state equation `x'(t) = Ax(t) + Bu(t); y(t) = Cx(t) + Du(t)`; discretise with bilinear method |
| **Hour 5** | 💻 Hands-on Lab | Run Mamba-2 model: install mamba-ssm, generate text, measure perplexity on long documents (4K, 8K, 16K, 32K tokens); compare throughput vs same-size Transformer |
| **Hour 6** | 🔨 Build Project | Long-context benchmark: compare Mamba-2 vs Transformer on needle-in-a-haystack test at different context lengths; plot accuracy vs length |
| **Hour 7** | 🔨 Build Project | Analyse architecture trade-offs: create comprehensive comparison table (attention vs SSM vs hybrid) covering training cost, inference cost, long-context, quality |
| **Hour 8** | 📝 Review & Notes | Create architecture taxonomy diagram; Anki cards for: MoE routing, expert capacity, SSM equations, Mamba selectivity, Jamba hybrid |

### Topics Covered
- MoE fundamentals: gating, top-k routing, expert capacity, load balancing
- Switch Transformer: single expert routing
- Mixtral 8x7B: 2-expert routing, shared attention
- DeepSeek-V3 MoE: 256 fine-grained experts, auxiliary loss-free balancing
- Expert specialisation and collapse
- SSM theory: continuous-time equations, HiPPO matrix, discretisation
- S4: structured state spaces, DPLR representation
- Mamba: selective SSM, hardware-aware scan, linear complexity
- Mamba-2: state space duality with attention
- Jamba: Transformer + Mamba hybrid
- When SSMs beat attention: very long sequences, streaming

### Resources
- [Switch Transformer Paper](https://arxiv.org/abs/2101.03961) — Single-expert MoE
- [Mixtral Paper](https://arxiv.org/abs/2401.04088) — Sparse MoE
- [Mamba Paper](https://arxiv.org/abs/2312.00752) — Selective SSM
- [Mamba-2 Paper](https://arxiv.org/abs/2405.21060) — SSM-attention duality
- [Jamba Paper](https://arxiv.org/abs/2403.19887) — Hybrid architecture
- [The Annotated S4](https://srush.github.io/annotated-s4/) — S4 code walkthrough
- [Albert Gu — Mamba Talk (YouTube)](https://www.youtube.com/results?search_query=albert+gu+mamba+talk) — Author presentation

### Checkpoint ✅
- [ ] Analysed MoE routing patterns in Mixtral
- [ ] Implemented simplified SSM equations
- [ ] Benchmarked Mamba-2 vs Transformer on long-context tasks
- [ ] Can explain when SSMs beat attention and vice versa

---

## Day 37 — Distributed Training, Long Context & Pretraining at Scale

### Hour-by-Hour Schedule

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

### Topics Covered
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

### Resources
- [YaRN Paper](https://arxiv.org/abs/2309.00071) — Long context extension
- [RingAttention Paper](https://arxiv.org/abs/2310.01889) — Distributed attention
- [DeepSpeed ZeRO Paper](https://arxiv.org/abs/1910.02054) — Memory optimisation
- [Megatron-LM Paper](https://arxiv.org/abs/1909.08053) — Tensor parallelism
- [Flash Attention 2 Paper](https://arxiv.org/abs/2307.08691) — Efficient attention
- [HuggingFace Accelerate Docs](https://huggingface.co/docs/accelerate/) — Distributed training
- [PyTorch FSDP Tutorial](https://pytorch.org/tutorials/intermediate/FSDP_tutorial.html) — Official guide

### Checkpoint ✅
- [ ] Set up FSDP training and profiled memory savings vs DDP
- [ ] Implemented gradient checkpointing with optimal interval
- [ ] Tested YaRN RoPE scaling for long-context extension
- [ ] Integrated Flash Attention 2 and measured throughput improvement

---

## Day 38 — Research Workflow, Staying Current & Community

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Read "How to Read a Paper" (Keshav); practice 3-pass method on a recent NeurIPS/ICML paper: abstract → figures/results → full read |
| **Hour 2** | 📖 Core Reading | Survey key leaderboards: LMSYS Chatbot Arena (Elo ratings), Open LLM Leaderboard, LiveBench (live data); analyse current rankings and trends |
| **Hour 3** | 💻 Hands-on Coding | Set up ArXiv daily digest: configure email alerts for cs.AI, cs.CL, cs.LG; set up Semantic Scholar API alerts for key authors |
| **Hour 4** | 💻 Hands-on Coding | Set up Obsidian knowledge base: create templates for paper notes (problem, method, results, limitations, connections); import 5 papers from this course |
| **Hour 5** | 💻 Hands-on Lab | Create 20 Anki cards from Week 5-6 topics: focus on formulas, architecture diagrams, key comparisons; schedule daily review |
| **Hour 6** | 🔨 Build Project | Write first blog post draft: pick a topic from this course (e.g., "Building Self-RAG from Scratch" or "GRPO Explained"); outline + 1000 words |
| **Hour 7** | 🔨 Build Project | Explore community: join Hugging Face Discord, EleutherAI Discord, r/LocalLLaMA; identify 3 open-source projects to potentially contribute to |
| **Hour 8** | 📝 Review & Notes | Set up weekly research review ritual; create personal learning roadmap for next 3 months; document knowledge gaps and areas for deeper study |

### Topics Covered
- Reading ML papers efficiently: 3-pass method
- ArXiv workflow: categories, daily digest, tracking
- Paper tools: Connected Papers, Semantic Scholar, Elicit
- Key conferences: NeurIPS, ICML, ICLR, ACL, EMNLP, COLM
- Research blogs: Lilian Weng, Sebastian Raschka, Karpathy
- Model leaderboards: LMSYS, Open LLM, LiveBench
- Community: HuggingFace Discord, EleutherAI, Reddit
- Knowledge management: Zettelkasten with Obsidian, Anki
- Building in public: blogging, sharing experiments

### Resources
- [How to Read a Paper — Keshav](https://web.stanford.edu/class/ee384m/Handouts/HowtoReadPaper.pdf) — Paper reading method
- [Papers With Code](https://paperswithcode.com/) — Papers + implementations
- [Arxiv Sanity Preserver](https://arxiv-sanity-lite.com/) — Curated papers
- [Hugging Face Papers Feed](https://huggingface.co/papers) — Daily papers
- [Latent Space Podcast](https://www.latent.space/) — AI engineering podcast
- [Ahead of AI — Sebastian Raschka](https://magazine.sebastianraschka.com/) — Research newsletter
- [The Batch — DeepLearning.AI](https://www.deeplearning.ai/the-batch/) — Weekly AI news
- [Connected Papers](https://www.connectedpapers.com/) — Citation graph explorer
- [Obsidian](https://obsidian.md/) — Knowledge management

### Checkpoint ✅
- [ ] Set up ArXiv daily digest and Semantic Scholar alerts
- [ ] Created Obsidian knowledge base with paper note templates
- [ ] Created 20 Anki cards and started review schedule
- [ ] Wrote first blog post draft on a course topic

---

## Day 39 — Capstone: Design

### Hour-by-Hour Schedule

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

### Capstone Options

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

### Deliverables
- [ ] System architecture diagram with data flow
- [ ] LangGraph state schema and graph structure diagram
- [ ] All Pydantic data models defined
- [ ] All tool JSON schemas written
- [ ] Evaluation plan with metrics, dataset, and success criteria
- [ ] Skeleton code structure (empty functions with type hints)
- [ ] Architecture Decision Record (ADR)

### Resources
- [C4 Model — Architecture Diagramming](https://c4model.com/) — System design visualisation
- [ADR Templates](https://adr.github.io/) — Decision record format
- [Pydantic Docs](https://docs.pydantic.dev/) — Data model library
- [12-Factor App](https://12factor.net/) — Production app principles

### Checkpoint ✅
- [ ] Selected capstone project and defined scope
- [ ] Created complete architecture diagram
- [ ] Defined all data models and tool schemas
- [ ] Created evaluation plan with 20+ test cases

---

## Day 40 — Capstone: Build & Deploy

### Hour-by-Hour Schedule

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

### Implementation Checklist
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

### Resources
- [LangGraph Templates](https://github.com/langchain-ai/langgraph-example) — Starter projects
- [OpenAI Agents SDK Examples](https://github.com/openai/openai-agents-python/tree/main/examples) — Agent examples
- [E2B Code Interpreter Docs](https://e2b.dev/docs) — Sandboxed execution
- [Langfuse Self-Hosted](https://langfuse.com/docs/deployment/self-host) — Self-host observability
- [Modal — Serverless GPU](https://modal.com/) — GPU deployment
- [Hugging Face Spaces](https://huggingface.co/spaces) — Free hosting
- [Docker Compose Docs](https://docs.docker.com/compose/) — Multi-container setup

### Checkpoint ✅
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
| 35 | Reasoning Models | Test-time compute scaling is powerful but expensive; hybrid architectures (reasoning planner + fast executor) optimise cost |
| 36 | Alternative Architectures | MoE gives better quality per FLOP; SSMs (Mamba) have linear complexity but attention still wins for most NLP tasks |
| 37 | Distributed Training | FSDP (ZeRO-3) enables training models that don't fit on one GPU; Flash Attention is essential for efficient training |
| 38 | Research Workflow | 3-pass paper reading + Obsidian + Anki = sustainable knowledge accumulation; community engagement accelerates learning |
| 39 | Capstone Design | Architecture-first design prevents rework; evaluation plan before implementation ensures measurable outcomes |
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
- [Papers With Code](https://paperswithcode.com/) — Weekly
- [Latent Space Podcast](https://www.latent.space/) — Weekly
- [Ahead of AI Newsletter](https://magazine.sebastianraschka.com/) — Monthly
- [LMSYS Chatbot Arena](https://lmsys.org/blog/2023-05-25-leaderboard/) — Track model rankings

---

## Week 6 — Scenario-Based Interview Questions (30)

### Reasoning Models & Advanced Architectures (Q1–Q10)

**Q1: Your company wants to use OpenAI's o1/o3 reasoning model for a production application. It's 10× more expensive and 5× slower than GPT-4o. When does the cost/latency trade-off make sense?**

**Answer:** **When reasoning models are worth it**: (1) **High-value, low-volume tasks**: Legal contract analysis ($500/contract value vs $0.50 extra model cost), medical diagnosis support, complex financial modeling. The cost of a wrong answer far exceeds the model cost. (2) **Multi-step reasoning tasks**: Mathematical proofs, multi-hop research questions, complex code generation with algorithmic reasoning. o1/o3 achieves 83% on AIME math competition vs GPT-4o's ~13%. For tasks where accuracy is binary (right/wrong, not degrees of quality), the reasoning model's accuracy advantage is decisive. (3) **Batch processing**: If results aren't needed in real-time, use o3-mini (faster, cheaper) with the Batch API (50% discount). A 5-second response time doesn't matter for overnight processing. **When NOT to use**: (1) **Simple tasks**: Classification, extraction, summarization — GPT-4o or GPT-4o-mini handles these equally well. Reasoning overhead is wasted. (2) **Latency-sensitive**: Real-time chatbots, autocomplete, interactive applications. 10+ second response times are unacceptable for interactive use. (3) **High-volume**: 1M requests/day at $0.06/request = $60K/day. Same with GPT-4o-mini = $1.5K/day. **Architecture**: Route by task complexity. Use a classifier: simple queries → GPT-4o-mini, medium → GPT-4o, complex reasoning → o3-mini. Only 5-10% of queries should hit the reasoning model. **Cost math**: If 10% of queries need o3-mini ($1.10/M input, $4.40/M output) and 90% use GPT-4o-mini ($0.15/$0.60), blended cost is ~80% cheaper than putting everything through o3.

---

**Q2: You're evaluating DeepSeek-R1 (open-source reasoning model) vs OpenAI o1. DeepSeek-R1 is free to self-host but requires significant GPU resources. Compare them for a coding assistant use case.**

**Answer:** **DeepSeek-R1**: Architecture: trained with pure RL (GRPO) on reasoning tasks. Available as distilled versions (1.5B, 7B, 14B, 32B, 70B from Qwen/LLaMA bases) and the full 671B MoE model. Performance: matches or exceeds o1-preview on math (AIME: 79.8%) and coding (Codeforces: 96.3 percentile for 671B). Open-weights (MIT license). **For a coding assistant**: (1) **DeepSeek-R1-Distill-32B**: Best balance for self-hosting. Runs on 2× A100 40GB (or 1× A100 80GB with quantization). Quality approaches o1-preview on coding tasks. Cost: fixed infrastructure (~$5K/month for cloud GPU) regardless of volume. Breaks even vs o1 API at ~50K requests/month. (2) **Reasoning trace exposure**: DeepSeek-R1 shows its full reasoning in `<think>` tags. This is valuable for debugging and for users who want to see the model's thought process. o1 hides reasoning tokens. (3) **Customization**: Can fine-tune R1 distilled models on your codebase patterns. Can't fine-tune o1. (4) **Latency**: Self-hosted R1-32B with vLLM: ~2-5s for coding tasks. o1 API: ~5-15s (variable). Self-hosted can be faster. (5) **Quality comparison**: For production coding assistant: o1 is more reliable on diverse tasks. R1 excels on competitive programming but may struggle on enterprise code patterns it wasn't trained on. (6) **Recommendation**: Start with o1 API for quality validation. Once you confirm reasoning models improve your use case, evaluate R1 self-hosted for cost reduction. Use R1 distilled models for cost-sensitive, high-volume scenarios.

---

**Q3: A researcher proposes using Chain-of-Thought (CoT) prompting as an alternative to reasoning models like o1. "Why pay 10× more when CoT does the same thing?" Explain the difference.**

**Answer:** **Fundamental difference**: CoT prompting adds "Let's think step by step" to a standard model. Reasoning models (o1, R1) are trained with RL specifically to reason — their reasoning is internalized, not prompted. (1) **Training vs prompting**: CoT with GPT-4o: the model generates reasoning text because you asked it to. It's still using the same weights trained for next-token prediction. The reasoning is a "performance" — it patterns matches what step-by-step reasoning looks like. o1/R1: trained with RL where the reward signal is correctness of the final answer. The model learned that longer, more careful reasoning leads to correct answers. The reasoning is functional, not performative. (2) **Quality difference**: On AIME math: GPT-4o + CoT ≈ 13%. o1 ≈ 83%. o3 ≈ 96.7%. The gap is enormous for hard reasoning tasks. CoT helps on medium-difficulty problems but plateaus. Reasoning models scale — they can "think longer" for harder problems (more reasoning tokens = better accuracy). (3) **Compute-time scaling**: o1/o3 can allocate more inference-time compute to harder problems. The model generates more reasoning tokens when the problem is harder. CoT length is fixed by the prompt — the model doesn't adaptively reason longer for harder problems. (4) **Self-correction**: Reasoning models can backtrack within their reasoning: "Wait, that's wrong. Let me reconsider..." GPT-4o with CoT rarely self-corrects — it commits to its first reasoning path. (5) **When CoT is sufficient**: Simple reasoning (2-3 steps), classification with justification, well-defined domains where the model has strong pretraining knowledge. For these, CoT closes 80% of the gap at 10% of the cost. (6) **Cost-effective approach**: Use CoT with GPT-4o for most tasks. Reserve reasoning models for tasks where CoT demonstrably fails (verified on your evaluation set).

---

**Q4: You're designing a Mixture-of-Experts (MoE) model. How do you decide the number of experts, experts per token, and routing strategy?**

**Answer:** **Design decisions**: (1) **Number of experts**: More experts = more total parameters = more knowledge capacity, but only active parameters determine compute cost. DeepSeek-V3: 256 experts (fine-grained). Mixtral: 8 experts. Trade-off: more experts give finer specialization but require more memory (all experts loaded). Rule of thumb: start with 8-16 for models <100B total params, 64-256 for larger models. (2) **Experts per token (top-k)**: Mixtral: top-2 of 8. DeepSeek-V3: top-8 of 256. Higher k = more compute per token but better quality. Lower k = faster but may miss relevant expert knowledge. Top-2 is the most common choice — good balance. Top-1 is too sparse (expert collapse risk). (3) **Routing strategy**: (a) **Token-choice routing**: Each token picks its top-k experts. Simple but causes load imbalance — popular experts get overloaded. (b) **Expert-choice routing**: Each expert picks its top-k tokens. Guarantees load balance but some tokens may not be selected by any expert. (c) **DeepSeek's auxiliary loss-free balancing**: Uses a bias term added to router logits. The bias is updated to balance load without affecting the training loss. Avoids the quality degradation of auxiliary loss-based balancing. (4) **Load balancing**: Without balancing, 1-2 experts receive most tokens (expert collapse). All other experts are wasted. Solutions: auxiliary balance loss (adds a penalty for imbalanced routing), expert capacity factor (limits tokens per expert, drops excess). (5) **Shared experts**: DeepSeek-V3 has 1 shared expert (always active) + 255 routed experts (top-8 selected). The shared expert handles common patterns, freeing routed experts for specialization. (6) **Memory vs compute**: 256 experts × expert_params = total params in memory. But only top-8 active = compute of a much smaller model. MoE is "memory-rich, compute-efficient."

---

**Q5: Your team is excited about State Space Models (SSMs) like Mamba as a "replacement for Transformers." Should you switch your production system from a Transformer-based LLM to Mamba? Evaluate the trade-offs.**

**Answer:** **SSM/Mamba advantages**: (1) **Linear complexity**: Mamba processes sequences in O(n) time and memory vs Transformer's O(n²) for attention. For very long sequences (100K+ tokens), this is dramatically faster. (2) **No KV cache**: SSMs don't have key-value caches that grow with sequence length. Memory usage during generation is constant regardless of context length. This eliminates the KV cache bottleneck that limits Transformer throughput. (3) **Fast inference**: Constant-time per token generation (no attention over growing context). Throughput stays constant regardless of sequence position. **Transformer advantages**: (1) **In-context learning**: Transformers excel at learning from examples in the prompt (few-shot, RAG). The attention mechanism directly compares query tokens to context tokens. SSMs compress context into a fixed-size state — they can "forget" important details from early in the context. (2) **Retrieval tasks**: "Find the information from paragraph 3 that answers question X" requires looking back at specific positions. Attention does this naturally. SSMs must encode all relevant information into the state as they process — they can't "look back." (3) **Quality at scale**: The largest SSM models (~3B) don't match GPT-4o-class Transformers (~200B+). SSMs haven't been scaled to the same degree yet. (4) **Ecosystem**: All major LLMs (GPT-4o, Claude, LLaMA, Gemini) are Transformers. Tools, optimizations (Flash Attention, vLLM), and fine-tuning infrastructure are Transformer-oriented. **Hybrid approaches**: Jamba (AI21) combines Transformer layers with Mamba layers. Mamba layers handle long-range dependencies efficiently; Transformer layers handle retrieval and in-context learning. **Recommendation**: Don't switch. Transformers with long-context optimizations (Flash Attention, GQA, sliding window) handle most production needs. Watch SSMs for specialized use cases (very long documents, streaming data) and adopt when/if they reach Transformer quality at scale.

---

**Q6: Explain how GRPO (Group Relative Policy Optimization) works and why DeepSeek used it instead of PPO for training R1.**

**Answer:** **PPO's problem**: PPO (Proximal Policy Optimization) used in standard RLHF requires a critic/value model that estimates the expected reward for each state. This critic: (1) Is expensive — almost as large as the policy model (doubles GPU memory). (2) Is hard to train well — value estimation in language is noisy. (3) Creates training instability — bad value estimates lead to bad policy updates. **GRPO's solution**: Eliminate the critic entirely. Instead of estimating a baseline with a value model, use the group of sampled responses AS the baseline. Algorithm: (1) Given a prompt, sample G responses from the policy (e.g., G=64). (2) Score all G responses with the reward model. (3) Compute advantage for each response: `A_i = (r_i - mean(r)) / std(r)`. The advantage is relative to the group — no critic needed. (4) Update the policy to increase probability of high-advantage responses and decrease low-advantage ones. (5) Apply KL penalty against the reference model to prevent drift. **Why it works**: (1) The group mean serves as a natural baseline — responses better than average get positive advantage, worse get negative. (2) No value model to train = half the GPU memory, simpler training loop. (3) Variance reduction through group statistics is surprisingly effective. **DeepSeek's implementation**: Used GRPO with pure RL (no SFT initialization — cold-start). The model learned to reason through trial and error. Emergent behaviors: self-verification ("let me check"), self-correction ("wait, that's wrong"), and extended reasoning chains appeared naturally from the RL objective. **Trade-off**: GRPO needs more samples per prompt (64 responses) than PPO (1-2), increasing compute per training step. But removing the critic more than compensates.

---

**Q7: Your company runs inference on multiple model architectures (dense Transformer, MoE, and SSM). How do you design a unified serving infrastructure?**

**Answer:** **Unified serving architecture**: (1) **Abstraction layer**: Deploy a model gateway (LiteLLM, custom) that presents a uniform OpenAI-compatible API regardless of backend. Clients call `/v1/chat/completions` — they don't know or care about the model architecture. (2) **Architecture-specific backends**: (a) **Dense Transformers** (LLaMA, Mistral 7B): vLLM with PagedAttention. Standard KV cache management. (b) **MoE** (Mixtral, DeepSeek-V3): vLLM with expert parallelism. All experts loaded in memory. Consider expert offloading for memory-constrained setups. DeepSeek-V3 (671B) needs 8× H100 for BF16. (c) **SSM/Mamba**: Specialized serving — vLLM doesn't support Mamba natively. Use the model's native inference code or frameworks like TensorRT-LLM (which has Mamba support). Simpler memory management (no KV cache). (3) **Resource allocation**: Dense 7B: 1× A100 (16GB weights + KV cache). MoE 8×7B: 1-2× A100 (46.7B total weights, but lower compute). Mamba 3B: 1× A100 or even high-end consumer GPU. (4) **Routing**: Smart model selection based on task: long-context document processing → Mamba (efficient at length). General chat/reasoning → Dense Transformer. Knowledge-intensive → MoE (more capacity per FLOP). (5) **Monitoring**: Unified metrics across architectures: tokens/sec, latency, memory utilization. Architecture-specific metrics: KV cache usage (Transformer), expert load balance (MoE), state size (SSM). (6) **Containerization**: Each model in its own Docker container with architecture-specific dependencies. Kubernetes for orchestration, GPU scheduling, and auto-scaling.

---

**Q8: You're training a model and need to decide between standard fine-tuning, RLHF (PPO), DPO, and GRPO. Create a decision framework.**

**Answer:** **Decision framework**: (1) **SFT (Supervised Fine-Tuning)**: Use when: you have (instruction, desired_output) pairs. Goal: teach the model a new task, format, or domain. Requires: 1K-100K labeled examples. Result: model learns to produce outputs like your examples. Limitation: can only be as good as your data — doesn't discover novel solutions. Always start here. (2) **DPO (Direct Preference Optimization)**: Use when: you have preference pairs (chosen > rejected). Goal: align the model to prefer certain response styles, improve quality beyond SFT. Requires: 5K-50K preference pairs. Apply AFTER SFT. Simpler than PPO — no reward model or RL loop. Best for: style alignment, safety improvement, quality refinement. Limitation: offline algorithm — uses fixed preference data, can't explore. (3) **PPO (RLHF)**: Use when: you need online exploration — the model generates responses and gets feedback in real-time. Goal: optimize for a complex reward signal that's hard to capture in static data. Requires: trained reward model + significant compute (policy + value + reward models). Best for: complex, nuanced behaviors that emerge through exploration. Limitation: training instability, expensive (3-4 model copies), reward hacking risk. (4) **GRPO**: Use when: you want RL-like training without the complexity of PPO. Goal: same as PPO but without a critic model. Requires: reward model + ability to sample many responses per prompt. Best for: reasoning tasks where correctness is verifiable (math, code). Limitation: higher sample cost (needs G=32-64 samples per prompt). **Typical pipeline**: SFT (teach the task) → DPO (refine quality) → done for most applications. Add PPO/GRPO only for reasoning-heavy tasks where exploration discovers novel solutions.

---

**Q9: During distributed training of a 70B model across 8 GPUs, you notice GPU utilization is only 40%. The remaining 60% is communication overhead. How do you diagnose and fix this?**

**Answer:** **Diagnosis**: Low GPU utilization during distributed training means GPUs spend more time waiting for data transfer than computing. **Communication bottleneck analysis**: (1) **Tensor Parallelism (TP)**: Splits each layer across GPUs. Every forward/backward pass requires AllReduce across GPUs for each layer. With 80 layers: 160 AllReduce operations per step. If GPUs are connected via PCIe (32GB/s) instead of NVLink (900GB/s for H100), communication dominates. Diagnosis: check `nvidia-smi topo -m` — NVLink connections show "NV#", PCIe shows "PIX/PHB". (2) **Data Parallelism (DP) / FSDP**: Gradients are all-reduced after each step. With 70B parameters in FP32 gradients: 280GB of data communicated per step. At 32GB/s PCIe: 8.75 seconds per step just for communication. (3) **Pipeline Parallelism (PP)**: Bubbles — GPUs sit idle waiting for their pipeline stage. Bubble fraction = (p-1)/(p-1+m) where p=pipeline stages, m=micro-batches. With p=8, m=8: 47% bubble overhead. **Fixes**: (1) **NVLink/InfiniBand**: Ensure GPUs are connected via NVLink (intra-node) and InfiniBand (inter-node). 900GB/s NVLink vs 32GB/s PCIe = 28× improvement. (2) **Increase micro-batch size**: Larger batches amortize communication cost. If batch = 1: compute 5ms, communicate 10ms (33% util). If batch = 8: compute 40ms, communicate 10ms (80% util). (3) **Overlap communication with computation**: ZeRO Stage 3 overlaps gradient communication with backward pass of next layer. Flash Attention reduces per-layer compute time, making overlap harder — may need to tune bucket sizes. (4) **Mixed parallelism strategy**: Use TP within a node (NVLink is fast) and DP/PP across nodes (minimize inter-node communication). (5) **Gradient compression**: Use FP16 or even INT8 for gradient communication. 2-4× less data to transfer. (6) **Reduce TP degree**: TP=8 requires 8-way AllReduce per layer. TP=4 + DP=2 reduces per-layer communication. Find optimal TP/DP/PP combination for your hardware topology.

---

**Q10: Your 7B model trains well on 8 GPUs but fails when scaling to 64 GPUs (8 nodes). Training loss spikes and doesn't converge. What's happening?**

**Answer:** **Common multi-node training failures**: (1) **Learning rate scaling**: With 64 GPUs, effective batch size is 8× larger. Linear scaling rule: multiply LR by 8 (if going from 8 to 64 GPUs). But too-high LR causes loss spikes. Fix: use LR warmup — start at low LR, linearly increase over 1000-2000 steps to the target LR. This gives the model time to adjust to the large batch. (2) **Gradient synchronization errors**: If AllReduce operations fail silently or have numerical precision issues across nodes, gradients become inconsistent. Diagnosis: log gradient norms per GPU — they should be nearly identical. If they diverge, there's a communication issue. Fix: verify NCCL version compatibility across nodes, check InfiniBand health. (3) **Batch size too large**: Very large batches (>1M tokens) can cause optimization difficulties. The gradient estimate becomes too smooth — the model doesn't explore the loss landscape well. Fix: gradient accumulation — each GPU processes small micro-batches, accumulate gradients, AllReduce less frequently. (4) **Mixed precision instability**: BF16 training is more numerically stable than FP16, but at scale, loss scaling issues emerge. Check for NaN/Inf in gradients. Fix: use BF16 (not FP16), apply gradient clipping (max_norm=1.0), use loss scaling for FP16. (5) **Data loading bottleneck**: 64 GPUs need 64× the data throughput. If data loading can't keep up, some GPUs get stale or empty batches. Fix: pre-tokenized data in memory-mapped format (numpy mmap), distributed data sampler, multiple data loading workers per GPU. (6) **Network topology**: Ensure NCCL ring AllReduce uses optimal topology. On multi-node: hierarchical AllReduce (reduce within node via NVLink, then across nodes via InfiniBand). Set `NCCL_TREE_THRESHOLD=0` to force tree AllReduce for large messages.

---

### Research Workflow & Staying Current (Q11–Q16)

**Q11: A new paper claims a 50% improvement over the previous SOTA on a popular benchmark. You're deciding whether to adopt their method. What's your evaluation checklist?**

**Answer:** **Evaluation checklist**: (1) **Reproduce the baseline**: Does their reported baseline match the official published results? If their baseline is 10% lower than the published number, their "improvement" may just be a correctly-run baseline. Red flag: they reimplemented the baseline instead of using official code. (2) **Benchmark validity**: (a) Is the benchmark contaminated? If test data leaked into training data (common with MMLU, GSM8K), results are meaningless. Check if they tested for contamination. (b) Is the benchmark saturated? If SOTA is already 98%, a 50% error reduction (99%) may not generalize. (c) Do they test on multiple benchmarks? Single-benchmark improvements often don't transfer. (3) **Evaluation methodology**: (a) Do they report confidence intervals or multiple runs? A single run could be a lucky seed. (b) Is the evaluation setup identical (same splits, same metrics, same post-processing)? (c) Did they tune hyperparameters on the test set? (even indirect tuning through many submissions). (4) **Cost and complexity**: What's the compute cost? If the method requires 10× more compute for 50% quality improvement, is it practical? What's the implementation complexity? Can it be integrated into existing systems? (5) **Ablation studies**: Do they show which component causes the improvement? If they changed 5 things simultaneously, you don't know what works. (6) **Reproducibility**: Is the code released? Are the models available? Can you run their experiments yourself? If not, be skeptical. (7) **Independent verification**: Wait 2-4 weeks for the community to reproduce. Check Twitter/X, Papers With Code discussions, and independent blog posts. (8) **Practical impact**: Even if the improvement is real, does it matter for your use case? Run their method on YOUR data and measure improvement on YOUR metrics.

---

**Q12: You need to read and understand 5 research papers per week to stay current. How do you efficiently extract value from papers?**

**Answer:** **Efficient paper reading system**: (1) **Triage (2 min per paper)**: Read title + abstract + figures. Ask: is this relevant to my work? Does it introduce a genuinely new idea or is it incremental? Score 1-5 on relevance. Only deep-read 4-5 scored papers. Use Hugging Face Daily Papers or Semantic Scholar alerts for discovery. (2) **Three-pass reading**: Pass 1 (10 min): Introduction + conclusion + figure/table captions. Understand: what problem, what solution, what results. Pass 2 (20 min): Method section + key experiments. Understand: how does it work, is the evaluation convincing? Pass 3 (30 min, only for important papers): Implementation details, proofs, ablations. For reproduction. (3) **Note-taking template**: For each paper: ```Problem: [one sentence]. Key insight: [one sentence]. Method: [3-5 bullet points]. Results: [key numbers vs baselines]. Limitations: [what they don't address]. Relevance to me: [how I could use this].``` Store in Obsidian/Notion with tags. (4) **Paper discussion group**: Weekly 30-min meeting where each person presents one paper in 5 minutes. Forces you to distill the key insight. Exposes you to papers outside your area. (5) **Implementation learning**: For the most impactful paper each week, implement the key algorithm or run their code. Reading gives 30% understanding, implementing gives 80%. (6) **Connect papers**: Maintain a knowledge graph of papers. Link related work: "Paper A's method is an improvement on Paper B, which was inspired by Paper C." This builds conceptual understanding, not just factoid knowledge. (7) **Tools**: Semantic Scholar for search + alerts, Connected Papers for citation graphs, ChatGPT/Claude for explaining dense math sections, Zotero for reference management.

---

**Q13: You want to contribute to open-source AI research but have limited compute (one A100 GPU). What research directions are feasible?**

**Answer:** **Feasible research with 1× A100**: (1) **Fine-tuning and alignment**: QLoRA fine-tuning of 7B-70B models is entirely feasible. Research directions: new fine-tuning techniques, data mixture optimization, alignment methods (DPO variants), training on specialized domains. (2) **Evaluation and benchmarking**: Create new benchmarks for underserved areas (multilingual, domain-specific, safety). Run existing models on your benchmark. This requires only inference, which is cheap. High-impact: benchmarks like MMLU, MT-Bench, and GAIA became widely cited. (3) **Inference optimization**: Quantization research (new quantization methods, quality analysis), speculative decoding improvements, KV cache compression. Test on models that fit on 1 GPU. (4) **Prompting and reasoning**: New prompting techniques, chain-of-thought analysis, in-context learning studies. Requires only API calls or inference on small models. (5) **Data-centric research**: Data quality analysis, training data curation techniques, synthetic data generation and filtering. The Phi series showed data quality beats model size — this is a rich area. (6) **Small model research**: Push the quality frontier for 1B-3B models. Models that run on phones/edge devices are commercially important. Fine-tune SmolLM, Phi-3.5-mini, or Qwen2.5-1.5B on specific tasks. (7) **Agent architecture**: Design and evaluate agent architectures (memory systems, tool use patterns, planning algorithms). Inference-only research using API-based models. (8) **Reproduction studies**: Reproduce and validate claims from high-profile papers. Extremely valuable for the community and teaches you deeply. (9) **Distillation**: Distill capabilities from large models (GPT-4o, R1) into smaller models. Requires generating training data from the teacher (API cost) and training the student (fits on 1 GPU).

---

**Q14: You read about a promising technique in a paper and want to test if it works for your production system. Design an experiment pipeline.**

**Answer:** **Experiment pipeline**: (1) **Hypothesis**: State clearly what you expect: "Technique X will improve metric Y by Z% on our task." Example: "Replacing our RAG retriever with ColBERT will improve NDCG@10 by 15% on our legal search benchmark." (2) **Baseline**: Run the current production system on your evaluation set. Record all metrics: quality (accuracy, F1, NDCG), latency, cost, throughput. This is your baseline. Document: model version, prompt version, data version. (3) **Minimal implementation**: Implement the technique with minimal changes. Don't refactor, don't optimize — just make it work. If it requires significant engineering, implement a simplified version first to validate the concept. (4) **Controlled evaluation**: Same evaluation set, same metrics, same judging criteria. Only one variable changes (the technique). If you change the technique AND the model AND the prompt, you can't attribute improvement. (5) **Statistical significance**: Run experiments multiple times (for non-deterministic models). Report mean ± std. For A/B comparisons, use paired t-test or bootstrap confidence intervals. Minimum: 100 test examples. Preferred: 500+. (6) **Ablations**: If the technique has multiple components, test each independently. Understand which part drives the improvement. (7) **Cost-benefit analysis**: Improvement: +15% NDCG. Cost: +200ms latency, +30% compute cost. Is this trade-off acceptable? Present to stakeholders with data. (8) **Gradual rollout**: If results are positive: deploy to 5% of traffic (canary). Monitor production metrics for 1 week. If stable: 25% → 50% → 100%. (9) **Documentation**: Record everything: hypothesis, method, results, conclusions, code changes. Even negative results are valuable — prevent future teams from repeating failed experiments.

---

**Q15: Your manager asks you to "build something with the latest AI model" (vague request). How do you turn this into a concrete, valuable project?**

**Answer:** **Framework for turning vague requests into valuable projects**: (1) **Identify business pain points**: Don't start with the technology — start with problems. Interview 3-5 team members/stakeholders: "What takes the most time in your daily work? What repetitive tasks frustrate you? Where do errors happen most?" Look for: manual data processing, repetitive writing, information retrieval, decision-making with insufficient data. (2) **Match problems to AI capabilities**: Map identified problems to what current AI models do well: (a) Text generation: report writing, email drafting, documentation. (b) Information extraction: parsing documents, categorizing tickets, extracting data from PDFs. (c) Search/retrieval: internal knowledge base Q&A, code search, document discovery. (d) Reasoning: data analysis, troubleshooting, decision support. (3) **Evaluate feasibility**: For each candidate project, score: (a) Business value (1-5): how much time/money saved? (b) Technical feasibility (1-5): can current models do this? (c) Data availability (1-5): do we have the data needed? (d) Risk (1-5): what happens if the AI is wrong? Pick the highest (value × feasibility × data) with acceptable risk. (4) **Build an MVP in 1 week**: Use existing APIs (OpenAI, Anthropic) — don't self-host for MVP. Build the simplest version: single prompt + API call + basic UI (Streamlit/Gradio). Demo to 3 users, collect feedback. (5) **Measure impact**: Track: time saved per task, error rate reduction, user satisfaction, cost. Present ROI to manager with specific numbers. (6) **Iterate**: Improve based on user feedback. Add features that users actually need, not what seems technically impressive.

---

**Q16: You need to present your AI project to non-technical executives. How do you communicate the value, limitations, and risks effectively?**

**Answer:** **Communication framework**: (1) **Lead with business impact**: "This system reduces document review time from 4 hours to 15 minutes per case, saving $200K annually." Don't lead with "We implemented RAG with hybrid retrieval and cross-encoder reranking." Executives care about: revenue impact, cost savings, risk reduction, competitive advantage. (2) **Demo over description**: Show the system working on a real example. Let them try it. Seeing is believing. Prepare 3 demo scenarios: one easy (wow factor), one medium (realistic), one edge case (to show you've thought about limitations). (3) **Honest limitations**: "The system is correct 92% of the time. For the remaining 8%, it gracefully escalates to a human reviewer." Frame limitations as managed risks, not showstoppers. Show you have monitoring and fallback mechanisms. (4) **Risk framing**: Don't say "The model hallucinates." Say "Like any AI system, it can occasionally generate incorrect information. We've implemented three verification layers to catch errors before they reach customers, and we monitor quality continuously." (5) **Cost transparency**: Total cost: infrastructure ($X/month) + API calls ($Y/month) + maintenance (Z hours/week). ROI: savings ($A/month) / cost ($B/month) = payback period. Compare to alternatives: hiring more staff, manual process, competitor solutions. (6) **Roadmap**: Phase 1 (now): MVP with human oversight. Phase 2 (3 months): Expanded scope, reduced human review for simple cases. Phase 3 (6 months): Full automation for standard cases, human-in-the-loop for complex ones. (7) **Avoid**: Technical jargon (transformers, embeddings, fine-tuning), overpromising ("AI will replace X"), and fear-based framing ("if we don't do this, competitors will").

---

### Capstone & System Design (Q17–Q24)

**Q17: Design an end-to-end AI-powered customer support system that handles 10,000 queries/day. Walk through the architecture from user message to response.**

**Answer:** **Architecture**: (1) **Ingestion layer**: User message arrives via API (REST/WebSocket). API gateway (Kong/AWS ALB): rate limiting (100 req/min per user), authentication (JWT), request validation. (2) **Intent classification**: Lightweight classifier (fine-tuned DeBERTa or GPT-4o-mini) categorizes the query: FAQ (40%), account inquiry (25%), technical issue (20%), complaint (10%), other (5%). Different intents route to different handling pipelines. (3) **FAQ pipeline** (40% of traffic): Semantic search against FAQ knowledge base (500 articles). If similarity > 0.85, return the FAQ answer directly (no LLM call). Sub-100ms response. Cost: ~$0/query. (4) **RAG pipeline** (45% of traffic): For account inquiries and technical issues. Retrieve context: customer profile from CRM, relevant knowledge base articles, recent interaction history. Generate response with GPT-4o-mini. Guardrails: PII filter on output, competitor mention filter, tone checker. (5) **Escalation pipeline** (15% of traffic): Complex complaints, angry customers (sentiment detection), queries the model can't answer (low confidence). Route to human agent with full context summary. (6) **Conversation management**: Redis for session state (TTL=2 hours). Conversation summary after 6 messages. Long-term memory (Qdrant) for cross-session user context. (7) **Observability**: Langfuse for LLM tracing, Prometheus/Grafana for infrastructure, PagerDuty for alerts. Metrics: resolution rate, average handling time, CSAT, cost per conversation. (8) **Cost estimate**: 10K queries/day. 40% FAQ (free) + 45% RAG (GPT-4o-mini, ~$0.002/query = $9/day) + 15% escalation (human cost). Total AI cost: ~$270/month. Infrastructure: $500/month. Total: ~$770/month for handling 7,000 queries/day automatically.

---

**Q18: Design a system that monitors your company's brand mentions across social media and generates a daily sentiment report. Include all components from data collection to report delivery.**

**Answer:** **System design**: (1) **Data collection**: (a) Twitter/X API (or third-party like Brandwatch): stream mentions of company name, product names, key executives. (b) Reddit API: monitor relevant subreddits. (c) News API (NewsAPI.org, Google News): track press mentions. (d) RSS feeds for industry blogs. Store raw data in a message queue (Kafka/Redis Streams) for processing. (2) **Processing pipeline**: (a) Deduplication: hash-based dedup for cross-platform reposts. (b) Language detection: filter to supported languages. (c) Relevance filter: classifier to remove false positives (mentions of common words that happen to match your brand). (3) **Sentiment analysis**: Two-stage: (a) Fine-tuned DeBERTa for fast classification (positive/negative/neutral) — handles 90% of mentions at 5ms each. (b) GPT-4o-mini for nuanced analysis on the remaining 10% (sarcasm, mixed sentiment, comparative). Output: `{text, source, sentiment, confidence, topics, urgency}`. (4) **Topic extraction**: Cluster mentions by topic using embedding similarity: product quality, customer service, pricing, competitor comparison. Use LLM to generate topic labels for each cluster. (5) **Alert system**: Real-time alerts for: (a) Sentiment spike (>2 std dev negative increase in 1 hour). (b) Viral mention (>1000 engagements). (c) Crisis keywords (lawsuit, recall, data breach). Alert via Slack/PagerDuty to PR team. (6) **Daily report generation**: LLM (GPT-4o) generates narrative report from structured data: "Today's sentiment: 72% positive (+3% from yesterday). Key themes: [topic1] drove positive sentiment. [topic2] concerns emerged. Recommended actions: [list]." Include charts (matplotlib/plotly). (7) **Delivery**: Email report at 9am. Slack summary with key metrics. Dashboard (Streamlit/Grafana) for real-time exploration. (8) **Cost**: APIs: ~$500/month. LLM processing (10K mentions/day): ~$50/month. Infrastructure: ~$200/month. Total: ~$750/month.

---

**Q19: You're building an AI coding assistant specifically for your company's internal codebase. It should understand your custom frameworks, internal APIs, and coding conventions. Design the system.**

**Answer:** **Architecture**: (1) **Code indexing**: (a) Parse entire codebase with tree-sitter: extract functions, classes, modules, imports, docstrings. (b) Embed code chunks with CodeBERT or StarCoder-based embeddings. Store in vector DB (Qdrant). (c) Build a symbol index: function_name → file, line, signature, docstring. (d) Index internal documentation (Confluence, READMEs) separately. Update indices nightly via CI/CD hook. (2) **Context engineering for completions**: When developer is editing, gather context: (a) Current file (full content). (b) Open editor tabs (relevant files). (c) Imported modules (function signatures from internal packages). (d) Semantic search: embed the current function/cursor context → retrieve 3 most similar functions from the codebase. (e) Internal API docs for referenced modules. Pack all into ~6000 tokens of context. (3) **Model selection**: Option A: GPT-4o API with RAG context (best quality, data leaves infra). Option B: Self-hosted DeepSeek-Coder-33B or CodeLlama-34B with QLoRA fine-tuning on internal code (data stays local). Fine-tune on: 50K (file_context → next_function) pairs from git history. (4) **IDE integration**: VS Code extension using the Language Server Protocol. Features: inline completion (fill-in-the-middle), chat (explain code, generate tests), command palette (refactor, add docstring). (5) **Coding conventions enforcement**: Include `.coding-standards.md` in every prompt. The model follows: naming conventions, error handling patterns, logging format, test structure. Validate output against linting rules (pre-configured ruff/eslint). (6) **Feedback loop**: Track: acceptance rate per suggestion, time saved (if measurable), user satisfaction survey monthly. Low-acceptance suggestions → analyze patterns → improve retrieval or fine-tuning data. (7) **Security**: Code doesn't leave the network (self-hosted model or enterprise API agreement). No training on your code by the provider. Access control: the assistant only sees repos the developer has access to.

---

**Q20: Design an automated document processing pipeline that takes insurance claim PDFs, extracts structured data, validates claims, and generates a summary for adjusters.**

**Answer:** **Pipeline architecture**: (1) **Document ingestion**: Upload endpoint (REST API) accepts PDFs. Store originals in S3 with metadata. Validate: file type, size (<50MB), not corrupted. (2) **Document classification**: First, classify the document type: claim form, medical report, police report, repair estimate, photo evidence. Use a fine-tuned document classifier (LayoutLMv3 or GPT-4o-mini with first-page text). Route to type-specific processing. (3) **Data extraction**: (a) OCR layer: Azure Document Intelligence or AWS Textract for scanned documents. Returns structured text with layout information. (b) Table extraction: Microsoft Table Transformer for extracting tabular data (medical bills, repair estimates). (c) Field extraction: GPT-4o with structured output (Pydantic schema): ```python class ClaimExtraction(BaseModel): claimant_name: str; policy_number: str; incident_date: date; incident_description: str; damage_type: str; claimed_amount: Decimal; injuries: list[str]; witnesses: list[str]```. (d) Multi-document fusion: When a claim has 5 PDFs, extract from each and merge into unified claim record. Resolve conflicts (date format differences, name variations). (4) **Validation**: (a) Policy lookup: verify policy_number exists and is active in the policy database. (b) Coverage check: is the damage_type covered under the policy? (c) Amount validation: is claimed_amount within policy limits? (d) Fraud signals: duplicate claims (same claimant, similar incident), inconsistent dates, known fraud patterns. Flag suspicious claims for manual review. (5) **Summary generation**: GPT-4o generates adjuster-friendly summary: incident overview, extracted data table, coverage assessment, red flags, recommended action. Include confidence scores for each extracted field. (6) **Human-in-the-loop**: Adjusters review AI-extracted data, correct errors (feedback loop for model improvement), approve or escalate. (7) **Metrics**: Extraction accuracy (F1 per field), processing time per claim, adjuster time saved, false positive rate for fraud detection.

---

**Q21: Design a real-time AI meeting assistant that joins video calls, transcribes, identifies action items, and sends follow-up emails.**

**Answer:** **System design**: (1) **Audio capture**: Join meeting via bot participant (Recall.ai or custom bot using meeting SDK). Capture audio stream in real-time. Support: Zoom, Google Meet, Teams via respective APIs/SDKs. Audio format: 16kHz mono PCM. (2) **Real-time transcription**: Stream audio chunks (30-second segments) to Whisper-large-v3 (self-hosted for privacy) or Deepgram/AssemblyAI API. Speaker diarization: identify who is speaking (pyannote.audio or API-based). Output: timestamped, speaker-labeled transcript segments. Latency: <5 seconds behind real-time. (3) **Live processing** (during meeting): (a) Topic tracking: every 5 minutes, summarize current discussion topics. Display in sidebar UI. (b) Key point extraction: identify decisions, questions, and important statements. (c) Action item detection: fine-tuned classifier or GPT-4o-mini prompt: "Identify action items from this transcript segment. An action item has: an owner, a task, and optionally a deadline." (4) **Post-meeting processing** (within 5 minutes of meeting end): (a) Full meeting summary: GPT-4o generates structured summary from full transcript: attendees, topics discussed, key decisions, open questions. (b) Action items: consolidated, deduplicated list with owners and deadlines. (c) Follow-up email draft: personalized per attendee — their action items highlighted. (5) **Email delivery**: Generate per-attendee email via GPT-4o-mini. Include: meeting summary, their specific action items, links to full transcript. Send via SendGrid/SES API. Require user confirmation before sending (human-in-the-loop). (6) **Storage**: Transcript, summary, and action items stored in database. Searchable: "What did we decide about X in last week's meeting?" RAG over meeting history. (7) **Privacy/compliance**: Announce "This meeting is being recorded and transcribed by AI" at start. Comply with recording consent laws (varies by jurisdiction). Encrypt transcripts at rest. Retention policy: auto-delete after 90 days unless pinned.

---

**Q22: Design an AI system that helps doctors by analyzing patient medical records and suggesting possible diagnoses. What unique challenges does the medical domain present?**

**Answer:** **Unique medical challenges**: (1) **Regulatory**: FDA may classify as a "Clinical Decision Support" system. If the system provides specific diagnoses that a doctor relies on without independent judgment, it may need FDA clearance (Class II medical device). Solution: frame as "informational tool" that suggests possibilities, not diagnoses. Display: "For informational purposes only. Clinical judgment required." (2) **Liability**: If the AI misses a diagnosis and the patient is harmed, who is liable? The doctor, the hospital, the AI vendor? Solution: clear disclaimers, audit trail of all AI suggestions vs doctor decisions, malpractice insurance that covers AI-assisted decisions. (3) **Accuracy requirements**: Medical errors can be fatal. A 95% accuracy rate means 1 in 20 patients gets wrong information. Need: very high sensitivity (don't miss conditions) even at cost of lower specificity (false positives OK — they just mean more tests). (4) **Architecture**: (a) Ingest patient records (EHR via HL7 FHIR API). (b) Extract: symptoms, lab results, medications, history. (c) RAG over medical knowledge bases (UpToDate, clinical guidelines, drug interactions). (d) Generate differential diagnosis list with supporting evidence. (e) Present to doctor with confidence levels and reasoning. (5) **Model selection**: Use a medical-specialized model: Med-PaLM 2, GPT-4 with medical system prompt, or fine-tuned LLaMA on medical texts. NEVER rely on a base model's medical knowledge — it's unreliable. Ground everything in retrieved clinical guidelines. (6) **HIPAA compliance**: Patient data must be protected. Encrypt at rest and in transit. No patient data sent to external APIs (self-host models or use BAA-covered APIs). Audit logging of all data access. Minimum necessary data principle. (7) **Evaluation**: Test on established medical benchmarks (MedQA, USMLE questions). But benchmark performance doesn't guarantee clinical utility. Prospective study: run alongside doctors for 3 months, measure: agreement rate, cases where AI caught something doctor missed, false alarm rate.

---

**Q23: You're designing an AI tutoring system for high school math. It should adapt to the student's level, provide hints instead of answers, and track progress. Design the architecture.**

**Answer:** **Architecture**: (1) **Student modeling**: Track per student: current topic, mastery level per topic (0-100%), common error patterns, learning pace, preferred explanation style. Store in PostgreSQL. Update after every interaction. (2) **Adaptive problem selection**: (a) Knowledge graph of math topics (algebra → linear equations → systems of equations → matrices). (b) Mastery-based progression: advance to next topic when mastery > 80%. (c) Spaced repetition: revisit mastered topics with decreasing frequency. (d) Difficulty calibration: if student gets 3 in a row correct, increase difficulty. 2 wrong in a row, decrease. (3) **Hint system (not answer-giving)**: LLM system prompt: "You are a Socratic math tutor. NEVER give the answer directly. Instead: Level 1 hint: Rephrase the problem to highlight the key concept. Level 2 hint: Suggest the first step. Level 3 hint: Walk through the method with a similar (not identical) problem. Only if the student is still stuck after 3 hints, show the solution step by step." Track hint level per problem. (4) **Solution verification**: Student submits their work (typed or handwritten via OCR). GPT-4o with vision analyzes their work step-by-step: identifies the exact step where they went wrong. "Your setup is correct, but in step 3 you added instead of subtracted. Here's why that changes the answer..." (5) **Progress dashboard**: For student: mastery per topic, streak, areas for improvement. For teacher/parent: class-level progress, students needing attention, common misconceptions. (6) **Safety**: Content filtering for a minor user audience. No storing unnecessary personal data. Parental consent for data collection. Age-appropriate language. (7) **Engagement**: Gamification: points for problems solved, streaks for daily practice. But avoid: time pressure (causes anxiety), ranking against peers (discourages struggling students). (8) **Model**: GPT-4o-mini for conversation (cost-effective for high-volume student interactions). GPT-4o for complex step-by-step solution analysis. Fine-tune on math tutoring conversations for better pedagogical behavior.

---

**Q24: Design a content moderation system that reviews user-generated content (text, images) for a social media platform with 1 million posts per day.**

**Answer:** **Architecture**: (1) **Intake pipeline**: Posts enter a Kafka queue. Each post has: text, images (0-5), metadata (user_id, timestamp, post_type). (2) **Tier 1 — Fast filters (all posts, <50ms)**: (a) Regex/keyword filter: block known slurs, spam URLs, phone numbers for scams. (b) Perceptual hashing (pHash): compare images against known CSAM/terrorist content databases (Microsoft PhotoDNA). O(1) lookup. (c) Spam classifier: lightweight ML model (logistic regression on TF-IDF) flags obvious spam. This catches 60% of violations instantly. (3) **Tier 2 — ML classifiers (remaining 40%, <500ms)**: (a) Text: fine-tuned DeBERTa multi-label classifier: hate speech, harassment, self-harm, violence, spam, adult content. Trained on platform-specific labeled data. (b) Images: CLIP-based classifier for: nudity, violence, gore, drugs. Fine-tuned on platform policy violations. (c) Combined: text + image context (meme understanding — image says one thing, text says another). Use a VLM (GPT-4o-mini vision) for multimodal posts flagged as borderline. (4) **Tier 3 — LLM review (borderline cases, 5% of posts)**: Posts where Tier 2 confidence is 40-70% get full LLM review. GPT-4o with platform policy in system prompt: "Does this post violate any of these policies: [list]? Consider context, intent, and cultural nuances. Explain your reasoning." (5) **Human review (1% of posts)**: Cases LLM can't decide, appeals from users, random sample for quality assurance. Human moderators with full context. Their decisions become training data for Tier 2 classifiers. (6) **Feedback loops**: False positive/negative reports from users. Weekly retraining of Tier 2 classifiers on new human-labeled data. A/B test policy changes on a subset of content. (7) **Scale**: 1M posts/day = ~12 posts/second. Tier 1: single CPU server handles this. Tier 2: 2-4 GPU servers for ML inference. Tier 3: 50K LLM calls/day × $0.002 = $100/day. Total cost: ~$5K/month infrastructure + $3K/month LLM API. (8) **Metrics**: Precision (% of removals that are actual violations), recall (% of violations caught), latency (time from post to decision), appeal overturn rate.

---

### Career & Interview Preparation (Q25–Q30)

**Q25: An interviewer asks: "How would you design an AI system from scratch?" Walk through your thought process and what questions you'd ask before designing.**

**Answer:** **Structured approach**: (1) **Clarify requirements** (ask the interviewer): (a) What problem does it solve? (Don't assume — "AI system" is vague). (b) Who are the users? (Internal team, customers, developers). (c) What are the inputs and outputs? (Text, images, structured data). (d) What's the scale? (100 users or 100M users). (e) What's the latency requirement? (Real-time or batch). (f) What's the accuracy requirement? (90% acceptable or 99.9% required). (g) What's the budget? (Startup vs enterprise). (h) Any compliance requirements? (HIPAA, GDPR, SOC2). (2) **High-level architecture**: Draw a simple diagram: User → API → Processing → Model → Response. Identify the key components. (3) **Model selection**: Based on the task: (a) Classification → fine-tuned encoder (DeBERTa). (b) Generation → LLM (GPT-4o or self-hosted). (c) Search → embeddings + vector DB. (d) Explain your reasoning: "I'd use X because of Y trade-off." (4) **Data pipeline**: Where does the data come from? How is it stored? How is it preprocessed? How do you handle data quality? (5) **Evaluation**: What metrics? How do you test? What's the baseline? How do you monitor in production? (6) **Production considerations**: Scaling, caching, fallbacks, monitoring, cost management. (7) **Iterate**: Start with the simplest version that could work. Identify the riskiest assumption. Test it first. **Meta-advice**: The interviewer cares about your thought PROCESS, not a perfect design. Ask clarifying questions, make trade-offs explicit, acknowledge what you don't know, and explain why you'd choose one approach over another.

---

**Q26: An interviewer asks: "Tell me about a time an ML model failed in production. What happened and how did you fix it?" How should you structure this answer?**

**Answer:** **STAR framework for ML failures**: (1) **Situation** (30 seconds): "We deployed a sentiment analysis model for customer support ticket routing. It achieved 93% accuracy on our test set." (2) **Task** (15 seconds): "After 2 weeks in production, the operations team noticed 15% of urgent tickets were being misclassified as low-priority, causing delayed responses to upset customers." (3) **Action** (2 minutes — the bulk): "I investigated in three steps: (a) **Data analysis**: Compared production data distribution to training data. Found that customers were using emojis and abbreviations much more than our training data. 'Not great 😤' was classified as positive (the model focused on 'great'). (b) **Root cause**: Our training data was from formal customer surveys, but production data was from chat — different register, vocabulary, and communication patterns. Data distribution shift. (c) **Fix**: I collected 2000 misclassified production examples, had the support team label them, and augmented the training data. Also added emoji/abbreviation preprocessing. Retrained the model. Additionally, I implemented a confidence threshold — predictions below 70% confidence route to a human reviewer instead of automatic routing. (d) **Prevention**: Set up automated data drift monitoring (compare weekly production data embeddings to training data distribution). Created a weekly model quality report with sample-based evaluation." (4) **Result** (30 seconds): "Misclassification of urgent tickets dropped from 15% to 3%. The confidence-based routing caught 80% of remaining errors. We established a monthly retraining cadence." **Key principles**: Be specific (numbers, metrics), show systematic debugging, explain what you learned, describe what you changed to prevent recurrence.

---

**Q27: How do you handle the "build vs buy" decision for AI capabilities in your organization?**

**Answer:** **Decision framework**: (1) **Buy (use APIs/SaaS) when**: (a) The capability is commoditized (general text generation, translation, basic classification). (b) Time-to-market matters more than customization. (c) Your team lacks ML expertise. (d) The volume is low enough that per-API-call pricing is acceptable. (e) You don't have sensitive data that can't leave your infrastructure. Examples: OpenAI API for general chatbot, AWS Textract for OCR, Pinecone for vector search. (2) **Build (self-host/fine-tune) when**: (a) You need deep customization that APIs can't provide. (b) Data privacy requirements prohibit external API calls (healthcare, defense, finance). (c) Volume is high enough that API costs exceed infrastructure costs. Break-even: typically at $10K-20K/month in API spend. (d) The capability is a core differentiator for your product. (e) You need full control over model updates and behavior. Examples: self-hosted LLaMA for regulated industry, custom fine-tuned model for domain-specific tasks. (3) **Hybrid approach** (most common): Use APIs for prototyping and validation. Build when you've proven value and need to optimize cost/control. Use APIs as fallback for self-hosted models. Example: Prototype with GPT-4o → validate with users → fine-tune Mistral 7B → self-host for production → keep GPT-4o as fallback. (4) **Evaluation criteria**: Cost (monthly), quality (benchmark on your data), latency, privacy compliance, maintenance burden, vendor lock-in risk, scalability ceiling. (5) **Hidden costs of building**: ML engineers ($150-250K/year each), GPU infrastructure ($5-20K/month), maintenance (model updates, data pipeline, monitoring), opportunity cost (engineers building infra instead of features).

---

**Q28: You're asked to lead an AI initiative at a company with no ML infrastructure. How do you build the team and roadmap?**

**Answer:** **Phase 1 — Foundation (Months 1-3)**: (1) **Team**: Hire/designate 1-2 people: an ML engineer (can fine-tune models, build pipelines) and a backend engineer (can build APIs, deploy services). You don't need a data scientist yet. (2) **First project**: Pick a high-impact, low-risk project using existing APIs (OpenAI, AWS). Example: internal document search (RAG), automated report generation, ticket classification. Ship an MVP in 4-6 weeks. (3) **Infrastructure**: Start simple: cloud GPUs on-demand (AWS/GCP), managed services (OpenAI API, Pinecone), GitHub for code, basic monitoring. Don't build custom infrastructure yet. **Phase 2 — Validation (Months 4-6)**: (1) Measure impact of Phase 1 project. Present ROI to leadership. (2) Start second project based on learnings. (3) Establish: evaluation pipeline, prompt versioning, cost tracking. (4) Begin exploring self-hosting for cost/privacy reasons if needed. **Phase 3 — Scale (Months 7-12)**: (1) **Team growth**: Add ML engineer (fine-tuning specialist), data engineer (data pipelines), product manager (AI product strategy). Total: 4-6 people. (2) **Infrastructure**: Set up GPU cluster (if self-hosting) or establish enterprise API agreements. Implement: CI/CD for ML, experiment tracking (Weights & Biases), observability (Langfuse). (3) **Governance**: AI usage policy, data privacy guidelines, model evaluation standards, incident response plan. **Key principles**: (1) Start with bought capabilities, build when validated. (2) Show value early and often — this secures budget and executive support. (3) Don't hire a 10-person AI team before proving the first project works. (4) Invest in evaluation early — you can't improve what you can't measure.

---

**Q29: What are the most important trends in AI engineering right now, and how should practitioners prepare?**

**Answer:** **Key trends (2024-2025)**: (1) **Reasoning models**: o1, o3, DeepSeek-R1 show that inference-time compute can dramatically improve reasoning. Prepare: learn RL-based training (GRPO, PPO), understand when reasoning models are worth the cost, practice routing queries by complexity. (2) **Agents going to production**: 2024 was prototyping; 2025 is production agent deployments. Prepare: master LangGraph or similar frameworks, learn agent evaluation, understand human-in-the-loop patterns, build robust error handling. (3) **Open-source catching up**: DeepSeek-V3, LLaMA 3.1, Qwen2.5 are competitive with closed models. Prepare: learn self-hosting (vLLM, TensorRT-LLM), quantization, fine-tuning. Self-hosting skills are increasingly valuable. (4) **Multimodal as default**: Vision, audio, and text in unified models. Prepare: understand CLIP architecture, VLM capabilities, build applications that use multiple modalities (document understanding, video analysis). (5) **Context engineering**: The "prompt engineering" of 2024 → context engineering. What information to put in the prompt matters more than how you phrase it. Prepare: master RAG, tool use, memory systems, dynamic context assembly. (6) **Evaluation as a discipline**: As AI moves to production, evaluation becomes critical. Prepare: learn RAGAs, LLM-as-judge, red teaming, continuous monitoring. Companies are hiring for "AI evaluation" roles. (7) **Regulation**: EU AI Act, state-level regulations (NYC Local Law 144), sector-specific rules. Prepare: understand compliance requirements, implement audit trails, document AI systems. (8) **Smaller models, better quality**: Phi-3, SmolLM, Qwen2.5-1.5B show small models can be excellent for specific tasks. Prepare: learn distillation, domain-specific fine-tuning, edge deployment.

---

**Q30: Reflecting on the entire 6-week study plan, design your ideal AI engineering portfolio project that demonstrates breadth and depth across all topics covered.**

**Answer:** **Project: "AI Research Assistant" — an end-to-end system that reads research papers, answers questions, and generates literature reviews.** This project touches every week's content: **Week 1 (Foundations)**: Implement the embedding model's cosine similarity search from scratch using NumPy. Understand the math behind attention and embeddings. **Week 2 (Transformers)**: Use Sentence-BERT for paper embeddings, understand tokenization effects on scientific text, compare encoder (retrieval) and decoder (generation) models. **Week 3 (APIs & Fine-tuning)**: Build the API layer with streaming, implement hybrid search (dense + BM25), fine-tune a small model with QLoRA on paper Q&A pairs, optimize inference with quantization. **Week 4 (Agents)**: Build a ReAct agent that can: search ArXiv, retrieve from your paper database, extract key information, synthesize findings. Implement memory so it remembers previous research sessions. Build with LangGraph. **Week 5 (Multi-agent & Production)**: Create a multi-agent pipeline: Searcher (finds papers), Analyzer (extracts key findings), Writer (generates literature review), Reviewer (checks for accuracy/completeness). Add: evaluation pipeline (RAGAs metrics), observability (Langfuse), safety guardrails (prevent hallucinated citations), production deployment (FastAPI + Docker). **Week 6 (Advanced)**: Add reasoning model routing (use o3-mini for complex analysis questions, GPT-4o-mini for simple lookups). Implement the system as an MCP server. Write up as a blog post/paper. **Deliverables**: (1) GitHub repo with clean code, tests, and documentation. (2) Live demo (Streamlit or Gradio). (3) Technical blog post explaining architecture decisions and trade-offs. (4) Evaluation report showing retrieval quality (NDCG), answer faithfulness (RAGAs), and cost analysis. **This single project demonstrates**: RAG, agents, multi-agent systems, fine-tuning, embeddings, evaluation, production engineering, and system design — exactly what an AI engineering interview covers.
