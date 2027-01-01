# Matching and Recommendation Algorithms

> **TLDR:** Matching and recommendation systems pair users with items by predicting relevance or compatibility, using techniques ranging from collaborative filtering and content-based methods to deep learning and real-time contextual signals -- powering everything from Netflix suggestions to Tinder match-making.

## Description

- Matching and recommendation algorithms are the engine behind personalized digital experiences. Every time Netflix suggests a movie, Spotify creates a Discover Weekly playlist, Amazon recommends a product, or Tinder presents a potential match, a recommendation system is predicting which items (or people) a user is most likely to find relevant.
- These systems must operate at massive scale -- Netflix has over 200 million subscribers, each seeing a personalized homepage generated from a catalog of thousands of titles -- and they must do so in real time, within the few hundred milliseconds a user is willing to wait.
- Collaborative filtering (CF) recommends items based on the behavior of similar users or the co-occurrence patterns of items. If users A and B have liked many of the same movies, and user A liked a movie that user B has not yet seen, that movie is a good recommendation for user B.
- CF can be user-based (find similar users, recommend their favorites) or item-based (find items similar to what the user has liked). Matrix factorization techniques like SVD and ALS decompose the user-item interaction matrix into low-dimensional latent factor vectors, enabling the model to generalize beyond direct co-occurrence.
- Content-based filtering represents items and users as feature vectors (genre, price, keywords, demographics) and recommends items whose features match the user's profile. It works well for new items but can create filter bubbles by only recommending items similar to what the user has already consumed.
- Modern production systems use a hybrid, multi-stage architecture. The first stage is candidate generation: a fast, approximate retrieval step that narrows millions of items down to hundreds or low thousands of candidates, often implemented as approximate nearest neighbor (ANN) search using the two-tower model architecture.
- The second stage is ranking: a more precise but computationally expensive model (often a deep neural network) scores each candidate using rich features -- user history, item metadata, contextual signals (time of day, device type, location), and real-time behavioral signals. The top-ranked items are then presented to the user.
- A critical challenge is the exploration-exploitation trade-off. Exploitation means showing items the model is confident the user will like; exploration means surfacing new, diverse, or under-exposed items to learn more about the user's preferences.
- Without exploration, the system converges to a narrow set of "safe" recommendations and never discovers new interests. Techniques include epsilon-greedy, Thompson sampling, and contextual bandits.
- Feedback loops are another fundamental challenge. Recommendations influence what users interact with, and those interactions become the training data for the next model iteration, creating a self-reinforcing cycle that leads to popularity bias and filter bubbles.
- Mitigation strategies include diversity constraints in the ranking stage, periodic injection of random or underexposed items, and causal inference techniques that debias the training data.

## Types / Categories

- **Collaborative Filtering (CF)** -- recommends based on user-item interaction patterns; works without item features but suffers from the cold-start problem for new users and items. Subtypes include user-based CF, item-based CF, and matrix factorization (SVD, ALS).
- **Content-Based Filtering** -- recommends items whose features match the user's profile; handles new items well but can create filter bubbles and requires good feature engineering.
- **Hybrid Systems** -- combine CF and content-based signals, often in a multi-stage pipeline (candidate generation + ranking); the dominant architecture in production systems.
- **Knowledge-Based / Rule-Based** -- uses explicit domain rules and constraints (e.g., "don't recommend pork to a user who marked halal dietary preference"); often used as a filter layer on top of ML-based recommendations.
- **Session-Based / Sequential** -- models the user's intent within a single session using sequence models (RNNs, Transformers); useful for e-commerce where purchase intent evolves within a browsing session.
- **Graph-Based** -- models users and items as nodes in a graph, with edges representing interactions; uses graph neural networks or random walks (e.g., Pinterest PinSage) to generate recommendations based on graph structure.

## Key Concepts

- **Collaborative filtering** -- recommend items liked by similar users (user-based CF) or items similar to what the user has liked (item-based CF); matrix factorization (SVD, ALS) is the classic implementation. The key advantage is that CF requires no item features -- it works purely from interaction patterns -- but it suffers from the cold-start problem for new users (no history) and new items (no interactions).
- **Content-based filtering** -- represent items and users as feature vectors (genre, price, keywords) and rank by cosine similarity or a learned scoring function. Content-based methods handle the new-item cold start well because they rely on item metadata rather than interaction history, but they tend to recommend items that are very similar to what the user has already consumed.
- **Hybrid approaches** -- combine collaborative and content-based signals, often with a two-stage architecture: a fast candidate generator (ANN retrieval) followed by a precise re-ranker (neural model). The candidate generator ensures recall (finding relevant items in a huge catalog), while the re-ranker ensures precision (ordering the candidates by predicted relevance).
- **Two-tower model** -- encode users and items into embedding vectors with separate neural networks; at serving time, retrieve the nearest item embeddings to the user embedding using approximate nearest neighbor (ANN) search. The two-tower architecture decouples user and item encoding, enabling the item embeddings to be precomputed and indexed for fast retrieval, while the user embedding is computed in real time from the latest behavioral signals.
- **Exploration vs. exploitation** -- balance showing items the model is confident the user will like (exploit) with surfacing new or under-exposed items to learn more (explore); techniques include epsilon-greedy, Thompson sampling, and contextual bandits. Without exploration, the system stagnates and fails to adapt to evolving user preferences.
- **Feedback loops** -- recommendations influence what users interact with, which in turn trains the next model; without mitigation, this creates filter bubbles and popularity bias. The training data is not independently generated -- it is shaped by the previous model's decisions -- which introduces confounding that must be addressed through techniques like inverse propensity scoring or causal inference.
- **Cold-start problem** -- new users have no interaction history, and new items have no engagement data, making it impossible for CF-based methods to generate good recommendations. Solutions include falling back to content-based features, using onboarding surveys to bootstrap user preferences, and leveraging contextual signals (location, device, time) as proxies for preference.

