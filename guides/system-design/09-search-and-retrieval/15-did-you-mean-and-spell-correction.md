# Did-You-Mean and Spell Correction (asked in: Google, Microsoft)

> **TLDR:** "Did you mean" spell correction detects misspelled queries and suggests corrected alternatives, preventing zero-result pages and dramatically improving search experience by combining edit-distance algorithms with language models trained on query logs.

## Description

- Spell correction is one of the most impactful features in a search system. Studies show that 10-15% of web search queries contain misspellings, and without correction, these queries often return zero or irrelevant results.
- A "did you mean" system intercepts misspelled queries and either suggests a corrected alternative or automatically rewrites the query. It can reduce zero-result rates by 30% or more.
- The theoretical foundation is the noisy channel model from information theory: the user intended to type a correct query q, but it was "corrupted" into a misspelled version m through their keyboard or uncertain spelling.
- To find the best correction, the system maximizes P(q) * P(m|q), combining a language model (query frequency from logs) with an error model (typo probability based on common patterns like adjacent key hits, transpositions, and phonetic confusion).
- Candidate generation finds all dictionary words within edit distance 1 or 2 using Levenshtein distance, where an edit is an insertion, deletion, substitution, or transposition. Edit distance 1 covers about 80% of real misspellings, and edit distance 2 covers about 95%.
- The SymSpell algorithm accelerates candidate generation by precomputing all delete variations at index time, enabling extremely fast lookup. Phonetic algorithms (Soundex, Metaphone) catch errors where the user knows the pronunciation but not the spelling.
- Candidates are ranked using combined language model and error model scores. Modern systems go beyond single-word correction to consider the entire query phrase for context-aware corrections.
- Context-aware correction recognizes that "new yrok times" is better corrected as "new york times" by considering the full phrase, using phrase-level language models or neural sequence-to-sequence models.
- The triggering logic -- deciding when to show "Did you mean" versus automatically correcting -- uses signals like result count, query frequency in logs, edit distance to the best candidate, and historical click-through data.
- Getting the trigger wrong is costly in both directions: false positives annoy users by "correcting" valid queries, while false negatives leave users stranded with no results.

## Types / Categories

- **Isolated Word Correction**: Corrects each word independently using edit distance and dictionary lookup; simple but misses context.
- **Context-Aware / Phrase Correction**: Considers the full query phrase to correct words based on surrounding context; uses n-gram or neural language models.
- **Phonetic Correction**: Uses sound-based matching (Soundex, Metaphone, Double Metaphone) to catch errors where the user knows the pronunciation but not the spelling.
- **Real-Time / Query-Log-Based Correction**: Uses query logs as the vocabulary and frequency source, adapting to domain-specific terminology and user behavior.
- **Neural Spell Correction**: Uses sequence-to-sequence models to learn query correction end-to-end from pairs of misspelled and corrected queries.

## Key Concepts

- **Edit distance (Levenshtein)**: The minimum number of single-character insertions, deletions, or substitutions needed to transform one string into another. Candidates within edit distance 1-2 are potential corrections. The standard dynamic programming algorithm runs in O(m*n) time, but optimized approaches like SymSpell precompute delete variants for O(1) lookup.

- **Noisy channel model**: Models spell correction as a transmission problem: the user intended query q but "transmitted" a misspelled version m through a noisy channel. The best correction maximizes P(q) * P(m|q), combining a language model (query frequency) with an error model (typo probability). This principled framework has been the backbone of spell correction since the 1990s.

- **Query log mining**: Real user query logs provide the vocabulary of valid queries and their frequencies, serving as the language model for ranking correction candidates. This approach naturally adapts to domain-specific terms, brand names, and emerging vocabulary that would not appear in a standard dictionary.

- **N-gram and phonetic similarity**: Beyond character-level edit distance, n-gram overlap (trigram similarity) and phonetic encoding (Soundex, Metaphone, Double Metaphone) catch errors that edit distance misses, like transpositions and phonetic misspellings (e.g., "filosofy" for "philosophy").

- **Context-aware correction**: Multi-word queries benefit from context. "New yrok times" is better corrected by considering the full phrase than by correcting each word independently. Phrase-level language models or neural sequence-to-sequence models capture these inter-word dependencies.

- **Triggering logic**: The system must decide when to show "Did you mean" versus automatically correcting. Signals include result count for the original query, query frequency in logs, edit distance to the best candidate, and user click behavior on suggestions. Auto-correction is appropriate when confidence is very high; otherwise, showing a suggestion preserves user agency.

