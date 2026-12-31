# Week 4 — AI Agents: Core Architecture & Implementation

> **Goal:** Master agent architecture patterns, tool use, memory systems, LangGraph workflows, MCP protocol, and RAG systems — building everything from scratch before using frameworks.
>
> **Daily structure:** 8 hours split across reading, hands-on coding, building, and reflection.

---

## Day 22 — Agent Fundamentals & Architecture Patterns

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | ReAct paper: Thought → Action → Observation loop, trace format, how reasoning interleaves with action; study Figure 1 carefully |
| **Hour 2** | 📖 Core Reading | Reflexion paper: episodic memory + verbal self-reflection; LATS paper: MCTS adaptation for language agents; Voyager: skill library accumulation |
| **Hour 3** | 💻 Hands-on Coding | Build a ReAct agent from scratch (NO frameworks): system prompt with ReAct format, parse Thought/Action/Observation, tool dispatch loop, max_steps guard |
| **Hour 4** | 💻 Hands-on Coding | Implement 3 tools for ReAct agent: `search(query)` → web search, `calculate(expression)` → eval math, `lookup(term)` → Wikipedia; handle errors gracefully |
| **Hour 5** | 💻 Hands-on Lab | Build Plan-and-Execute from scratch: Step 1 — LLM generates numbered plan; Step 2 — executor runs each step with tools; Step 3 — replanner adjusts if needed |
| **Hour 6** | 🔨 Build Project | Create 10 hand-crafted multi-step tasks (e.g., "What's the population of the country where the Eiffel Tower is located, divided by 1000?") |
| **Hour 7** | 🔨 Build Project | Run both agents on all 10 tasks; compare: success rate, avg steps, failure modes (hallucinated tools, infinite loops, wrong tool selection, context overflow) |
| **Hour 8** | 📝 Review & Notes | Document failure taxonomy; create Anki cards for: ReAct loop, Plan-and-Execute, Reflexion, stopping criteria, agent state management |

### Topics Covered
- Agent definition: LLM + memory + tools + action loop
- Cognitive architecture: perception → world model → planning → execution → reflection
- Architecture patterns: ReAct, Plan-and-Execute, Reflexion, LATS, Voyager
- Agent state: ephemeral vs persistent
- Control flow: linear, DAG, cyclic loops, conditional branching
- Stopping criteria: max steps, goal check, budget exhaustion, human interrupt
- Agent failure taxonomy: hallucinated tools, infinite loops, over-planning, context overflow

