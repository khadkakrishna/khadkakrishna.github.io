---
layout: post
title: "How Transformers predict the next token"
subtitle: "Trace one prediction through a decoder, toggle the attention mask, and calculate what a longer prompt costs in memory."
date: 2026-08-10 10:45:13 -0400
tags: deeplearning nlp machinelearning transformers python
excerpt: "How can a Transformer train on an entire sentence without seeing the answer? A four-token example connects causal attention, NumPy, and the KV cache."
---

Give a language model `Paris is in` and it might predict `France`. During training, though, **`France` can already be in the input**. The GPU processes all four positions together. What stops the model from reading the answer?

The same rule that prevents cheating during training also lets a server reuse work when you generate a thousand more tokens. To see why, we'll follow the prediction at `in` through a decoder, [remove the mask](#mask), [test the result in NumPy](#numpy), and [size the cache](#memory).

## Four predictions in one pass

Assume each word is one token and the period is another. Real tokenizers can split words into smaller pieces and include whitespace. For this example, we shift the sentence by one position to get the training targets.

```text
Input       Paris    is    in      France
Target      is       in    France  .
```

Each input position produces a score, or **logit**, for every token in the vocabulary. A softmax turns those scores into probabilities. The training loss at `in` is the negative log probability assigned to `France`. Raising that probability from 0.1 to 0.8 cuts the loss at this position from about 2.30 to 0.22 using natural logs.

All four targets are known during training. We can compute their losses together as long as each position can read only itself and earlier positions. This is **causal self-attention**. At generation time we have only the prompt. We choose a token from the last position's distribution, append it, and run another step.

### Which Transformer are we tracing?

