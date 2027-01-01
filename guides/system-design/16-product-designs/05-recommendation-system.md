# A Recommendation System

> **TLDR:** A recommendation system surfaces personalized content by predicting what a user will find relevant based on their behavior and similar users' behavior, spanning offline model training, real-time feature serving, candidate generation, ranking, and feedback loops.

## Description

- Recommendation systems are among the most commercially valuable applications of machine learning. Netflix estimates their recommendation engine saves over $1 billion per year in reduced churn, and Amazon attributes a substantial portion of revenue to product recommendations.
- These systems work by predicting which items (movies, songs, products, posts) a user will engage with, based on their past behavior and the behavior of similar users.
- The architecture of a modern recommendation system follows a two-stage design: candidate generation and ranking.
- Candidate generation is a fast, coarse retrieval step that selects hundreds of potentially relevant items from a catalog of millions, using computationally cheap methods like collaborative filtering, content similarity, or approximate nearest neighbor search in embedding space.
- The ranking stage then applies a more expensive machine-learned model to score and order these candidates based on predicted engagement (click, watch, purchase, share).
- Collaborative filtering is the foundational technique. User-based collaborative filtering recommends items that similar users have liked ("users who watched Movie A also watched Movie B"), while item-based collaborative filtering recommends items similar to those the user has already engaged with.
- Matrix factorization (embedding users and items in the same vector space) provides a more scalable implementation that captures latent preferences without explicit similarity computation.
- Content-based filtering uses item attributes (genre, tags, text descriptions, visual features) to recommend similar items. This approach works well for new items that lack user interaction data (the cold start problem) and for niche interests where collaborative signals are sparse.
- Modern systems combine collaborative and content-based signals in hybrid models that leverage the strengths of both.
- The cold start problem affects both new users (no interaction history) and new items (no engagement data). Mitigations include using content features for new items, popularity-based fallbacks for new users, onboarding questionnaires, and exploration strategies that deliberately show diverse content.
- Without exploration, recommendation systems create filter bubbles -- they narrow the content shown to match existing preferences, reducing diversity and discovery.

**Commonly asked at:** Netflix, Spotify, Meta

## Types / Categories

- **Collaborative Filtering**: Recommends based on user-item interaction patterns; works best with rich interaction data but suffers from cold start.
- **Content-Based Filtering**: Recommends based on item attributes and user preference profiles; handles cold start for items but can be narrow.
- **Hybrid Systems**: Combine collaborative and content-based signals; most production systems use this approach.
- **Knowledge-Based**: Uses explicit user requirements and domain knowledge (e.g., a travel recommender asking about budget and preferences); useful when interaction data is sparse.
- **Deep Learning Models**: Neural networks (autoencoders, transformers, graph neural networks) that learn complex patterns from large-scale interaction data.

## Key Concepts

- **Collaborative filtering**: Recommending items based on the preferences of similar users (user-based) or the co-occurrence of items in user histories (item-based); often implemented via matrix factorization. Matrix factorization decomposes the user-item interaction matrix into lower-dimensional user and item embeddings. The dot product of a user embedding and an item embedding predicts the user's preference for that item. This scales better than explicit similarity computation.

- **Content-based filtering**: Using item attributes (genre, tags, text embeddings) to recommend items similar to those a user has already engaged with. Modern content-based systems use neural embeddings (transforming text, images, and metadata into dense vectors) that capture semantic similarity. These embeddings can be pre-computed and served via approximate nearest neighbor (ANN) search for low-latency retrieval.

- **Two-stage architecture**: A candidate generation stage (fast, coarse retrieval of hundreds of items) followed by a ranking stage (slower, precise model scoring) to balance relevance with latency. The candidate generation stage must be extremely fast (milliseconds) to scan millions of items, using pre-computed embeddings and ANN indexes. The ranking stage can afford more computation (tens of milliseconds) because it scores only hundreds of candidates.

- **Feature store**: A centralized system for computing, storing, and serving features (user activity, item metadata, real-time signals) consistently across training and inference. The feature store ensures that the features used during model training are identical to those used during online serving, preventing training-serving skew -- a common source of model degradation in production.

- **Cold start problem**: New users and new items lack interaction history; mitigated by using content features, popularity-based fallbacks, or onboarding questionnaires. For new users, the system can start with globally popular items and quickly adapt as the first few interactions provide signal. For new items, content features and editorial curation bootstrap recommendations until enough engagement data accumulates.

- **Feedback loops and exploration**: Recommendations influence user behavior, which in turn trains future models; without deliberate exploration (e.g., epsilon-greedy, Thompson sampling), the system narrows to a filter bubble. Exploration strategies deliberately show some items that the model is uncertain about, trading short-term engagement for long-term model improvement and content diversity. Multi-armed bandit algorithms formalize this exploration-exploitation tradeoff.

## Diagram

Offline training builds models and embeddings, while the online path generates candidates, ranks them with real-time features, and feeds user interactions back into the logs.