### Resources
- [ReAct Paper](https://arxiv.org/abs/2210.03629) — Foundation of agent loops
- [Reflexion Paper](https://arxiv.org/abs/2303.11366) — Self-reflection for improvement
- [LATS Paper](https://arxiv.org/abs/2310.04406) — Tree search for agents
- [Cognitive Architectures Survey](https://arxiv.org/abs/2309.02427) — Architecture taxonomy
- [Voyager Paper](https://arxiv.org/abs/2305.16291) — Skill library accumulation
- [Lilian Weng — LLM Powered Agents](https://lilianweng.github.io/posts/2023-06-23-agent/) — Comprehensive survey
- [Simon Willison — Building agents](https://simonwillison.net/tags/agents/) — Practical insights

### Checkpoint ✅
- [ ] Built ReAct agent from scratch without any framework
- [ ] Built Plan-and-Execute agent from scratch
- [ ] Compared both on 10 tasks and documented failure modes
- [ ] Can explain 5 agent architecture patterns and when to use each

---

## Day 23 — Tool Use & Function Calling (Deep Dive)

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | OpenAI function calling docs: tools array schema, tool_choice parameter, parallel_tool_calls; Anthropic tool use docs: input_schema, tool_result blocks |
| **Hour 2** | 📖 Core Reading | Toolformer paper: how models can learn to use tools; E2B docs: sandboxed code execution; Anthropic Computer Use API overview |
| **Hour 3** | 💻 Hands-on Coding | Design tool schemas: web_search (query, max_results), code_execute (language, code, timeout), db_query (sql, params), file_read (path) — JSON Schema with descriptions |
| **Hour 4** | 💻 Hands-on Coding | Implement web search tool: integrate Brave Search API or Tavily; parse results (title, snippet, URL); handle pagination and rate limits |
| **Hour 5** | 💻 Hands-on Lab | Implement code execution tool: set up E2B sandbox (or Docker); execute Python/JS code safely; capture stdout/stderr; enforce timeout and memory limits |
| **Hour 6** | 🔨 Build Project | Build research agent: combine all tools (search + code + Wikipedia + file); implement parallel tool call handling; add cost tracking per tool call |
| **Hour 7** | 🔨 Build Project | Add error handling: inject tool errors as observations, implement retry with clarification, add graceful fallback; test with intentionally broken tool inputs |
| **Hour 8** | 📝 Review & Notes | Create tool security checklist; Anki cards for: tool schema design, parallel tool calls, error handling patterns, SQL injection prevention, path traversal |

### Topics Covered
- Tool schema design: name, description quality, JSON Schema parameters
- OpenAI tool calling: tools array, tool_choice, parallel_tool_calls
- Anthropic tool use: input_schema, tool_result content blocks
- Gemini function calling: function_declarations, modes
- Tool categories: web search, code execution, database, file I/O, external APIs
- Computer use (Anthropic): screenshot → bounding box → action
- Error handling: inject error as observation, retry, fallback
- Observability: log inputs/outputs, cost per tool, latency, error rate
- Security: input sanitisation, SQL injection, path traversal, rate limits

### Resources
- [OpenAI Function Calling Docs](https://platform.openai.com/docs/guides/function-calling) — Official guide
- [Anthropic Tool Use Docs](https://docs.anthropic.com/en/docs/build-with-claude/tool-use) — Claude tools
- [Toolformer Paper](https://arxiv.org/abs/2302.04761) — Self-taught tool use
- [E2B Code Interpreter Docs](https://e2b.dev/docs) — Sandboxed execution
- [Anthropic Computer Use Docs](https://docs.anthropic.com/en/docs/build-with-claude/computer-use) — GUI automation
- [Brave Search API](https://brave.com/search/api/) — Web search
- [Tavily Search API](https://tavily.com/) — AI-optimised search

### Checkpoint ✅
- [ ] Designed robust tool schemas with JSON Schema
- [ ] Implemented web search, code execution, and file tools
- [ ] Built research agent handling parallel tool calls
- [ ] Implemented comprehensive error handling and security

---

## Day 24 — Agent Memory Systems

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Generative Agents paper (Park et al.): importance scoring, recency decay, relevance-weighted retrieval; MemGPT paper: main context + archival storage |
| **Hour 2** | 📖 Core Reading | mem0 docs: LLM-based extraction, entity graph, contradiction detection; Zep docs: temporal knowledge graph, entity resolution |
| **Hour 3** | 💻 Hands-on Coding | Implement in-context memory: sliding window with importance scoring; when context exceeds limit, summarise oldest messages; preserve key facts |
| **Hour 4** | 💻 Hands-on Coding | Implement episodic memory: after each conversation, extract key events with LLM; store with timestamp + importance score; retrieve by recency × relevance |
| **Hour 5** | 💻 Hands-on Lab | Set up mem0: install, configure LLM extraction, test across 3 conversation sessions; verify memories persist and contradictions are resolved |
| **Hour 6** | 🔨 Build Project | Build semantic memory with Qdrant: extract facts from conversations, store as embeddings with metadata (entity, relationship, timestamp); query by semantic similarity |
| **Hour 7** | 🔨 Build Project | Build 3-tier memory agent: in-context (recent turns) + episodic (session summaries via mem0) + semantic (long-term facts in Qdrant); test across 5 multi-session conversations |
| **Hour 8** | 📝 Review & Notes | Measure memory recall accuracy; create Anki cards for: memory taxonomy, importance scoring formula, MemGPT paging, contradiction resolution |

### Topics Covered
- Memory taxonomy: in-context (working), episodic, semantic, procedural
- Memory operations: read, write, update, forget
- Context window management: summarisation triggers, importance scoring
- MemGPT / Letta: main context + archival storage, memory editing as tools
- mem0: LLM extraction → entity graph → contradiction detection → search
- Zep: temporal knowledge graph, entity resolution, session-scoped memories
- Generative Agents: importance scoring, recency decay, relevance-weighted retrieval
- Cross-session personalisation: user profile persistence

### Resources
- [MemGPT Paper](https://arxiv.org/abs/2310.08560) — Memory management architecture
- [Generative Agents Paper](https://arxiv.org/abs/2304.03442) — Park et al. social simulation
- [mem0 Docs](https://docs.mem0.ai/) — Memory layer for AI
- [Zep Docs](https://docs.getzep.com/) — Temporal knowledge graph
- [Letta Docs](https://docs.letta.com/) — MemGPT framework
- [LangChain Memory Guide](https://python.langchain.com/docs/concepts/memory/) — Memory patterns
- [Cognitive Architecture Agents Survey](https://arxiv.org/abs/2309.02427) — Memory in agents

### Checkpoint ✅
- [ ] Implemented in-context memory with summarisation and importance scoring
- [ ] Set up mem0 for episodic memory across sessions
- [ ] Built semantic memory with Qdrant for long-term facts
- [ ] Tested 3-tier memory agent across multi-session conversations

---

## Day 25 — LangGraph: Stateful Agent Workflows

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | LangGraph documentation: StateGraph, nodes, edges, conditional edges, END; conceptual guide on state management and checkpointing |
| **Hour 2** | 📖 Core Reading | LangGraph how-to guides: human-in-the-loop (interrupt_before/after), streaming modes, subgraphs, parallel execution (Send API) |
| **Hour 3** | 💻 Hands-on Coding | Build basic LangGraph: define state schema (TypedDict with Annotated reducers), create 3 nodes (research, analyse, respond), wire with conditional edges |
| **Hour 4** | 💻 Hands-on Coding | Add cyclic agent loop: implement should_continue conditional edge; add tool node that executes function calls; add max_iterations guard |
| **Hour 5** | 💻 Hands-on Lab | Add checkpointing: use SqliteSaver; test time travel — replay from checkpoint ID, branch at historical state, fork runs |
| **Hour 6** | 🔨 Build Project | Build research-write-review pipeline: research node (web search) → plan node (outline) → write node (draft) → human review interrupt → refine loop |
| **Hour 7** | 🔨 Build Project | Add LangSmith tracing: instrument all nodes, log state transitions, measure per-node latency; implement streaming to SSE endpoint |
| **Hour 8** | 📝 Review & Notes | Create LangGraph architecture diagram; Anki cards for: StateGraph API, conditional edges, checkpointing, Send API, streaming modes |

### Topics Covered
- LangGraph core: StateGraph, nodes, edges, conditional edges, END
- State schema: TypedDict, Annotated with reducer functions
- Cyclic graphs: max_iterations guard, convergence detection
- Checkpointing: SqliteSaver, PostgresSaver, time travel, branching
- Streaming: stream_mode="values"/"updates"/"debug"
- Human-in-the-loop: interrupt_before, interrupt_after, update_state
- Subgraphs: composing complex agents from reusable components
- Parallel execution: Send API for map-reduce, fan-out/fan-in
- Multi-agent with LangGraph: supervisor spawning workers
- LangSmith: trace visibility, evaluation runs

### Resources
- [LangGraph Documentation](https://langchain-ai.github.io/langgraph/) — Official docs
- [LangGraph Conceptual Guides](https://langchain-ai.github.io/langgraph/concepts/) — Core concepts
- [LangGraph How-To Guides](https://langchain-ai.github.io/langgraph/how-tos/) — Practical recipes
- [LangSmith Docs](https://docs.smith.langchain.com/) — Observability
- [LangGraph Academy](https://academy.langchain.com/) — Free course
- [LangGraph Templates](https://github.com/langchain-ai/langgraph-example) — Starter projects
- [Harrison Chase — LangGraph Talk (YouTube)](https://www.youtube.com/results?search_query=harrison+chase+langgraph) — Architecture talks

### Checkpoint ✅
- [ ] Built LangGraph with state schema, conditional edges, and cyclic loop
- [ ] Implemented checkpointing with time travel and branching
- [ ] Built research-write-review pipeline with human-in-the-loop
- [ ] Integrated LangSmith tracing and streaming

---

## Day 26 — MCP, OpenAI Agents SDK & Agent Protocols

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | MCP official docs: architecture (hosts, clients, servers, transports), primitives (tools, resources, prompts, sampling), security model |
| **Hour 2** | 📖 Core Reading | OpenAI Agents SDK docs: Agent class, tool registration, handoffs, guardrails hooks, tracing; A2A protocol overview |
| **Hour 3** | 💻 Hands-on Coding | Build MCP server in Python with FastMCP: implement 3 tools (@mcp.tool): `query_database(sql)`, `read_file(path)`, `web_search(query)` |
| **Hour 4** | 💻 Hands-on Coding | Add MCP resources (@mcp.resource): expose database schema, config files; add prompts (@mcp.prompt): query templates with arguments |
| **Hour 5** | 💻 Hands-on Lab | Connect MCP server to Claude Desktop: configure `claude_desktop_config.json`, test all tools, verify resource access, test security boundaries |
| **Hour 6** | 🔨 Build Project | Build custom MCP client in Python: connect to MCP server via stdio transport, list tools, call tools, handle responses; integrate into LangGraph as tool node |
| **Hour 7** | 🔨 Build Project | Build agent with OpenAI Agents SDK: define 2 agents with handoffs, register tools, add guardrails, enable tracing; compare with LangGraph approach |
| **Hour 8** | 📝 Review & Notes | Create protocol comparison table (MCP vs function calling vs LangChain tools vs A2A); Anki cards for: MCP primitives, transport types, OAuth 2.1 security |

### Topics Covered
- MCP architecture: hosts, clients, servers, transports (stdio, HTTP+SSE, streamable HTTP)
- MCP primitives: Tools, Resources, Prompts, Sampling
- Building MCP servers in Python (FastMCP) and TypeScript
- MCP security: OAuth 2.1, per-tool authorization, prompt injection via resources
- MCP ecosystem: Claude Desktop, Cursor, VS Code
- Popular MCP servers: filesystem, GitHub, Slack, PostgreSQL
- OpenAI Agents SDK: Agent class, handoffs, guardrails, tracing
- A2A Protocol: agent cards, task lifecycle
- Protocol comparison: MCP vs function calling vs A2A

### Resources
- [MCP Official Docs](https://modelcontextprotocol.io/introduction) — Protocol specification
- [MCP Python SDK](https://github.com/modelcontextprotocol/python-sdk) — Python implementation
- [MCP TypeScript SDK](https://github.com/modelcontextprotocol/typescript-sdk) — TypeScript implementation
- [OpenAI Agents SDK Docs](https://openai.github.io/openai-agents-python/) — Agent framework
- [Awesome MCP Servers](https://github.com/punkpeye/awesome-mcp-servers) — Community servers
- [MCP Inspector](https://modelcontextprotocol.io/docs/tools/inspector) — Debug MCP servers
- [A2A Protocol Spec](https://google.github.io/A2A/) — Google's agent protocol

### Checkpoint ✅
- [ ] Built MCP server with tools, resources, and prompts
- [ ] Connected MCP server to Claude Desktop and verified
- [ ] Built custom MCP client integrated into LangGraph
- [ ] Compared MCP vs OpenAI Agents SDK approaches

---

## Day 27 — RAG Systems & Agentic RAG

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Self-RAG paper: retrieve/no-retrieve decision token, relevance critique, support critique; CRAG paper: corrective retrieval with web fallback |
| **Hour 2** | 📖 Core Reading | GraphRAG paper (Microsoft): entity extraction → knowledge graph → community detection → community summaries; RAGAs evaluation framework |
| **Hour 3** | 💻 Hands-on Coding | Build naive RAG pipeline: load 200 technical documents → recursive character chunking (1000 chars, 200 overlap) → embed with bge-m3 → store in Qdrant |
| **Hour 4** | 💻 Hands-on Coding | Implement HyDE: generate hypothetical answer to query → embed the hypothetical → retrieve docs similar to it; compare retrieval quality vs naive |
| **Hour 5** | 💻 Hands-on Lab | Build Self-RAG: LLM decides whether to retrieve, grades relevance of retrieved docs, generates with/without context; implement critique tokens as LLM calls |
| **Hour 6** | 🔨 Build Project | Add CRAG fallback: if retrieved docs score below threshold → trigger Brave Search web fallback → merge web results with corpus results |
| **Hour 7** | 🔨 Build Project | Evaluate with RAGAs: compute faithfulness, answer relevance, context precision, context recall on 50 test queries; compare naive vs HyDE vs Self-RAG |
| **Hour 8** | 📝 Review & Notes | Create RAG technique comparison table; Anki cards for: HyDE algorithm, Self-RAG tokens, CRAG flow, GraphRAG communities, RAGAs metrics |

### Topics Covered
- RAG pipeline: load → parse → chunk → embed → store → retrieve → augment → generate
- Chunking: fixed-size, recursive character, semantic, parent-document, late chunking
- Metadata enrichment and filtering
- Naive RAG failure modes: retrieval failures, lost-in-the-middle
- Advanced RAG: HyDE, multi-query, step-back prompting, contextual compression, fusion retrieval
- Agentic RAG: self-querying, CRAG (corrective), Self-RAG (adaptive), Adaptive RAG
- GraphRAG: entity extraction → knowledge graph → community summaries
- RAG evaluation: RAGAs metrics (faithfulness, relevance, precision, recall)

### Resources
- [Self-RAG Paper](https://arxiv.org/abs/2310.11511) — Adaptive retrieval
- [CRAG Paper](https://arxiv.org/abs/2401.15884) — Corrective RAG
- [GraphRAG — Microsoft](https://github.com/microsoft/graphrag) — Knowledge graph RAG
- [RAGAs Framework](https://github.com/explodinggradients/ragas) — RAG evaluation
- [LlamaIndex RAG Guide](https://docs.llamaindex.ai/en/stable/use_cases/q_and_a/) — RAG patterns
- [LangChain RAG Tutorial](https://python.langchain.com/docs/tutorials/rag/) — Practical RAG
- [Chip Huyen — Building RAG Systems](https://huyenchip.com/2024/04/15/api-design-for-rag.html) — Architecture insights

### Checkpoint ✅
- [ ] Built naive RAG pipeline on 200 documents
- [ ] Implemented HyDE and measured retrieval improvement
- [ ] Built Self-RAG with retrieve/no-retrieve decision and critique
- [ ] Evaluated all approaches with RAGAs metrics

---

## Week 4 Summary

### Key Concepts Mastered
| Day | Core Concept | Key Takeaway |
|-----|-------------|--------------|
| 22 | Agent Fundamentals | ReAct and Plan-and-Execute are foundational; always build from scratch first before using frameworks |
| 23 | Tool Use | Tool schema quality (descriptions) directly affects selection accuracy; security is critical |
| 24 | Memory Systems | 3-tier memory (in-context + episodic + semantic) enables long-term agent capabilities |
| 25 | LangGraph | Stateful workflows with checkpointing enable reliable, observable, human-in-the-loop agents |
| 26 | MCP & Protocols | MCP standardises tool/resource access; protocol choice depends on deployment model |
| 27 | RAG Systems | Self-RAG and CRAG make retrieval adaptive; RAGAs provides objective evaluation metrics |

### Weekly Project Deliverables
- [ ] ReAct agent from scratch with failure analysis
- [ ] Plan-and-Execute agent from scratch
- [ ] Research agent with 4 tools and error handling
- [ ] 3-tier memory agent (in-context + mem0 + Qdrant)
- [ ] LangGraph research-write-review pipeline
- [ ] MCP server with tools, resources, and prompts
- [ ] Self-RAG pipeline evaluated with RAGAs

### Recommended Reading Order
1. Lilian Weng — LLM Powered Agents (blog)
2. ReAct paper
3. Generative Agents paper (memory)
4. LangGraph documentation + conceptual guides
5. MCP official docs
6. Self-RAG paper
7. RAGAs framework docs

---

## Week 4 — Scenario-Based Interview Questions (30)

### Agent Fundamentals & Reasoning (Q1–Q6)

**Q1: You built a ReAct agent for customer support. It works well for simple queries but enters infinite loops on complex multi-step requests — it keeps calling the same tool repeatedly. Diagnose and fix.**

**Answer:** **Root cause**: ReAct (Reasoning + Acting) generates a Thought → Action → Observation cycle. Infinite loops happen when: (1) The observation doesn't provide new information, so the model re-reasons to the same action. (2) The tool returns an error the model doesn't know how to handle, so it retries indefinitely. (3) The model lacks a "done" condition — it doesn't know when to stop. **Fixes**: (1) **Max iterations**: Set a hard cap (max_steps=10). After N iterations, force the agent to summarize what it knows and respond. This is the simplest safety net. (2) **Loop detection**: Track (action, input) pairs. If the same pair appears twice, inject a message: "You've already tried this action. Try a different approach or provide your best answer with available information." (3) **Structured stopping**: Add an explicit "finish" tool that the agent must call with its final answer. The system prompt should instruct: "When you have sufficient information, call the finish tool with your response." (4) **Better error handling**: Instead of raw tool errors, wrap tool outputs: "Tool failed: [error]. Consider using a different tool or approach." Give the model actionable recovery paths. (5) **Plan-and-Execute instead**: For complex multi-step tasks, Plan-and-Execute separates planning from execution. The planner creates a step-by-step plan upfront, then each step is executed independently. This prevents reactive loops because the plan provides structure. (6) **Observation summarization**: After each tool call, summarize accumulated knowledge. The model sees progress and avoids repeating completed steps.

---

**Q2: You need to choose between a ReAct agent and a Plan-and-Execute agent for a data analysis task where the user asks: "Analyze last quarter's sales, compare with the previous year, and generate a report." Which architecture is better and why?**

**Answer:** **Plan-and-Execute is better** for this task. **Why**: (1) **Task decomposition is clear**: The request has 3 distinct sub-tasks: (a) fetch Q4 sales data, (b) fetch same-quarter-last-year data, (c) compare and generate report. Plan-and-Execute creates this plan upfront, then executes each step with full focus. (2) **Sequential dependencies**: Step (c) depends on outputs of (a) and (b). Plan-and-Execute handles dependencies explicitly — the plan specifies the order and data flow. ReAct would discover dependencies reactively, potentially fetching data in the wrong order or forgetting to fetch one dataset. (3) **Long-horizon tasks**: ReAct's context window fills up with Thought/Action/Observation triples. A 3-step task might generate 6-10 ReAct cycles with tool outputs, consuming 3000+ tokens. Plan-and-Execute keeps each step isolated — the executor for step 2 doesn't need to see step 1's reasoning, just its output. (4) **Error recovery**: If step (a) fails (database timeout), Plan-and-Execute can retry that specific step or replan. ReAct would need to re-reason from scratch. **When ReAct is better**: (1) Exploratory tasks where the next step depends on what you discover ("Find why sales dropped" — you don't know what to look for upfront). (2) Simple 1-2 tool-call tasks where planning overhead isn't worth it. (3) Conversational interactions where the user provides information incrementally. **Implementation**: Use LangGraph to build Plan-and-Execute: Planner node (LLM generates plan) → Executor node (processes each step) → Replanner node (adjusts plan based on results).

---

**Q3: Your agent has access to a SQL database tool, a web search tool, and a calculator. When a user asks "What's the average revenue per employee at Google?", the agent searches the web for "Google revenue per employee" instead of querying your company's database (which has this data). How do you fix the tool selection?**

**Answer:** **Problem**: The model defaults to the tool it's most familiar with (web search) because it doesn't understand your database's schema or contents. **Fixes**: (1) **Rich tool descriptions**: Instead of `"database_query: Query the SQL database"`, use `"database_query: Query the company's internal database containing revenue data, employee counts, financial metrics, and customer data for all tracked companies including Google, Microsoft, Amazon. Use this tool FIRST for any data that might be in the database."` Specific examples in the description guide tool selection. (2) **Tool selection priority**: In the system prompt: "Always check the internal database FIRST before using web search. Only use web search if the database doesn't have the requested information." (3) **Schema awareness**: Include database schema summary in the system prompt: "Available tables: companies(name, revenue, employees, market_cap), quarterly_financials(...), ..." The model can then determine if the data exists in the database. (4) **Two-phase tool use**: First, have the agent decide WHICH tool to use (tool selection) as a separate step, with explicit reasoning about why. Then execute. This forces deliberate choice. (5) **Tool routing with examples**: Few-shot examples in the prompt showing correct tool selection: "Q: What's Apple's revenue? → Tool: database_query (internal data available). Q: What's the latest news about Apple? → Tool: web_search (real-time info needed)." (6) **Fallback chain**: Configure tool execution order: database → web search. If database returns no results, automatically fall back to web search.

---

**Q4: Your agent needs to book a flight. It requires: (1) search flights, (2) select best option, (3) fill passenger details, (4) make payment. The model occasionally skips step 2 and books the first result. How do you ensure reliable multi-step execution?**

**Answer:** **Problem**: The model treats steps as optional — it shortcuts to the goal (booking) without proper evaluation. **Solutions**: (1) **Explicit state machine (LangGraph)**: Define a graph with mandatory states: SEARCH → EVALUATE → FILL_DETAILS → CONFIRM → PAY. Each state must complete before transitioning to the next. The model cannot skip states because the graph structure enforces the flow. ```python workflow = StateGraph(FlightState); workflow.add_node("search", search_flights); workflow.add_node("evaluate", evaluate_options); workflow.add_edge("search", "evaluate")``` — no edge from search to pay. (2) **Human-in-the-loop**: At critical steps (evaluation, payment), pause and present options to the user. "I found 5 flights. Here are the top 3: [options]. Which would you like to book?" The user's selection confirms step 2 is complete. (3) **Checkpoint verification**: After each step, verify the output meets requirements before proceeding. After search: "Are there ≥2 results? If not, broaden search." After evaluate: "Has a specific flight been selected with price and times? If not, re-evaluate." (4) **Structured output per step**: Each step returns a typed output: SearchResult → EvaluatedOption → PassengerForm → PaymentConfirmation. The next step's input type enforces that the previous step completed properly. (5) **Separate LLM calls per step**: Don't rely on one long conversation to handle all steps. Each step gets its own prompt with specific instructions and the accumulated state. This prevents the model from "seeing ahead" and shortcutting. (6) **Irreversibility gates**: Before payment (irreversible action), always require explicit user confirmation. Never auto-execute destructive or costly actions.

---

**Q5: You're building an agent that interacts with 15 different tools (email, calendar, CRM, database, file system, etc.). The model's tool selection accuracy drops to 60%. How do you scale tool use?**

**Answer:** **Why accuracy drops**: With 15 tools, each described in 100-200 tokens, tool descriptions alone consume 1500-3000 tokens. The model struggles to: (1) Keep all tool specifications in working memory, (2) Distinguish between similar tools (email_send vs slack_message), (3) Select the optimal tool when multiple tools could work. **Solutions**: (1) **Hierarchical tool routing**: Create tool categories: Communication (email, slack, SMS), Data (database, CRM, analytics), Productivity (calendar, files, notes). First, classify the query into a category (3-way choice), then present only the relevant 3-5 tools. Two small decisions instead of one large one. (2) **Dynamic tool loading**: Don't include all 15 tools in every request. Use a retrieval step: embed the user query, compare against tool description embeddings, include only top-5 most relevant tools. This is what MCP enables — tools are discovered dynamically. (3) **Tool use examples**: For each tool, include 1-2 example interactions in a retrieval-augmented prompt. When the user asks something, retrieve the 3 most relevant tool-use examples. (4) **Specialized sub-agents**: Create purpose-built agents: EmailAgent (3 tools), CalendarAgent (3 tools), DataAgent (4 tools). A router agent decides which sub-agent to invoke. Each sub-agent is an expert with a small tool set. (5) **Semantic tool names and descriptions**: Rename tools to be maximally distinctive. Not "tool_1", "tool_2" but "send_email_to_person", "query_sales_database", "schedule_calendar_meeting." (6) **Tool validation layer**: After the model selects a tool, validate the selection makes sense (e.g., don't send an email when user asked for calendar availability). Reject and re-prompt if invalid.

---

**Q6: Your agent occasionally provides a final answer that contradicts the tool outputs it received. For example, a calculator returns 42 but the agent says "the answer is 45." Why does this happen?**

**Answer:** **Causes**: (1) **Attention dilution**: In long conversations with many Thought/Action/Observation cycles, the model may attend weakly to a specific observation (especially if it's in the "middle" of context — the lost-in-the-middle problem). (2) **Prior probability override**: The model has strong priors from pretraining. If the calculation seems wrong to the model (e.g., the model "expects" 45 based on the problem), it may override the tool output with its own estimate. This is a form of hallucination. (3) **Observation parsing error**: If the tool returns a complex output (JSON with multiple fields), the model may extract the wrong field. (4) **Context window truncation**: In very long conversations, early tool outputs may have been truncated from context. The model confabulates the result. **Fixes**: (1) **Structured observation injection**: Don't let the model paraphrase tool outputs. Inject them in a clear, unambiguous format: "TOOL RESULT: 42. You MUST use this exact value in your response." (2) **Final answer grounding**: Before generating the final answer, add a step: "Review all tool results above. Your answer must be consistent with every tool output. If there's a contradiction, re-check." (3) **Output verification**: After generation, automatically check if the response contains values from tool outputs. If not, flag or regenerate. (4) **Reduce context length**: Summarize intermediate steps, keeping only tool results and the final question. Less noise = better attention to facts. (5) **Separate synthesis step**: Use a fresh LLM call for the final answer, providing only the tool results and original question — no intermediate reasoning. Clean context prevents prior contamination. (6) **Citation enforcement**: Require the agent to cite which tool provided each fact: "According to calculator(15*2.8): 42." If it can't cite a source, it shouldn't state the fact.

---

### Tool Use & Function Calling (Q7–Q12)

**Q7: You're implementing a tool that allows the agent to execute Python code. What security measures do you need?**

**Answer:** **Threat model**: The LLM generates arbitrary Python code. Without sandboxing, it could: delete files, access secrets, make network requests, run crypto miners, exfiltrate data. **Security layers**: (1) **Sandboxed execution**: Use Docker containers with: no network access (`--network none`), read-only filesystem (`--read-only`), no privileged access (`--security-opt no-new-privileges`), memory limit (`--memory 512m`), CPU limit (`--cpus 0.5`), execution timeout (30 seconds). Libraries: E2B (cloud sandboxes), Modal, or self-hosted Docker. (2) **Code analysis before execution**: Parse the AST and block: `import os`, `import subprocess`, `import socket`, `open()` on sensitive paths, `eval()`, `exec()`, `__import__()`. Allowlist: only permit `import math, numpy, pandas, matplotlib`. (3) **Filesystem isolation**: Mount a temporary directory as the working directory. No access to the host filesystem. Destroy the container after execution. (4) **Resource limits**: CPU time: max 30 seconds. Memory: max 512MB. Disk: max 100MB. Process count: max 10 (prevent fork bombs). (5) **Output sanitization**: Capture stdout/stderr but limit to 10KB. Don't return raw tracebacks that might reveal system information. (6) **No persistent state**: Each code execution gets a fresh container. No state persists between executions (prevents incremental attacks). If state is needed, serialize explicitly to a controlled store. (7) **Audit logging**: Log every code snippet executed, who triggered it, and the output. Alert on: system calls, network attempts, file access outside sandbox. (8) **User confirmation**: For high-risk actions (file writes, data mutations), show the code to the user and require approval before execution.

---

**Q8: Your agent uses a web search tool, but the search API has rate limits (10 requests/minute). The agent tries to make 20 searches in a burst. How do you handle this?**

**Answer:** **Solutions**: (1) **Rate limiter in the tool wrapper**: Implement a token bucket or sliding window rate limiter. The tool itself enforces the limit — queue excess requests and process them at the allowed rate. ```python class RateLimitedTool: def __init__(self, calls_per_minute=10): self.semaphore = asyncio.Semaphore(10); self.reset_interval = 60```. The agent doesn't need to know about rate limits — the tool handles it transparently. (2) **Inform the agent about limits**: Include in the tool description: "Limited to 10 searches per minute. Plan your searches carefully — batch related queries into single comprehensive searches." This reduces unnecessary calls. (3) **Query batching**: Instead of 20 individual searches, combine related queries: "latest AI news" + "machine learning trends" → single search: "latest AI and machine learning news and trends 2025." (4) **Caching layer**: Cache search results by query (exact match + semantic similarity). Many agent queries are variations of the same question. TTL: 1 hour for news, 24 hours for factual queries. (5) **Exponential backoff with retry**: When rate limited (429 response), wait 6s → 12s → 24s before retrying. Return a clear message: "Search temporarily unavailable, will retry in X seconds." (6) **Fallback tools**: If search is rate-limited, fall back to a cached knowledge base or a different search provider. (7) **Agent-level planning**: Use Plan-and-Execute to plan all searches upfront. The planner can consolidate redundant searches before execution begins. (8) **Cost/rate awareness in system prompt**: "You have a budget of 10 web searches per task. Use them wisely."

---

**Q9: Your agent needs to interact with a REST API that requires OAuth2 authentication with token refresh. How do you design the tool?**

**Answer:** **Architecture**: The agent should never see or handle tokens directly. Authentication is handled entirely in the tool wrapper. (1) **Tool design**: The agent sees a simple tool: `crm_query(query: str) → dict`. No auth parameters exposed. The tool wrapper handles auth transparently. (2) **Token management layer**: Store tokens in a secure backend (not in the LLM context): `class OAuthToolWrapper: def __init__(self, client_id, client_secret, token_url): self.access_token = None; self.refresh_token = None; self.expiry = None`. On each tool call: check if token is expired → refresh if needed → make API call with valid token. (3) **Token refresh flow**: ```python def _ensure_valid_token(self): if self.expiry < time.time() - 60: # refresh 60s before expiry response = requests.post(self.token_url, data={"grant_type": "refresh_token", "refresh_token": self.refresh_token}); self.access_token = response.json()["access_token"]```. (4) **Error handling**: If refresh fails (401): initiate re-authentication flow. Don't expose auth errors to the agent — return: "Tool temporarily unavailable, please try again later." If the tool returns 403 (forbidden): return "You don't have permission to access this resource." (5) **Token storage**: Store refresh tokens in an encrypted secrets manager (AWS Secrets Manager, HashiCorp Vault). Never in environment variables, config files, or LLM context. (6) **Scope limitation**: Request minimal OAuth scopes. If the agent only needs to read CRM data, don't request write scopes. (7) **Per-user tokens**: In multi-user systems, each user has their own OAuth tokens. The tool wrapper receives user_id and retrieves the corresponding tokens. The agent can't access other users' data.

---

**Q10: You've implemented function calling, but the model sometimes generates function calls when it should just respond conversationally. For example, user says "Thanks for helping!" and the agent calls search_web("ways to say you're welcome"). How do you fix this?**

**Answer:** **Problem**: The model over-indexes on tool use because its system prompt or training emphasizes using tools. **Fixes**: (1) **tool_choice parameter**: Set `tool_choice="auto"` (not "required"). "auto" lets the model decide whether to use a tool or respond directly. Some developers accidentally set "required" which forces tool use on every turn. (2) **System prompt guidance**: "Use tools ONLY when the user's message requires external information or actions that you cannot provide from your own knowledge. For conversational messages (greetings, thanks, clarifications), respond directly without using any tools." (3) **Conversational intent detection**: Before passing to the agent, classify the message: is it a task request or a conversational message? Simple heuristic: messages under 10 words without question marks or action verbs are likely conversational. Route conversational messages to a direct response path that skips the agent loop. (4) **Few-shot examples**: Include examples of when NOT to use tools: "User: 'Thanks!' → Assistant (no tool): 'You're welcome! Let me know if you need anything else.' User: 'What's the weather in NYC?' → Assistant (tool): search_weather(city='NYC')." (5) **No-tool fallback**: If the model generates a tool call but the input is <5 words and doesn't contain a question, intercept and respond conversationally instead. (6) **Separate conversation handler**: Use a lightweight model (GPT-4o-mini without tools) for conversational turns, and the full agent (with tools) for task turns. Router decides based on intent classification.

---

**Q11: Your tool returns a 500KB JSON response from a database query. This exceeds the model's context window. How do you handle large tool outputs?**

**Answer:** **Problem**: 500KB ≈ 125K tokens. Most models have 4K-128K context limits, and even if it fits, performance degrades with very long contexts. **Solutions**: (1) **Truncation with summary**: Return the first N rows (e.g., 20) plus a summary: "Returned 20 of 5,432 results. Total revenue: $X. Average: $Y. Use the filter tool to narrow results." This gives the model enough to work with while indicating more data exists. (2) **Server-side aggregation**: Don't return raw data. Compute aggregates in the tool: ```python def query_tool(sql): results = db.execute(sql); return {"row_count": len(results), "columns": results.columns, "summary_stats": compute_stats(results), "sample_rows": results[:10].to_dict()}```. The model gets structured insights, not raw data. (3) **Pagination**: Return page 1 with a cursor: `{"results": [...first 50...], "next_cursor": "abc123", "total": 5432}`. The model can call the tool again with the cursor to get more results if needed. (4) **Schema-aware filtering**: Let the model specify what columns and filters it needs upfront. Tool: `query(table, columns, where, limit)`. The model requests only what it needs. (5) **Two-step approach**: Step 1: Return only metadata (schema, row count, column statistics). Step 2: Based on the metadata, the model writes a more targeted query. (6) **External computation**: For analysis tasks, pipe the data through a code execution tool (Python sandbox) instead of feeding raw data to the LLM. The code produces a small result that the LLM can interpret. (7) **Streaming summaries**: Process the 500KB in chunks, summarize each chunk, then summarize the summaries (map-reduce pattern).

---

**Q12: You're building an MCP (Model Context Protocol) server. A client requests a tool that doesn't exist in your server. How should the server respond, and how does MCP handle tool discovery?**

**Answer:** **MCP tool discovery flow**: (1) **tools/list**: The client calls `tools/list` to discover available tools. The server returns an array of tool definitions with names, descriptions, and JSON schemas for parameters. This happens at connection time or when the client needs to refresh. (2) **Unknown tool call**: If the client calls a tool that doesn't exist, the server should return a JSON-RPC error: `{"error": {"code": -32601, "message": "Method not found: unknown_tool"}}`. The client (or the LLM) can then re-examine available tools and choose correctly. (3) **Dynamic tool registration**: MCP supports `notifications/tools/list_changed` — the server notifies the client when tools are added/removed. The client refreshes its tool list. This enables dynamic tools that appear based on context (e.g., a "deploy" tool only appears when code is ready). **MCP server design best practices**: (1) **Resources vs Tools**: Use **Resources** for data the model reads (database schemas, file contents) and **Tools** for actions (query database, send email). Resources are read via `resources/read`, tools are executed via `tools/call`. (2) **Prompts**: MCP servers can expose prompt templates via `prompts/list`. These are reusable prompt patterns that clients can invoke. (3) **Transport**: MCP supports stdio (local process) and SSE (HTTP streaming). Use stdio for local tools (file system, git), SSE for remote services. (4) **Error handling**: Always return structured errors with clear messages. Include suggestions: `"Tool 'search' not found. Available tools: web_search, database_search."` (5) **Security**: Validate all tool inputs server-side. Don't trust the LLM-generated parameters. Implement authentication for sensitive tools.

---

### Memory Systems (Q13–Q18)

**Q13: Your customer support agent forgets what the user said 10 messages ago because the conversation exceeds the context window. Design a memory architecture.**

**Answer:** **Three-tier memory system**: (1) **Working memory (in-context)**: The last 4-6 messages in their entirety. These are in the LLM's context window. The model has full fidelity on recent conversation. Cost: ~1000-2000 tokens. (2) **Short-term memory (conversation summary)**: After every 6 messages, summarize the older messages into a running summary using a cheap model (GPT-4o-mini). The summary includes: key facts mentioned, user preferences, decisions made, unresolved issues. Append new summary to previous summary. Keep to 500 tokens. This goes at the top of the system prompt. (3) **Long-term memory (persistent store)**: Use a vector database (Qdrant, Pinecone) or a dedicated service (mem0) to store important facts across conversations: user's name, preferences, past issues, product owned. Retrieve relevant memories via semantic search at the start of each conversation and inject into system prompt. **Implementation**: ```python context = [system_prompt, f"User profile: {long_term_memory}", f"Conversation summary: {short_term_summary}", *last_4_messages, current_message]```. **Memory extraction**: After each message, run a quick extraction: "What new facts about the user were mentioned? (name, preferences, issues)" → store in long-term memory. Use structured extraction (Pydantic model) to ensure consistent storage. **Memory decay**: Not all memories are equally important. Score by recency and relevance. Rarely-accessed memories decay and eventually get archived. **Privacy**: Allow users to view and delete their stored memories. Comply with GDPR right-to-erasure. Encrypt stored memories at rest.

---

**Q14: Your agent uses a vector database for long-term memory. After 6 months, it has 50,000 memories. Retrieval is returning irrelevant old memories that confuse the agent. How do you manage memory at scale?**

**Answer:** **Problem**: Memory accumulation without curation leads to noise. Old memories about "user preferred dark mode" from 6 months ago may conflict with "user switched to light mode" from last week. **Solutions**: (1) **Temporal decay scoring**: Combine semantic similarity with recency: `final_score = similarity × recency_weight`. Recency weight: `exp(-λ × days_since_creation)` where λ controls decay speed. Recent memories rank higher even if slightly less similar. (2) **Memory consolidation**: Periodically (weekly) run a batch job: group similar memories, merge redundant ones, resolve contradictions by keeping the most recent. "User likes Python" (Jan) + "User prefers Python for backend" (Mar) → merge: "User prefers Python, especially for backend work (updated Mar)." (3) **Memory versioning**: For mutable facts (preferences, addresses), overwrite instead of append. Tag memories as `factual` (can be updated) vs `episodic` (events that happened). Factual memories get replaced; episodic memories accumulate. (4) **Importance scoring**: When storing a memory, score its importance (1-5). "User's name is John" = 5 (permanent). "User asked about weather today" = 1 (ephemeral). Only retrieve memories above importance threshold for the current task. (5) **Namespaced retrieval**: Tag memories by category: preferences, history, issues, personal. When retrieving, filter by relevant namespace. A technical support query doesn't need lifestyle preference memories. (6) **Max memory budget per query**: Retrieve top-5 memories, max 500 tokens total. Quality over quantity — 5 highly relevant memories beat 20 mediocre ones. (7) **User-controlled memory**: Let users view, edit, and delete stored memories through a settings page. This improves trust and catches stale information.

---

**Q15: You're building a "Generative Agents"-style memory system where agents reflect on their experiences. The agent has 200 observations from today. How do you implement the reflection process?**

**Answer:** Based on the Stanford "Generative Agents" paper: (1) **Observation stream**: Store all 200 observations as timestamped entries: `{time: "2pm", content: "User asked about quarterly revenue", importance: 3}`. Each observation gets an importance score (1-10) from a quick LLM call: "On a scale of 1-10, how important is this observation for future interactions?" (2) **Reflection trigger**: Trigger reflection when the sum of importance scores since last reflection exceeds a threshold (e.g., cumulative importance > 50). This means reflections happen more often during eventful periods and less during routine ones. (3) **Reflection generation**: Retrieve the top-20 most important recent observations. Prompt the LLM: "Given these recent observations, what 3 high-level insights or patterns can you identify? Focus on: recurring themes, changes in behavior, important relationships between events." Output: higher-level memories like "User is preparing for a board presentation — they've asked about revenue, growth metrics, and competitive analysis repeatedly." (4) **Reflection hierarchy**: Level 0: Raw observations ("User asked about Q3 revenue"). Level 1: Reflections on observations ("User is focused on financial metrics"). Level 2: Reflections on reflections ("User's role likely involves financial reporting to stakeholders"). Higher levels are more abstract and durable. (5) **Retrieval**: When responding to a new query, retrieve across ALL levels. Raw observations provide specifics, reflections provide context and patterns. Weight higher-level reflections more for strategic tasks, lower-level for tactical tasks. (6) **Planning**: Use reflections to generate plans: "Based on the user's pattern of financial queries, proactively prepare Q4 projections."

---

**Q16: Your agent uses mem0 for memory management. A user says "Actually, my email is john@new.com, not john@old.com." How does the memory system handle updates vs. contradictions?**

**Answer:** **mem0's approach**: mem0 automatically detects and resolves memory conflicts. When a new memory contradicts an existing one: (1) **Conflict detection**: mem0 embeds the new fact and searches for semantically similar existing memories. If it finds "email is john@old.com" with high similarity to "email is john@new.com", it detects a conflict. (2) **Resolution strategy**: mem0 uses an LLM to decide: should the old memory be updated, deleted, or should both coexist? For factual attributes (email, address, name), it updates — replaces old with new. For preferences that evolve ("likes Python" then "now prefers Rust"), it may keep both with timestamps. (3) **Implementation**: ```python m = Memory(); m.add("Email is john@new.com", user_id="john")``` → mem0 internally: (a) embeds the new fact, (b) retrieves similar memories, (c) finds conflict with john@old.com, (d) calls LLM: "Should I update, add, or keep both? Old: email john@old.com, New: email john@new.com" → LLM: "UPDATE", (e) replaces old memory with new one. **Challenges with mem0**: (1) **False conflicts**: "User works at Google" and "User interviewed at Google" — similar embeddings but different facts. mem0 might incorrectly merge these. Fix: add metadata tags (work_history, current_employment) to distinguish. (2) **Partial updates**: "User has 2 kids" → "User has 3 kids" — is this an update (had another child) or a correction? Without explicit user signal, assume it's a correction and update. (3) **Best practice**: When the user explicitly says "actually" or "correction", extract the old and new values explicitly, and perform a targeted update rather than relying on similarity search.

---

**Q17: You need to give your agent access to a shared knowledge base that multiple agents can read and write. How do you handle concurrent access and consistency?**

**Answer:** **Challenges**: Multiple agents reading/writing the same knowledge base can cause: (1) Lost updates (agent A reads, agent B writes, agent A writes — B's change is lost), (2) Inconsistent reads (agent reads partially-updated data), (3) Conflicting writes (two agents update the same fact differently). **Architecture**: (1) **Shared vector DB with versioning**: Use a vector DB (Qdrant, Weaviate) as the shared store. Each memory entry has: `{id, content, embedding, version, last_updated_by, timestamp}`. On write: check version matches what was read (optimistic locking). If version mismatch, re-read and retry. (2) **Event-sourced memory**: Instead of updating in place, append events: `{action: "update", key: "user_email", old: "a@b.com", new: "c@d.com", agent: "support_agent", time: "..."}`. The current state is computed by replaying events. No data loss, full audit trail. (3) **Read-write separation**: Read: any agent can read at any time (eventual consistency is OK for most agent tasks). Write: all writes go through a single memory service that serializes updates. Agents send write requests to a queue, the service processes them sequentially. (4) **Namespaced access**: Agent A writes to namespace "support", Agent B writes to namespace "sales". Both can read all namespaces, but write conflicts are limited to within-namespace. (5) **Conflict resolution policy**: If two agents update the same fact within a time window: (a) Last-writer-wins (simple, may lose data), (b) Merge (keep both with agent attribution), (c) Human review (flag for admin). (6) **TTL and garbage collection**: Set TTL on transient facts. Run weekly compaction to merge/clean memories.

---

**Q18: Your agent's conversation history consumes 80% of the context window, leaving little room for tool outputs and reasoning. How do you compress the conversation efficiently?**

**Answer:** **Compression strategies**: (1) **Sliding window + summary**: Keep the last 4 messages verbatim. Summarize everything older into a running summary. On each turn: `summary = LLM(f"Update this summary with the new exchange: {summary} + {messages[4:6]}")`. Summary stays at ~200-400 tokens regardless of conversation length. (2) **Selective retention**: Not all messages are equally important. Score each message on relevance to the current task. Keep high-relevance messages verbatim, summarize or drop low-relevance ones. A greeting exchange ("Hi!" "Hello, how can I help?") can be dropped entirely. (3) **Entity extraction**: Instead of keeping conversation text, extract structured facts: `{user_name: "John", issue: "billing discrepancy", account_id: "12345", resolution_status: "pending"}`. 50 tokens vs 2000 tokens for the full conversation. (4) **Hierarchical summarization**: Every 6 messages → local summary (100 tokens). Every 5 local summaries → section summary (50 tokens). Conversation of 60 messages → 2 section summaries + 1 local summary + 4 recent messages ≈ 400 tokens total. (5) **Tool output compression**: Tool outputs are often the largest tokens consumers. Immediately after the model processes a tool output, replace it with a compact summary: `[Tool: search_db → 15 results found, top result: {summary}]`. (6) **Message trimming**: Remove formatting, pleasantries, and redundant information from older messages. "Sure, I'd be happy to help you with that! Let me look into your billing issue." → "Looking into billing issue." (7) **Token budget allocation**: Reserve fixed budgets: system prompt (500), memory (300), conversation (1500), tool outputs (1000), reasoning (700) = 4000 tokens. Compress each section to fit its budget.

---

### LangGraph & Agent Frameworks (Q19–Q24)

**Q19: You're using LangGraph to build a multi-step research agent. The agent sometimes reaches a state where no edge condition matches, causing the graph to hang. How do you debug and prevent this?**

**Answer:** **Debugging**: (1) **Enable tracing**: Use LangSmith integration to trace every node execution, state transition, and edge evaluation. Visualize the graph execution in LangSmith's UI — you'll see exactly where the graph stopped. (2) **State logging**: Log the full state at each node: `def node_fn(state): logger.info(f"Node X: state={state}"); ...`. Check if the state has unexpected values that no conditional edge handles. (3) **Edge condition coverage**: List all possible return values from conditional edge functions. Verify every value maps to a node. Common bug: the conditional function returns "complete" but the edge map only has "completed" (typo). **Prevention**: (1) **Default edge**: Always add a fallback/default edge in conditional routing: ```python workflow.add_conditional_edges("router", route_fn, {"search": "search_node", "answer": "answer_node"}, default="error_handler")```. Any unmatched condition goes to error_handler. (2) **Enum-based routing**: Use Python enums for edge labels instead of strings. Catches typos at compile time. ```python class Route(Enum): SEARCH = "search"; ANSWER = "answer"```. (3) **State validation**: At each node, validate the state before processing. If required fields are missing, route to an error recovery node. (4) **Max iterations**: Wrap the graph in a recursion limit: `app.invoke(input, config={"recursion_limit": 25})`. Prevents infinite loops. (5) **Checkpointing**: Use LangGraph's built-in checkpointing (MemorySaver or SqliteSaver). If the graph hangs, you can inspect the last checkpoint to see exactly what state caused the hang. (6) **Unit test edges**: Write tests for each conditional edge function with all possible state combinations.

---

**Q20: You need to implement human-in-the-loop approval in a LangGraph workflow. The agent should pause at certain nodes, wait for human input, then continue. How?**

**Answer:** **LangGraph's built-in support**: (1) **interrupt_before / interrupt_after**: LangGraph supports node-level interrupts: ```python workflow.add_node("execute_action", execute); graph = workflow.compile(checkpointer=MemorySaver(), interrupt_before=["execute_action"])```. When the graph reaches "execute_action", it pauses and returns the current state. (2) **Resume flow**: The calling code receives the state, presents it to the human (via UI, Slack, email), collects approval, and resumes: ```python # Initial run result = graph.invoke(input, config={"configurable": {"thread_id": "1"}}); # Human reviews state, approves; # Resume graph.invoke(Command(resume="approved"), config={"configurable": {"thread_id": "1"}})```. (3) **Checkpointing is required**: Human-in-the-loop requires a checkpointer because the graph state must persist while waiting for human input. Use MemorySaver (in-memory, dev), SqliteSaver (local persistent), or PostgresSaver (production). (4) **State modification**: The human can not only approve/reject but also modify the state before resuming. Example: agent proposes an email draft → human edits the draft in the UI → modified state is sent back → graph continues with the edited draft. (5) **Timeout handling**: Set a timeout for human response. If no response in 30 minutes, route to a timeout handler (send reminder, escalate, or auto-reject). (6) **Selective interrupts**: Only interrupt for high-risk actions (payments, deletions, external communications). Low-risk actions (data queries, calculations) proceed automatically. Use a risk scorer node before the action node — if risk > threshold, route to human approval, otherwise proceed. (7) **Audit trail**: Log every human decision: {action_proposed, human_decision, timestamp, user_id}. Critical for compliance.

---

**Q21: You built a LangGraph agent with 5 nodes. It works for simple queries but takes 30+ seconds for complex ones because nodes execute sequentially. How do you parallelize?**

**Answer:** **LangGraph parallelization**: (1) **Fan-out / Fan-in pattern**: If nodes are independent, execute them in parallel. LangGraph automatically parallelizes nodes that don't depend on each other: ```python workflow.add_edge(START, "search_web"); workflow.add_edge(START, "search_db"); workflow.add_edge(START, "search_docs"); workflow.add_edge("search_web", "synthesize"); workflow.add_edge("search_db", "synthesize"); workflow.add_edge("search_docs", "synthesize")```. Three searches run in parallel, all feeding into synthesize. (2) **Subgraph parallelization**: Create independent subgraphs for independent tasks. The parent graph invokes them concurrently. (3) **Map-reduce**: For "process N items" tasks, use LangGraph's `Send` API: ```python def router(state): return [Send("process_item", {"item": item}) for item in state["items"]]```. Each item is processed in a separate node execution, potentially in parallel. Results are collected back into the parent state. (4) **Async execution**: Use async node functions (`async def node(state)`) with async LLM calls. Multiple LLM calls can be in-flight simultaneously. (5) **What can't be parallelized**: Nodes with data dependencies must be sequential. If node B needs node A's output, they can't run in parallel. Identify the critical path and optimize it. (6) **Caching**: If a node produces the same output for the same input (deterministic), cache its results. Skip re-execution on subsequent runs.

---

**Q22: You need to build a research agent that writes a report. The first draft is usually mediocre. How do you implement a self-improvement loop?**

**Answer:** **Iterative refinement architecture (LangGraph)**: (1) **Graph structure**: ```Research → Draft → Review → {Accept: END, Revise: Draft}```. Three nodes: Researcher (gathers info), Drafter (writes report), Reviewer (evaluates quality). Conditional edge from Reviewer: if quality_score ≥ 8/10 → Accept → END. If score < 8 → Revise → Draft with feedback. (2) **Reviewer node**: A separate LLM call (or the same model with a different prompt) that evaluates the draft on specific criteria: factual accuracy (are claims supported by research?), completeness (all topics covered?), clarity (well-structured?), coherence (logical flow?). Returns: score (1-10) + specific feedback ("Section 3 lacks data to support the growth claim"). (3) **Feedback loop**: The Drafter receives: original instructions + research + previous draft + reviewer feedback. It revises specifically based on the feedback. Key: the feedback must be specific and actionable, not vague ("make it better"). (4) **Max iterations**: Limit to 3 revision cycles. After 3, accept the best draft (track quality scores per iteration). Diminishing returns after 2-3 iterations. (5) **Multi-reviewer**: Use 2-3 reviewers with different focuses (factual accuracy, writing style, completeness). The Drafter addresses all feedback in one revision. (6) **Specialization**: Separate research from writing. Researcher uses tools (web search, database). Drafter only writes based on research notes. This prevents the writer from hallucinating facts. (7) **Checkpointing**: Save each draft version. The user can request any version, not just the final one. Useful if over-revision removes good content.

---

**Q23: Your LangGraph agent handles 100 concurrent users. Each user has a separate conversation (thread). How does LangGraph manage state isolation?**

**Answer:** **Thread-based state isolation**: LangGraph uses `thread_id` in the config to isolate state: `config = {"configurable": {"thread_id": user_session_id}}`. Each thread has its own state stored in the checkpointer. (1) **Checkpointer backends**: (a) MemorySaver: in-memory dict keyed by thread_id. Fast but lost on restart. Good for development. (b) SqliteSaver: SQLite database, one row per checkpoint per thread. Persistent, single-machine. Good for small deployments. (c) PostgresSaver: PostgreSQL, scales horizontally. Production-grade. Supports concurrent writes from multiple server instances. (2) **State isolation guarantees**: Thread A's state is completely separate from Thread B's. The graph execution for each thread is independent. No cross-contamination. (3) **Concurrent execution**: Multiple threads can execute simultaneously on the same graph. The graph definition is stateless — only the state (stored per-thread in the checkpointer) varies. (4) **Scaling**: With PostgresSaver, multiple server instances can serve different threads. A load balancer routes requests, and any instance can resume any thread because state is in the shared database. (5) **Memory management**: Set a TTL on checkpoints — delete threads inactive for >24 hours. With 100 concurrent users and average 20 checkpoints per thread at 5KB each: 100 × 20 × 5KB = 10MB. PostgreSQL handles this easily. (6) **Thread metadata**: Store additional per-thread data: user_id, created_at, last_active. Enable listing active threads, cleaning up old threads, and associating threads with users. (7) **Cross-thread memory**: For shared knowledge (company policies, FAQs), use a separate shared state or vector database that all threads can read but none modify during execution.

---

**Q24: You're deciding between LangGraph, CrewAI, and AutoGen for building a multi-agent system. Compare them for a production customer support application.**

**Answer:** **LangGraph**: Best for: production systems requiring fine-grained control. Architecture: graph-based state machine where you explicitly define nodes, edges, and conditions. Pros: (1) Full control over agent flow — deterministic when needed, flexible when not. (2) Built-in persistence, human-in-the-loop, streaming. (3) LangSmith integration for observability. (4) Production-tested at scale. Cons: (1) More boilerplate to set up. (2) Steeper learning curve. (3) Opinionated about LangChain ecosystem. **CrewAI**: Best for: rapid prototyping of role-based multi-agent systems. Architecture: define agents with roles/goals/backstories, assign tasks, run crew. Pros: (1) Intuitive role-based abstraction ("Researcher agent", "Writer agent"). (2) Fast to prototype — working agent in 20 lines. (3) Built-in delegation between agents. Cons: (1) Less control over execution flow. (2) Limited persistence/checkpointing. (3) Harder to debug — agents interact in ways you can't fully predict. (4) Less production-ready. **AutoGen (Microsoft)**: Best for: research and conversational multi-agent scenarios. Architecture: agents chat with each other in a group chat. Pros: (1) Natural conversation-based agent interaction. (2) Code execution built-in. (3) Strong multi-agent debate/discussion. Cons: (1) Conversation-based routing can be unpredictable. (2) Complex production deployment. (3) Less structured than LangGraph. **For production customer support**: LangGraph. Reasons: (1) Customer support requires deterministic flows (greeting → identify issue → resolve → escalate if needed). LangGraph's state machine models this perfectly. (2) Human-in-the-loop for escalation is built-in. (3) Persistence across sessions is critical (customers come back). (4) Observability (LangSmith) for monitoring agent quality. Use CrewAI for prototyping the concept, then implement in LangGraph for production.

---

### RAG & Agentic RAG (Q25–Q30)

**Q25: Your RAG system has high retrieval recall (90%) but users complain about hallucinations. The LLM adds information not present in the retrieved documents. How do you eliminate this?**

**Answer:** **Problem**: The LLM is blending its parametric knowledge (from pretraining) with the retrieved context. It fills gaps in the retrieved documents with plausible-sounding but unverified information. **Solutions**: (1) **Strict grounding prompt**: "Answer ONLY based on the information provided in the context below. If the context doesn't contain enough information to answer the question completely, say 'Based on the available documents, I can only confirm [what IS in the context]. I don't have information about [what's missing].' DO NOT use any knowledge from your training data." (2) **Self-RAG architecture**: Train or prompt the model to generate reflection tokens: (a) `[Retrieve]`: should I retrieve more? (b) `[IsRel]`: is the retrieved doc relevant? (c) `[IsSup]`: is my response supported by the docs? (d) `[IsUse]`: is my response useful? The model self-monitors and flags unsupported claims. (3) **Citation enforcement**: Require inline citations: "Revenue grew 15% [Doc 2, p.3]." After generation, verify each citation: extract the cited text from the referenced document, check if the claim matches. Flag any claim without a citation. (4) **Post-generation verification**: Use a second LLM call as a "groundedness checker": "For each claim in this response, check if it's supported by the provided context. List unsupported claims." Remove or qualify unsupported claims. (5) **CRAG (Corrective RAG)**: After retrieval, evaluate document relevance. If documents are irrelevant → do web search or say "I don't know." If ambiguous → refine and retrieve again. If relevant → proceed with generation. (6) **Temperature = 0**: Minimize randomness in factual generation. (7) **Smaller, focused context**: Pass only the most relevant 2-3 chunks instead of 10. Less noise = fewer opportunities for the model to confuse retrieved and parametric knowledge.

---

**Q26: Your RAG system works well for factual questions but fails on questions requiring reasoning across multiple documents. "How did the company's strategy change between 2022 and 2024?" returns fragments from each year but doesn't synthesize. How do you fix this?**

**Answer:** **Problem**: Standard RAG retrieves chunks independently — it finds "2022 strategy: X" and "2024 strategy: Y" as separate chunks but doesn't reason about the relationship. **Solutions**: (1) **Multi-hop retrieval**: First retrieve chunks about 2022 strategy, then retrieve chunks about 2024 strategy, then pass both sets to the LLM with the explicit task: "Compare these two sets of documents and describe how the strategy changed." Two retrieval steps, targeted. (2) **Agentic RAG**: Use an agent that can make multiple retrieval calls iteratively. Agent flow: (a) Search "company strategy 2022" → read results, (b) Search "company strategy 2024" → read results, (c) Search "strategy changes announcements" → read results, (d) Synthesize all findings. The agent decides what to search based on what it's found so far. (3) **Document-level indexing**: Instead of chunking documents into 500-token pieces, create document-level summaries. When the query requires cross-document reasoning, retrieve full document summaries (not fragments). Two-stage: retrieve relevant document summaries → retrieve detailed chunks from those documents. (4) **Knowledge graph augmentation**: Build a knowledge graph from your documents: entities (company, strategies, years) connected by relationships (adopted, replaced, evolved). Query the graph: "What strategy entities are connected to 2022 and 2024?" This captures relationships that vector search misses. (5) **Query decomposition**: Decompose the query into sub-queries: "What was the strategy in 2022?", "What was the strategy in 2024?", "What were the key strategic changes announced between 2022-2024?" Retrieve for each sub-query, then synthesize. (6) **Long-context approach**: For document sets that fit in context, skip RAG entirely. Pass all relevant documents to a long-context model (Gemini 1.5 Pro, 1M tokens) and let it reason across the full text.

---

**Q27: You built a RAG system and need to evaluate it. Your boss asks "What's the accuracy?" Explain why accuracy is the wrong metric and what to use instead.**

**Answer:** **Why accuracy doesn't work for RAG**: (1) RAG generates free-form text, not classification labels. There's no single "correct answer" to compare against. (2) Two responses can be phrased completely differently but both be correct. (3) "Accuracy" doesn't distinguish between retrieval failures and generation failures. **Correct metrics (RAGAs framework)**: (1) **Faithfulness**: Does the response only contain information from the retrieved context? Score: fraction of claims in the response that are supported by the context. High faithfulness = low hallucination. This is the most important metric. (2) **Answer Relevancy**: Does the response actually answer the question? Measured by generating questions from the answer and checking if they match the original question. (3) **Context Precision**: Are the retrieved documents relevant? Fraction of retrieved docs that are actually relevant to the question. (4) **Context Recall**: Did retrieval find all relevant documents? Requires ground truth (labeled relevant docs). Measures if important information was missed. (5) **End-to-end metrics**: (a) **Human evaluation** (gold standard): Have domain experts rate responses 1-5 on helpfulness, accuracy, completeness. Expensive but most reliable. (b) **LLM-as-judge**: Use GPT-4o to rate (question, context, answer) tuples on a rubric. Correlates ~85% with human judges. Cost-effective at scale. **Evaluation setup**: Create a test set of 100-200 questions with: (a) the question, (b) labeled relevant documents, (c) reference answers (expert-written). Run RAGAs metrics on this set. Monitor these metrics in production (sample 1% of queries for automated evaluation). **Key insight**: Always evaluate retrieval and generation separately. A perfect generator can't help if retrieval fails, and perfect retrieval is wasted on a hallucinating generator.

---

**Q28: Your agentic RAG system makes 5-10 retrieval calls per query, making it 5× slower than simple RAG. Users want answers in under 3 seconds. How do you optimize?**

**Answer:** **Optimization strategies**: (1) **Speculative retrieval**: While the agent is reasoning about its first retrieval result, pre-fetch likely next queries. If the agent typically follows "find definition → find examples → find related concepts," prefetch "examples of X" and "concepts related to X" while it's processing the definition. (2) **Parallel retrieval**: If the agent determines it needs 3 searches upfront (via query decomposition), execute all 3 in parallel instead of sequentially. 3 searches × 200ms each = 600ms sequential, 200ms parallel. (3) **Cache retrieval results**: Many queries hit similar topics. Cache embedding → results mappings with TTL. Semantic cache: if a new query's embedding is >0.95 similar to a cached query, return cached results. (4) **Reduce retrieval calls**: Use query decomposition to plan all needed searches upfront (1 LLM call), then execute searches in parallel (1 round), then synthesize (1 LLM call). Total: 3 serial steps instead of 5-10 serial LLM+retrieval steps. (5) **Faster retrieval**: (a) Pre-compute and cache HNSW index in GPU memory. (b) Use quantized embeddings for faster similarity computation. (c) Pre-filter by metadata before vector search. (6) **Adaptive depth**: For simple queries, use single-hop RAG (1 retrieval, <1s). For complex queries, use agentic RAG. Classify query complexity first: simple factual → 1 retrieval, multi-hop reasoning → agentic. (7) **Streaming**: Start generating the answer after the first retrieval completes. As more retrievals complete, append information to the streaming response. The user sees progress immediately. (8) **Model speed**: Use a fast model (GPT-4o-mini, LLaMA 3.1 8B) for the agent's reasoning/planning steps. Only use the large model for final synthesis.

---

**Q29: Your RAG system for a legal firm needs to handle documents with strict access controls — junior lawyers shouldn't see partner-only documents. How do you implement document-level access control in RAG?**

**Answer:** **Architecture**: (1) **Metadata-based filtering**: Tag every document/chunk with access level metadata at ingestion: `{content: "...", access_level: "partner", department: "litigation", client_id: "C123"}`. At query time, filter before vector search: `filter = {"access_level": {"$in": user.allowed_levels}, "department": {"$in": user.departments}}`. The vector DB applies this filter BEFORE similarity search — restricted documents are never even considered. (2) **Vector DB support**: Qdrant, Weaviate, Pinecone all support metadata filtering. In Qdrant: `models.Filter(must=[models.FieldCondition(key="access_level", match=models.MatchAny(any=["associate", "public"]))])`. (3) **Multi-tenant architecture**: Option A: Separate collections per access level (simple but duplicates shared documents). Option B: Single collection with metadata filters (efficient, recommended). Option C: Row-level security at the database level. (4) **Authentication flow**: User authenticates → JWT contains roles/permissions → API gateway extracts permissions → RAG service constructs filters from permissions → vector DB query includes filters. The LLM never sees the permission logic. (5) **Critical: Filter at retrieval, not generation**: Never retrieve restricted documents and then tell the LLM "don't mention these." The LLM might leak information. Restricted documents should never reach the LLM context. (6) **Audit logging**: Log every document accessed: {user_id, document_id, access_level, query, timestamp}. Required for legal compliance. (7) **Client isolation**: For law firms, client matters must be isolated. A lawyer working on Client A's case shouldn't see Client B's documents, even if they have "partner" access. Add client_id to metadata filters. (8) **Testing**: Red-team the system — try to access partner documents as an associate through prompt injection, indirect queries, etc. Verify the filter is applied at the database level, not the application level.

---

**Q30: You're evaluating whether to use a standard RAG pipeline vs. fine-tuning the LLM on your domain documents. When should you choose each approach?**

**Answer:** **RAG advantages**: (1) **Dynamic knowledge**: Documents can be added/removed/updated without retraining. Essential for knowledge bases that change frequently (support docs, product info, news). (2) **Attribution**: Can cite sources — "According to [Document X]..." Critical for regulated industries. (3) **No training cost**: Just embed and index documents. Hours to set up vs. days/weeks for fine-tuning. (4) **Factual accuracy**: Answers are grounded in retrieved text, reducing hallucination. (5) **Scale**: Can handle millions of documents. Fine-tuning can't memorize millions of documents reliably. **Fine-tuning advantages**: (1) **Behavior/style**: Teaching the model HOW to respond (tone, format, reasoning style). RAG teaches WHAT to know, fine-tuning teaches HOW to behave. (2) **Latency**: No retrieval step. Single model call. Faster by 200-500ms. (3) **Internalized knowledge**: For stable, foundational domain knowledge (medical terminology, legal reasoning patterns), fine-tuning embeds it in the model weights. Always available without retrieval. (4) **Complex reasoning**: Fine-tuning can teach multi-step domain-specific reasoning patterns that RAG + prompting can't. **Use RAG when**: Knowledge changes frequently, you need source citations, you have a large document corpus, accuracy is critical. **Use fine-tuning when**: You need to change the model's behavior/style, domain knowledge is stable, latency is critical, the knowledge fits in training data. **Best answer: use both**: Fine-tune for behavior + domain reasoning, RAG for factual grounding. Example: Fine-tune the model to understand legal reasoning patterns and terminology, but use RAG to retrieve specific case law and statutes. This combination outperforms either alone.
