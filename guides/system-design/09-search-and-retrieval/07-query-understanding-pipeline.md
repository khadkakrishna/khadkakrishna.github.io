# Query Understanding Pipeline

> **TLDR:** The query understanding pipeline transforms a raw, ambiguous user query into a structured, enriched representation through spell correction, classification, expansion, entity recognition, and rewriting -- it is often the single biggest lever for improving search relevance.

## Description

The query understanding pipeline transforms a raw user query into a structured, enriched representation that the search engine can more effectively match against its index. Users type short, ambiguous queries with typos, abbreviations, and implicit intent. The pipeline normalizes, corrects, classifies, expands, and annotates the query before it reaches the retrieval and ranking stages. This pipeline is often the single biggest lever for improving search relevance because it ensures that the engine understands what the user actually wants, not just the literal text they typed.

The first stage is tokenization and normalization. The query is split into tokens, lowercased, and normalized (accent stripping, Unicode normalization, handling of special characters). This must match the analysis applied during indexing -- if the index lowercases terms but the query does not, matches will fail. Normalization seems trivial but is full of edge cases: CamelCase splitting, hyphen handling ("e-commerce" vs "ecommerce"), number normalization ("2024" vs "twenty twenty-four"), and handling of non-ASCII characters.

Spell correction is typically the next step. Misspelled queries are detected and corrected using edit-distance algorithms (Levenshtein distance), n-gram similarity, or neural models trained on query logs. The challenge is distinguishing genuine misspellings ("iphne" -> "iphone") from unusual but valid queries (a user searching for a person named "Iphne"). Query logs provide the language model for this: if "iphone" appears millions of times in the query log and "iphne" appears rarely, it is almost certainly a misspelling. Context-aware correction improves accuracy further: "new yrok times" is best corrected by considering the full phrase, not each word independently.

Query classification determines the intent behind the query. Is it navigational (the user wants a specific website: "facebook login"), informational (the user wants to learn: "how does photosynthesis work"), or transactional (the user wants to buy: "buy red nike shoes")? Each intent type requires a different retrieval strategy. Navigational queries should prioritize exact URL and title matches. Informational queries should prioritize comprehensive, authoritative content. Transactional queries should prioritize product pages with purchase capability.

Query expansion adds synonyms, related terms, and reformulations to improve recall. If a user searches for "laptop," expanding the query to include "notebook computer" ensures that relevant results using the synonym are not missed. Entity recognition and tagging identify named entities (brands, locations, product types) in the query so that retrieval can use structured matching on entity fields rather than raw text matching. Query rewriting decomposes complex queries into structured field queries: "red nike shoes size 10" might be rewritten as `color:red AND brand:nike AND category:shoes AND size:10`.

## Types / Categories

- **Rule-based pipeline**: Each stage (normalization, correction, expansion) is implemented as explicit rules and dictionaries. Simple, debuggable, and deterministic, but requires manual maintenance and does not adapt to new patterns.
- **Statistical/ML pipeline**: Uses models trained on query logs and click data for spell correction, classification, and expansion. Adapts to new patterns automatically but is less transparent and harder to debug.
- **Neural/LLM-based pipeline**: Uses language models (BERT, GPT) for query understanding, entity extraction, and rewriting. Highest quality but most computationally expensive. Increasingly used for semantic understanding.
- **Hybrid pipeline**: Combines rules for deterministic steps (normalization, tokenization) with ML models for probabilistic steps (spell correction, classification, expansion). This is the most common production approach.

## Key Concepts

- **Tokenization and normalization**: The query is split into tokens, lowercased, and normalized (accent stripping, Unicode normalization) to match the same processing applied during indexing. This is the foundation -- if normalization is wrong, everything downstream fails.

- **Spell correction**: Misspelled queries are detected and corrected using edit-distance algorithms, n-gram similarity, or neural models trained on query logs (e.g., "iphne" -> "iphone"). Good spell correction can recover 5-10% of queries that would otherwise return zero or poor results.

- **Query classification**: The query is classified by intent (navigational, informational, transactional) and domain (product, local, news), enabling intent-specific retrieval strategies. Classification determines which ranking model, index, and result format to use.

- **Query expansion**: Synonyms, related terms, and reformulations are added to the query to improve recall (e.g., "laptop" expands to include "notebook computer"). Expansion must be done carefully -- over-expansion adds noise and reduces precision.

- **Entity recognition and tagging**: Named entities (brands, locations, product types) are identified in the query and tagged so that retrieval can use structured matching on entity fields. This is critical for e-commerce search where "red nike shoes" should match brand, color, and category fields specifically.

- **Query rewriting**: The query is rewritten or decomposed for better retrieval, such as splitting "red nike shoes size 10" into structured field queries: color=red, brand=nike, category=shoes, size=10. This bridges the gap between natural language queries and structured index fields.

## Diagram