```mermaid
flowchart LR
    subgraph OFF["Offline"]
        LOGS["Interaction logs"] --> TRAIN["Model training"]
        LOGS --> FEATB["Feature pipeline"]
        TRAIN --> EMB["Item embeddings and ANN index"]
        TRAIN --> RANKM["Ranking model"]
    end
    subgraph ON["Online"]
        REQ["User request"] --> CAND["Candidate generation (ANN lookup)"]
        EMB --> CAND
        CAND --> RANK["Ranking model scoring"]
        FS["Feature store"] --> RANK
        RANKM --> RANK
        RANK --> RERANK["Business rules, diversity, dedup"]
        RERANK --> OUT["Top-N recommendations"]
    end
    FEATB --> FS
    OUT --> CLICK["User clicks, views, skips"]
    CLICK --> LOGS
```

## Sample Code

A two-stage recommender: dot-product candidate retrieval over item embeddings, then a simple re-rank with a diversity penalty.

```python
import numpy as np

rng = np.random.default_rng(0)
N_ITEMS, DIM = 10_000, 32
item_emb = rng.normal(size=(N_ITEMS, DIM)).astype(np.float32)
item_genre = rng.integers(0, 8, size=N_ITEMS)   # toy metadata used for diversity

def retrieve(user_vec: np.ndarray, seen: set[int], k: int = 200) -> np.ndarray:
    """Stage 1: cheap candidate generation. Production would use an ANN index (FAISS, ScaNN)."""
    scores = item_emb @ user_vec
    scores[list(seen)] = -np.inf               # never recommend already-seen items
    top = np.argpartition(-scores, k)[:k]      # O(n) top-k without a full sort
    return top[np.argsort(-scores[top])]

def rerank(cands: np.ndarray, user_vec: np.ndarray, n: int = 10,
           genre_penalty: float = 0.5) -> list[int]:
    """Stage 2: greedy re-rank (MMR-style) that penalizes repeated genres."""
    base = item_emb[cands] @ user_vec
    picked, genre_count = [], {}
    remaining = list(range(len(cands)))
    while remaining and len(picked) < n:
        best = max(remaining, key=lambda i: base[i]
                   - genre_penalty * genre_count.get(item_genre[cands[i]], 0))
        remaining.remove(best)
        g = item_genre[cands[best]]
        genre_count[g] = genre_count.get(g, 0) + 1
        picked.append(int(cands[best]))
    return picked

user = rng.normal(size=DIM).astype(np.float32)
print(rerank(retrieve(user, seen={1, 2, 3}), user))
```

## Measure diversity after reranking

A ranker places three items by one creator first. Limit exposure to one per creator in the first slate. Compare total predicted score with distinct creators before deciding whether the constraint helps users.

```python
ranked = [(99, "a"), (98, "a"), (97, "a"), (93, "b"), (90, "c")]
chosen = {}
for score, creator in ranked:
    chosen.setdefault(creator, score)
print(sum(s for s, c in ranked[:3]), sum(chosen.values()))
```

```text
294 282
```

## Common Interview Questions

- Design a recommendation system for a video streaming platform. Walk through the candidate generation and ranking stages.
- How do you handle the cold start problem for a new user who has no interaction history?
- Explain collaborative filtering vs. content-based filtering. What are the strengths and weaknesses of each?
- How do you prevent filter bubbles and ensure diversity in recommendations?
- Describe how you would implement a real-time feature store for a recommendation system. What features would you include?

## Real-World Examples

- **Netflix**: Operates a sophisticated two-stage recommendation system with multiple candidate generators (collaborative filtering, content similarity, trending) and a neural ranking model, driving 80% of content consumption through recommendations.
- **Spotify**: Uses collaborative filtering for Discover Weekly and content-based analysis (audio features, NLP on playlists) for Radio, processing billions of listening events to generate personalized playlists.
- **YouTube**: Published their deep neural network recommendation architecture, using a two-tower model for candidate generation and a deep ranking model that considers hundreds of user and video features.

## Review questions

**1. What did the policy exchange?**

Eleven score units for exposure to three creators instead of one. Offline scores alone cannot establish user benefit.

**2. What if the candidate pool has only one creator?**

Retrieve more diverse candidates or relax the cap under an explicit fallback rule.

## Useful Links

- [Netflix Tech Blog -- System Architectures for Personalization and Recommendation](https://netflixtechblog.com/system-architectures-for-personalization-and-recommendation-e081aa94b5d8)
- [Google Research -- Deep Neural Networks for YouTube Recommendations](https://research.google/pubs/pub45530/)
- [Spotify Engineering -- How Discover Weekly Works](https://engineering.atspotify.com/)
- [Wikipedia -- Recommender system](https://en.wikipedia.org/wiki/Recommender_system)
- [James Le -- The 4 Recommendation Engines That Can Predict Your Movie Tastes (Towards Data Science)](https://towardsdatascience.com/the-4-recommendation-engines-that-can-predict-your-movie-tastes-bbec857b8223)