- **SymSpell algorithm**: A fast spell correction approach that precomputes all words within a given delete distance at index time. At query time, it generates deletes of the input word and looks them up, achieving orders-of-magnitude speedup over traditional edit-distance computation against the entire dictionary.

## Diagram

Candidates within a small edit distance are generated from a query-log dictionary, ranked by the noisy channel score, and the trigger logic decides whether to auto-correct, suggest, or leave the query alone.

```mermaid
flowchart TD
    Q["Query: new yrok times"] --> Known{"All terms known and results returned?"}
    Known -->|"yes"| Keep["Keep query as typed"]
    Known -->|"no"| Cand["Candidate generation: edit distance 1 to 2, SymSpell deletes"]
    Cand --> Rank["Rank by P(q) times P(m given q)"]
    Rank --> Conf{"Confidence"}
    Conf -->|"very high"| Auto["Auto-correct and show original link"]
    Conf -->|"medium"| Dym["Show: Did you mean new york times"]
    Conf -->|"low"| Keep
    Logs[("Query log frequencies")] -.-> Rank
```

## Sample Code

A SymSpell-style corrector that precomputes delete variants, then ranks candidates by query-log frequency among those with the smallest edit distance.

```python
from collections import defaultdict
from itertools import combinations

FREQ = {"york": 900, "yolk": 40, "new": 5000, "times": 3000, "time": 4000}  # query-log counts

def deletes(word, max_d=1):
    out = {word}
    for d in range(1, max_d + 1):
        for idx in combinations(range(len(word)), d):
            out.add("".join(c for i, c in enumerate(word) if i not in idx))
    return out

# Index time: map every delete variant to the dictionary words that can produce it
delete_index = defaultdict(set)
for w in FREQ:
    for v in deletes(w):
        delete_index[v].add(w)

def edit_distance(a, b):
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[-1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1]

def correct(word):
    if word in FREQ:
        return word
    # Query time: look up the input's deletes instead of scanning the whole dictionary
    cands = {w for v in deletes(word) for w in delete_index.get(v, ())}
    cands = [w for w in cands if edit_distance(word, w) <= 2]
    # Noisy channel: prefer lower edit distance (error model), then higher frequency (language model)
    return min(cands, key=lambda w: (edit_distance(word, w), -FREQ[w])) if cands else word

print(" ".join(correct(w) for w in "new yrok tims".split()))
```

## Keep rare valid words intact

An exact product name can be less common than a nearby word. Preserve recognized terms before frequency ranking. This toy candidate set allows one substitution and equal lengths only.

```python
words = {"cat": 500, "cot": 5}
for q in ["cot", "cut"]:
    near = [w for w in words if len(w) == len(q) and sum(a != b for a, b in zip(w, q)) == 1]
    print(q if q in words else max(near, key=words.get, default=q))
```

```text
cot
cat
```

## Common Interview Questions

- How would you design a spell correction system that handles millions of queries per second?
- How does the noisy channel model work for spell correction, and what are its components?
- How would you decide whether to auto-correct a query or show a "Did you mean" suggestion?
- How would you handle spell correction for multi-word queries where context matters?
- How would you keep the spell correction vocabulary up to date as new terms emerge?

## Real-World Examples

- **Google Search**: Processes billions of queries and auto-corrects or suggests corrections for a significant fraction, using deep learning models trained on query logs with hundreds of billions of query pairs. Google's system handles 100+ languages.
- **Elasticsearch Suggesters**: Provides built-in term and phrase suggesters that use edit distance and n-gram analysis to suggest corrections, widely used in enterprise search applications.
- **Amazon Product Search**: Uses domain-specific spell correction trained on product catalog terms and shopping query logs, so it can correct brand names and product-specific vocabulary that standard dictionaries do not contain.

## Review questions

**1. Why could cut still be wrong?**

The dictionary is incomplete. A frequent alternative is weak evidence without context.

**2. What edits would find a missing letter?**

Allow insertion and deletion when generating candidates and validate the final edit distance.

## Useful Links

- [Peter Norvig -- How to Write a Spelling Corrector](https://norvig.com/spell-correct.html)
- [Introduction to Information Retrieval -- Spelling Correction (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/spelling-correction-1.html)
- [Google -- How Spell Check Works in Search](https://blog.google/products/search/how-google-autocomplete-works-search/)
- [Elasticsearch -- Suggesters (Term and Phrase Suggester)](https://www.elastic.co/guide/en/elasticsearch/reference/current/search-suggesters.html)
- [SymSpell -- Symmetric Delete Spelling Correction Algorithm](https://github.com/wolfgarbe/SymSpell)