A raw query passes through normalization, spell correction, intent classification, entity tagging, expansion and rewriting before it reaches retrieval.

```mermaid
flowchart LR
    Raw["Raw query: red nikee shoes size 10"] --> Norm["Tokenize and normalize"]
    Norm --> Spell["Spell correction using query log"]
    Spell --> Intent["Intent classifier: transactional"]
    Intent --> NER["Entity tagging: color, brand, category, size"]
    NER --> Expand["Expansion: synonyms"]
    Expand --> Rewrite["Rewrite to structured query"]
    Rewrite --> Retrieval["Retrieval and ranking"]
    Logs[("Query logs")] -.-> Spell
    Logs -.-> Intent
```

## Sample Code

A rule-based query understanding pipeline that corrects typos using a query-log vocabulary, tags entities and emits a structured filter query.

```python
import difflib
import re

QUERY_LOG_VOCAB = {"nike": 9000, "adidas": 7000, "shoes": 12000, "red": 5000, "laptop": 8000}
BRANDS = {"nike", "adidas"}
COLORS = {"red", "blue", "black"}
SYNONYMS = {"shoes": ["sneakers", "footwear"], "laptop": ["notebook"]}

def normalize(q):
    return re.sub(r"[^\w\s]", " ", q.lower()).split()

def correct(token):
    if token in QUERY_LOG_VOCAB or token.isdigit():
        return token
    close = difflib.get_close_matches(token, QUERY_LOG_VOCAB, n=3, cutoff=0.8)
    # Among near matches prefer the most frequent query-log term (the language model)
    return max(close, key=QUERY_LOG_VOCAB.get) if close else token

def understand(raw):
    tokens = [correct(t) for t in normalize(raw)]
    q = {"must": [], "should": [], "intent": "informational"}
    for i, t in enumerate(tokens):
        if t in BRANDS:
            q["must"].append({"term": {"brand": t}})
        elif t in COLORS:
            q["must"].append({"term": {"color": t}})
        elif t == "size" and i + 1 < len(tokens) and tokens[i + 1].isdigit():
            q["must"].append({"term": {"size": int(tokens[i + 1])}})
        elif t in SYNONYMS:
            q["should"].append({"terms": {"title": [t, *SYNONYMS[t]]}})  # expansion only boosts recall
    if any(c["term"].get("brand") for c in q["must"] if "term" in c):
        q["intent"] = "transactional"
    return q

print(understand("red nikee shoes size 10"))
```

## Preserve a product identifier during normalization

A query contains ordinary words and a catalog code. Lowercasing everything destroys case-sensitive identifiers. Recognize the code before applying word normalization and compare against catalog conventions.

```python
import re
tokens = "Find Xb-42 Charger".split()
def normalize(t):
    return t if re.fullmatch(r"[A-Za-z]+-\d+", t) else t.casefold()
print([normalize(t) for t in tokens])
```

```text
['find', 'Xb-42', 'charger']
```

## Common Interview Questions

- What are the stages of a query understanding pipeline, and why is each necessary?
- How does spell correction work at scale, and how do you distinguish misspellings from valid queries?
- What is query classification, and how does it affect the retrieval strategy?
- How would you build a query expansion system using query logs?
- How does entity recognition improve e-commerce search?

## Real-World Examples

- **Google Search**: Has one of the most sophisticated query understanding pipelines in the world, using BERT and MUM for semantic understanding, extensive query logs for spell correction, and knowledge graph integration for entity recognition. Google's query understanding handles trillions of queries per year in hundreds of languages.
- **Amazon Search**: Uses a query understanding pipeline that identifies product attributes (brand, color, size, category) from natural language queries and maps them to structured product fields. This structured understanding is critical for faceted search and filter generation.
- **LinkedIn Search**: Built a machine learning-powered query understanding engine that classifies queries by entity type (person, company, job, skill), performs query expansion using a knowledge graph, and personalizes results based on the searcher's profile and network.

## Review questions

**1. Why keep the raw query around during parsing?**

Later stages may need original punctuation or capitalization to resolve an ambiguous parse.

**2. How do you test a synonym expansion?**

Measure whether it improves sparse queries without diluting exact identifier matches on a held-out set.

## Useful Links

- [Query Understanding at LinkedIn (LinkedIn Engineering)](https://engineering.linkedin.com/blog/2019/04/query-understanding-engine-powered-by-machine-learning)
- [Google Research -- Understanding Searches Better Than Ever Before (BERT)](https://blog.google/products/search/search-language-understanding-bert/)
- [Introduction to Information Retrieval -- Query Operations (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/query-term-proximity-1.html)
- [Airbnb -- Machine Learning-Powered Search Ranking](https://medium.com/airbnb-engineering/machine-learning-powered-search-ranking-of-airbnb-experiences-110b4b1a0789)
- [Elasticsearch -- Suggesters and Query DSL](https://www.elastic.co/guide/en/elasticsearch/reference/current/search-suggesters.html)
