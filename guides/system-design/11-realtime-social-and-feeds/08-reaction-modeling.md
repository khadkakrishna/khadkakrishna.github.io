# Reaction Modeling

> **TLDR:** Reaction modeling defines how likes, emoji responses, and other lightweight interactions are stored, deduplicated, counted, and served at scale -- handling some of the highest-throughput write operations on social platforms.

## Description

- Reactions (likes, hearts, thumbs-up, emoji responses) are among the highest-throughput write operations in social platforms, with viral posts receiving millions of reactions in minutes.
- Every user expects accurate, up-to-date counts with their own reaction state reflected instantly.
- The fundamental data model is a tuple of (user_id, content_id, reaction_type, created_at), with the composite key (user_id, content_id, reaction_type) enforcing one reaction per type per user.
- Platforms vary in reaction constraints: Instagram allows only one like per item, Slack permits one reaction per emoji type, and Facebook offers mutually exclusive options (Like/Love/Haha/Wow/Sad/Angry) where selecting one replaces any previous reaction.
- Aggregate counters are essential for performance -- running COUNT queries against the reactions table for every post render would be prohibitively expensive at scale.
- Systems maintain denormalized counters (a separate table or cache entry per content_id and reaction_type), updated atomically with Redis HINCRBY and periodically persisted to a durable store.
- Toggle semantics add complexity: tapping like on already-liked content should remove the reaction, requiring idempotent toggle operations that handle network retries and duplicate requests without double-toggling.
- Write amplification is a key concern because each reaction may trigger counter increments, notification sends, feed re-ranking, and analytics updates.
- Most systems write the reaction record and counter update synchronously while handling notifications, feed re-ranking, and analytics asynchronously via an event queue.

## Types / Categories