The [original Transformer](https://arxiv.org/abs/1706.03762) translated sentences. Its encoder read the source sentence in both directions. Its decoder used causal attention over the translation so far, plus **cross-attention** to read the encoder's output. In cross-attention, queries come from the decoder and keys and values come from the encoder.

[BERT](https://arxiv.org/abs/1810.04805) uses an encoder. If you're classifying the word `bank` in “the bank of the river,” the words on the right are useful evidence. A **decoder-only** model like [LLaMA](https://arxiv.org/abs/2302.13971) puts the prompt and completion in one sequence. That's the design we'll follow here.

## Inside a decoder block

An embedding lookup turns each token ID into a learned vector. Stack the vectors into a matrix `X` with one row per position and one column per feature. With four tokens and a model width of 512, that's a `4 × 512` matrix. Each block takes a matrix of this shape and returns another of the same shape.

![A pre-normalized decoder block. The input follows a direct path through two additions. A parallel branch normalizes it and applies causal attention before the first addition. A second branch normalizes the result and applies a feed-forward network before the second addition.]({{ '/img/transformers/decoder.svg' | relative_url }})
{: .transformer-diagram }

Follow the two paths in the diagram. The direct path carries the running representation forward. Each branch computes an update that gets added back to it. These **residual connections** also give gradients a direct route through a deep stack.

- **Attention mixes positions.** The row at `in` can pick up information from `Paris` even though `is` sits between them.
- **The feed-forward network mixes features within a row.** The same weights act on every position independently. A common design expands the vector, applies a nonlinear activation or gate, then projects back to the model width.

The diagram uses **pre-normalization**. Each branch first normalizes the features of each token to control their scale. LLaMA uses RMSNorm here. The 2017 architecture applied LayerNorm after each residual addition.

After the last block, a final normalization and linear projection turn the row at `in` into vocabulary logits. That's where the model gets a score for `France`. The attention weights we'll calculate next answer a different question.

## What does one attention head read?

For one head, three learned projections of the normalized input produce a **query** for each position, a **key** to match against, and a **value** to contribute to the result. At `in`, we need one query and a collection of key–value pairs.

For example, multiply the normalized `4 × 512` matrix by a `512 × 64` query matrix. The result, `Q`, contains four queries with 64 features each. Two other matrices produce `K` and `V` in the same way. The width of each key, written `dₖ`, is 64 in this example.

```text
scores  = Q Kᵀ / √dₖ
weights = softmax(scores + mask)    # across keys
output  = weights V
```

The dot product measures how well a query matches a key. Softmax exponentiates each score and divides by the sum of those exponentials across the row. The resulting weights sum to one. The value controls what gets copied into the weighted sum. Two positions can have identical keys and contribute entirely different vectors.

**Why divide by √dₖ?** Suppose the query and key components are independent, each with mean zero and variance one. Adding up 64 products gives a dot product with variance 64 and standard deviation 8. Dividing by 8 brings the standard deviation back to 1. Otherwise, a wide head can push softmax toward a single winner early in training, leaving very small gradients.

### Where word order enters

The mask tells `in` which positions are in the past. The dot product also needs a way to distinguish distances. The original Transformer added sinusoidal position vectors to token embeddings. [Rotary position embeddings (RoPE)](https://arxiv.org/abs/2104.09864) rotate pairs of query and key coordinates before the dot product.

Imagine one pair rotating 10° per step. Positions 2 and 5 get rotations of 20° and 50°. Move both forward one step and the rotations become 30° and 60°. The difference stays 30°. That's how a rotation based on absolute position can make the match sensitive to **relative distance**. Different coordinate pairs use different rotation rates.

## What happens if we remove the mask? {#mask}

Let's use two-dimensional vectors small enough to check by hand. These are invented numbers for one head after projection and position handling. They illustrate the calculation and don't measure a trained model.

Take the query at `in` to be `[√2, 0]`. Dot it with the four keys below and divide by `√2`. That leaves just the first coordinate of each key.

| Token | Key | Value | Score |
| --- | --- | --- | ---: |
| Paris | [2, 0] | [1, 0] | 2 |
| is | [0, 1] | [0, 1] | 0 |
| in | [0, 0] | [0, 2] | 0 |
| France | [3, 1] | [−1, 0] | 3 |
{: .transformer-table }

The highest score belongs to the answer. A causal mask adds zero to allowed scores and negative infinity to future scores **before softmax**. That changes the row from `[2, 0, 0, 3]` to `[2, 0, 0, −∞]`. Since exp(−∞) is zero, the future token contributes nothing to the numerator or the denominator.

{% include attention-matrix.html %}

Read across the **in** row. With the mask on, the weight on `Paris` is `e² / (e² + 1 + 1) ≈ 0.787`. The other two visible positions each get about 0.107. Multiply each value vector by its weight and add.

```text
0.787 × [1, 0] + 0.107 × [0, 1] + 0.107 × [0, 2]
≈ [0.787, 0.320]    # using unrounded weights
```

Remove the mask and `France` takes 68.1% of the weight. Its value has a negative first coordinate, so the first coordinate of the output flips sign. Even if its value were all zeros, including its score in the denominator would still shrink every other contribution. **Zeroing future weights after softmax without renormalizing leaks information.**

Notice that the last row stays the same in both views. There are no future keys to hide for that query. This is a useful check when debugging a single attention layer with fixed inputs.

### From one head to many

With eight heads of width 64, each head gets its own set of projections and computes its own `4 × 4` attention matrix. Each produces a `4 × 64` result. Concatenate those results along the feature axis and you have `4 × 512` again. A learned output projection mixes the heads before the residual addition.

That 78.7% weight on `Paris` describes one path through one head. It says nothing directly about the probability of generating `France`. To get that probability we still need the other heads, the residual path, the remaining layers, and the final vocabulary projection.

## Implement and test causal attention in NumPy {#numpy}

This example starts with the projected vectors. It handles a single sequence and a single head. The `offset` counts how many earlier tokens are already in the cache. Leave it at zero for a full sequence.

```python
import numpy as np

def attention(q, k, v, *, causal=True, offset=0):
    scores = q @ k.T / np.sqrt(q.shape[-1])
    if causal:
        query_pos = offset + np.arange(len(q))[:, None]
        key_pos = np.arange(len(k))[None, :]
        scores = np.where(key_pos <= query_pos, scores, -np.inf)

    # Subtracting a row constant preserves softmax and avoids overflow.
    exp = np.exp(scores - scores.max(axis=-1, keepdims=True))
    weights = exp / exp.sum(axis=-1, keepdims=True)
    return weights @ v, weights

# Rows correspond to Paris, is, in, France.
q = np.array([[1, 0], [0, 1], [np.sqrt(2), 0], [1, 1]])
k = np.array([[2, 0], [0, 1], [0, 0], [3, 1]])
v = np.array([[1, 0], [0, 1], [0, 2], [-1, 0]])

out, weights = attention(q, k, v)
leaky, _ = attention(q, k, v, causal=False)
print(weights[2].round(3))  # [0.787 0.107 0.107 0.   ]
print(out[2].round(3))      # [0.787 0.32 ]
print(leaky[2].round(3))    # [-0.431  0.102]
```

A row sum of one checks the arithmetic. A stronger test checks the **direction of information flow**. Change the future key and value, then verify that every earlier output stays the same.

```python
np.testing.assert_allclose(weights.sum(axis=-1), 1)
assert np.all(np.triu(weights, k=1) == 0)

other_k, other_v = k.copy(), v.copy()
other_k[-1] = [100, 100]
other_v[-1] = [999, 999]
changed, _ = attention(q, other_k, other_v)
np.testing.assert_allclose(changed[:3], out[:3])
```

When adapting this to batched multi-head inputs shaped `[batch, heads, tokens, width]`, use `k.swapaxes(-1, -2)`. NumPy's `.T` reverses **all** axes. Also check that every query you evaluate has at least one visible key. An entirely masked row would subtract negative infinity from itself and produce NaNs.

## Why a key–value (KV) cache works {#cache}

The previous test gives us a way to reason about inference. Appending `France` cannot change the earlier rows in a causal layer. The feed-forward network and normalization operate one row at a time, so they preserve that property. Repeat the argument through the stack and the old keys and values remain valid **at every layer** for the same prefix and positions.

![Prefill computes keys and values for Paris, is and in, then predicts France. The next decode step reuses those three cached pairs, appends the pair for France and predicts a period.]({{ '/img/transformers/cache.svg' | relative_url }})
{: .transformer-diagram }

**Prefill** processes the whole prompt. For `Paris is in`, the server stores three key–value pairs per KV head per layer and uses the final row to predict `France`.

**Decode** processes `France` at the next step. Its query reads the three stored keys and its own new key. It combines the corresponding values and the model can now predict the period. Old queries can be discarded because the new row uses only its own query. The [Hugging Face caching guide](https://huggingface.co/docs/transformers/en/cache_explanation) shows how these tensors grow.

### A cache bug that passes the row-sum test

With one new query and four keys, the scores have shape `1 × 4`. A naive lower triangle starting at the top left would allow only `Paris`. The query actually sits at position 3, counting from zero, so all four keys are legal. That's why the NumPy function adds an offset.

```python
# Three cached positions, one new query, all four keys and values.
step, _ = attention(q[3:], k, v, offset=3)
np.testing.assert_allclose(step, out[3:])
```

This gives you a regression test for a real decoder too. With dropout off, compare the last logits from a full forward pass to the logits from prefilling the prefix and decoding the last token. Allow for floating-point differences. If they disagree, check the mask alignment and the position indices used by RoPE.

## How much memory does a long prompt cost? {#memory}

For a dense, uncompressed cache with equal key and value widths, count the elements stored per token, then multiply by sequence length.

```text
bytes per token = 2 × layers × KV heads × head width × bytes per element
cache bytes     = bytes per token × total cached tokens
```

The first factor of two pays for both keys and values. Take a model with 32 layers, 32 query heads, 8 KV heads, width 128 per head, and 2 bytes per element (BF16). Each new token costs `2 × 32 × 8 × 128 × 2 = 131,072` bytes, or **128 KiB**.

| Tokens | 8 KV heads | 32 KV heads |
| ---: | ---: | ---: |
| 2,048 | 256 MiB | 1 GiB |
| 8,192 | 1 GiB | 4 GiB |
| 32,768 | 4 GiB | 16 GiB |
{: .transformer-table }

At 8,192 tokens each, 16 concurrent requests need **16 GiB** for the eight-head cache alone, assuming no shared prefixes. That's before model weights, temporary buffers, or allocation overhead. This is why a model that fits on one GPU can run out of memory as soon as several users send long prompts.

### Which optimization helps?

- **When cache capacity limits concurrency**, [grouped-query attention (GQA)](https://arxiv.org/abs/2305.13245) lets groups of query heads share keys and values. In the example, four query heads share one KV head. This accounts for the fourfold difference between columns. The model architecture determines how many KV heads you have.
- **When processing the prompt is expensive**, [FlashAttention](https://arxiv.org/abs/2205.14135) computes attention in tiles and keeps a running softmax normalization. It avoids writing the full attention matrix to GPU high-bandwidth memory. Dense attention still evaluates a quadratic number of token pairs.
- **When each successive token gets slower**, remember that caching saves recomputation, but the new query still reads a growing history. With full causal attention, doubling the prefix roughly doubles the number of keys each decode query has to compare against.

The distinction shows up in measurements. Record **time to first token** and **time per subsequent token** separately, then vary prompt length while holding batch size and output length fixed. The first measurement includes prompt processing and any queueing. The second helps isolate the cost of repeated decode steps. A single tokens-per-second number can hide which part needs work.

## Try it yourself

Change the cache test to process the last **two** queries together with `offset=2`. The first should see three keys and the second should see four. Compare the result with `out[2:]`. This small experiment catches a mask that accidentally lets every new query read the entire chunk.

For a visual walk through the original encoder and decoder, see Jay Alammar's [The Illustrated Transformer](https://jalammar.github.io/illustrated-transformer/). To build the full model in PyTorch, follow Harvard NLP's [The Annotated Transformer](https://nlp.seas.harvard.edu/annotated-transformer/). My [Transformer internals study guide]({{ '/guides/ai-engineering/week-2-deep-learning-architectures-transformers/' | relative_url }}) has more exercises on multi-head attention, position encoding, and inference.