## Diagram

A two-stage recommender narrows millions of items to a few hundred candidates with embedding retrieval, then ranks, filters, and adds exploration before serving.

```mermaid
flowchart LR
    U["User + context"] --> UT["User tower: embedding"]
    ITEMS[("Item catalog: millions")] --> IT["Item tower: precomputed embeddings"]
    IT --> ANN["ANN index"]
    UT --> ANN
    ANN --> CG["Candidates: ~500"]
    CG --> SEEN["Seen / eligibility filter"]
    SEEN --> RANK["Ranker model: pCTR, pMatch"]
    RANK --> EXP["Re-rank: diversity + exploration"]
    EXP --> FEED["Top-N served"]
    FEED --> LOG["Impressions + feedback"]
    LOG -.-> UT
    LOG -.-> RANK
```

## Sample Code

A small two-stage recommender: cosine-similarity candidate retrieval, seen filtering, a re-ranking score, and epsilon-greedy exploration.

```python
import numpy as np

rng = np.random.default_rng(7)
n_items, dim = 10_000, 32
item_emb = rng.normal(size=(n_items, dim))
item_emb /= np.linalg.norm(item_emb, axis=1, keepdims=True)  # unit norm -> dot = cosine
item_popularity = rng.random(n_items)

def recommend(user_emb, seen, k=10, n_candidates=200, epsilon=0.1):
    user_emb = user_emb / np.linalg.norm(user_emb)
    # Stage 1: candidate generation (brute force here; ANN such as HNSW/FAISS in production)
    sims = item_emb @ user_emb
    sims[list(seen)] = -np.inf                       # seen filtering before ranking
    cand = np.argpartition(-sims, n_candidates)[:n_candidates]
    # Stage 2: precise ranker, a blend of relevance and popularity stands in for a neural model
    score = 0.8 * sims[cand] + 0.2 * item_popularity[cand]
    ranked = cand[np.argsort(-score)]
    # Exploration: with probability epsilon, swap a slot for a random candidate
    picks = list(ranked[:k])
    for slot in range(k):
        if rng.random() < epsilon:
            picks[slot] = int(rng.choice(cand))
    return list(dict.fromkeys(int(i) for i in picks))  # dedupe, keep order

user = rng.normal(size=dim)
print(recommend(user, seen={1, 2, 3}))
```

## Show why greedy assignment can fail

Two requests compete for two providers. Serving the first request with its nearest provider leaves an expensive match for the second. Enumerate all assignments as a tiny correctness oracle for an optimizer.

```python
from itertools import permutations
cost = [[1, 2], [2, 20]]
for match in permutations(range(2)):
    print(match, sum(cost[i][j] for i, j in enumerate(match)))
```

```text
(0, 1) 21
(1, 0) 4
```

## Common Interview Questions

- Design a recommendation system for a video streaming platform like Netflix. Walk through the full architecture from candidate generation to ranking.
- How would you handle the cold-start problem for a new user who has just signed up with no interaction history?
- Explain the two-tower model architecture and how ANN search is used for candidate retrieval at serving time.
- How do you prevent filter bubbles and popularity bias in a recommendation system?
- Compare collaborative filtering and content-based filtering -- what are the strengths and weaknesses of each, and how would you combine them?

## Real-World Examples

- **Netflix** -- uses a multi-stage recommendation pipeline with collaborative filtering (matrix factorization) for candidate generation and deep neural networks for ranking, personalized to each user's viewing history, ratings, and contextual signals like time of day and device type.
- **Spotify (Discover Weekly)** -- combines collaborative filtering (analyzing listening patterns across 500+ million users) with content-based analysis (audio features extracted by convolutional neural networks) to generate a personalized 30-song playlist every Monday.
- **Pinterest (PinSage)** -- uses a graph neural network operating on a bipartite graph of users and pins (billions of nodes) to generate pin embeddings for recommendation, demonstrating the graph-based approach to recommendation at massive scale.

## Review questions

**1. How much does the global solution save?**

The greedy choice costs 21. Swapping providers costs four and saves 17 units.

**2. Why avoid enumeration at production scale?**

The number of assignments grows factorially. Use a matching algorithm over a bounded candidate graph.

## Useful Links

- [Netflix Tech Blog -- Recommendation Algorithms](https://netflixtechblog.com/netflix-recommendations-beyond-the-5-stars-part-1-55838468f429)
- [Google -- Deep Neural Networks for YouTube Recommendations (paper)](https://research.google/pubs/pub45530/)
- [Wikipedia -- Recommender System](https://en.wikipedia.org/wiki/Recommender_system)
- [Meta Engineering -- Embedding-Based Retrieval in Facebook Search](https://engineering.fb.com/2020/07/29/open-source/embedding-based-retrieval/)
- [Spotify Engineering -- Discover Weekly](https://engineering.atspotify.com/)