- **Binary reactions** -- Simple like/unlike with a single boolean state. Used by platforms like Instagram and early Twitter. The simplest to model: one row per (user_id, content_id) with no type field needed.
- **Enum reactions** -- A fixed set of mutually exclusive reaction types (e.g., Facebook's Like, Love, Haha, Wow, Sad, Angry). The user selects exactly one, and changing to a different type replaces the previous one. Requires the schema to store the selected type and update counters for both the old and new types atomically.
- **Emoji reactions** -- An open-ended set of reactions drawn from the Unicode emoji palette (e.g., Slack, Discord). Any emoji can be used, so the system cannot pre-define the set of types. Counters are stored per (content_id, emoji) pair, and the UI groups reactions by emoji with a count.
- **Custom reactions** -- Platform-specific reaction images or animations (e.g., Slack custom emoji, Twitch emotes). These require a registry of custom reaction assets and namespacing to avoid collisions across organizations or servers.
- **Weighted reactions** -- Reactions that carry different signal strengths (e.g., a "Super Like" on Tinder or "boost" on some platforms). The weight affects ranking algorithms differently than a standard like.

## Key Concepts

- **Reaction record** -- A tuple of (user_id, content_id, reaction_type, created_at); the composite key (user_id, content_id, reaction_type) enforces one reaction per type per user. In databases that support it, this is implemented as a UNIQUE constraint or a primary key on the composite columns. The created_at timestamp enables features like "who liked this first" and time-based analytics.
- **Aggregate counters** -- Maintain a denormalized count per (content_id, reaction_type) in a separate table or cache to avoid COUNT queries at read time. These counters must be updated atomically with the reaction write to prevent drift. In practice, many systems accept eventual consistency on the counters (updating them asynchronously) because exact real-time accuracy is less important than low write latency for the user's reaction action.
- **Toggle semantics** -- Reacting again with the same type removes the reaction (unlike/un-heart); the system must support idempotent toggle in the face of retries. A common pattern is to use a conditional upsert: if the reaction exists, delete it and decrement the counter; if it does not, insert it and increment the counter. Wrapping this in a transaction or using compare-and-swap prevents double-toggling from concurrent requests.
- **Multiple reaction types** -- Facebook's reactions (Like, Love, Haha, Wow, Sad, Angry) extend the boolean like to an enum; the schema must handle arbitrary types without schema changes. Using a VARCHAR or enum column for the reaction type, combined with a composite unique key, provides flexibility. For open-ended emoji reactions, the type column stores the emoji codepoint or a custom emoji identifier.
- **Write amplification** -- Each reaction increments a counter, updates the reaction table, and may trigger a notification and a feed re-rank; batch or async processing reduces latency. The synchronous path should be as lean as possible (write the reaction, update the counter), with all side effects published to an event stream for asynchronous consumers to process.
- **Read-heavy optimization** -- Cache aggregate counts in Redis; invalidate or increment atomically on each reaction event. For a post detail view, the API needs to return both the aggregate counts and whether the current user has reacted (and with which type). This "has-reacted" check is a point lookup on the reactions table by (user_id, content_id), which should be indexed. Some systems cache the user's reaction state alongside the aggregate counts to avoid the extra lookup.
- **Anti-abuse and rate limiting** -- Automated bots can flood reactions to inflate engagement metrics. Rate limiting per user (e.g., max 100 reactions per minute), CAPTCHA challenges on suspicious patterns, and anomaly detection on reaction velocity help maintain data integrity.

## Diagram

A reaction request is written idempotently with its counter update on the synchronous path, while notifications, ranking, and analytics are handled asynchronously.

```mermaid
sequenceDiagram
    participant U as User
    participant API as Reaction API
    participant DB as Reactions table
    participant RC as Redis counters
    participant Q as Event queue
    participant W as Async workers
    U->>API: POST react(post, LIKE)
    API->>DB: INSERT ... ON CONFLICT DO NOTHING
    alt row inserted
        API->>RC: HINCRBY counts:post LIKE 1
    else already reacted (toggle)
        API->>DB: DELETE row
        API->>RC: HINCRBY counts:post LIKE -1
    end
    API-->>U: new counts and my reaction
    API->>Q: reaction_changed event
    Q->>W: notify author, re-rank, analytics
```

## Sample Code

Schema and a toggle operation that deletes-or-inserts atomically, so a retried request cannot corrupt the stored reaction.

```sql
CREATE TABLE reactions (
    user_id    BIGINT      NOT NULL,
    content_id BIGINT      NOT NULL,
    type       TEXT        NOT NULL,           -- 'like', 'love', 'haha', ...
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, content_id, type)    -- one reaction per type per user
);
-- "Who reacted to this post?" in newest-first order
CREATE INDEX idx_reactions_content ON reactions (content_id, created_at DESC);

CREATE TABLE reaction_counts (
    content_id BIGINT NOT NULL,
    type       TEXT   NOT NULL,
    count      BIGINT NOT NULL DEFAULT 0,
    PRIMARY KEY (content_id, type)
);

-- Toggle: delete if present, otherwise insert; counter changes in the same statement
WITH removed AS (
    DELETE FROM reactions
    WHERE user_id = :uid AND content_id = :cid AND type = :type
    RETURNING 1
), added AS (
    INSERT INTO reactions (user_id, content_id, type)
    SELECT :uid, :cid, :type
    WHERE NOT EXISTS (SELECT 1 FROM removed)
    RETURNING 1
)
INSERT INTO reaction_counts (content_id, type, count)
VALUES (:cid, :type, CASE WHEN EXISTS (SELECT 1 FROM added) THEN 1 ELSE -1 END)
ON CONFLICT (content_id, type)
DO UPDATE SET count = reaction_counts.count + EXCLUDED.count;
```

## Switch reactions without double counting

A user can hold one current reaction per post. Treat a change as replacement and derive totals from the latest state. A retry of the same selection then leaves the counts unchanged.

```python
from collections import Counter
state = {}
for user, kind in [("a", "like"), ("b", "like"), ("a", "love"), ("a", "love")]:
    state[user] = kind
print(Counter(state.values()))
```

```text
Counter({'love': 1, 'like': 1})
```

## Common Interview Questions

- How would you design the reactions system to handle a viral post receiving 10 million likes in 5 minutes without counter drift?
- What is the trade-off between maintaining aggregate counters synchronously vs. asynchronously, and when would you choose each?
- How do you implement toggle semantics that are idempotent across network retries and concurrent requests from multiple devices?
- How would you extend a binary like system to support Facebook-style enum reactions with minimal migration effort?
- How do you efficiently query "did the current user react to this post" for a feed of 50 posts in a single API call?

## Real-World Examples

- **Facebook/Meta** -- Launched Reactions in 2016, extending the binary like to six options. Their system handles billions of reactions daily using TAO (their graph store) for reaction records and Memcache for aggregate counters. The reaction type influences News Feed ranking -- a "Love" carries more weight than a "Like."
- **Slack** -- Supports open-ended emoji reactions on messages, including custom workspace emoji. Multiple users can react with the same emoji, and the UI shows grouped counts. Their system must handle reactions across millions of workspaces with different custom emoji sets.
- **Discord** -- Combines Slack-style emoji reactions with high-throughput requirements from large servers. Reactions on messages in popular servers can spike dramatically during events, requiring careful rate limiting and counter caching.

## Review questions

**1. How does an incremental counter handle the switch?**

Decrement the old kind and increment the new kind atomically with the state change.

**2. What if events arrive late?**

Compare a revision per user and post so a delayed like cannot replace a newer love.

## Useful Links

- [Meta Engineering -- Under the Hood: Building Reactions](https://engineering.fb.com/2016/02/24/android/reactions/)
- [Slack Engineering -- Custom Emoji and Reactions](https://slack.engineering/)
- [Redis HINCRBY Command](https://redis.io/commands/hincrby/)
- [Discord Engineering -- How Discord Handles Reactions](https://discord.com/blog)
