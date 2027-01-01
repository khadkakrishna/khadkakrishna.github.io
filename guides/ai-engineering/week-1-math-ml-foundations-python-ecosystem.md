# Week 1 — Math, ML Foundations & Python Ecosystem

> **Goal:** Build the linear algebra, calculus, probability and Python/PyTorch skills that every later week (Transformers, fine-tuning, agents) quietly depends on.

## How to use this week

**Daily structure:** 8 hours split across reading (2h), hands-on coding (2h), a lab (1h), a build project (2h) and review (1h). The schedule tables are the plan; the **key concepts** under each day are the minimum you should be able to explain on a whiteboard; the **worked examples** are small, runnable starting points for the coding blocks.

**Prerequisites:** comfortable Python, basic NumPy, high-school calculus. A GPU is helpful for Day 7 but everything else runs on a laptop CPU.

**Outcomes by the end of the week:**
- Explain SVD, eigen-decomposition and low-rank approximation, and connect them to PCA and LoRA.
- Derive backprop for a small MLP by hand and implement SGD, momentum and Adam from scratch.
- Reason fluently about cross-entropy, KL divergence, perplexity and calibration.
- Build leakage-free scikit-learn pipelines and evaluate imbalanced classifiers properly.
- Write a production-style PyTorch training loop (AMP, gradient accumulation, clipping, checkpointing).

This week is part of the [6-week AI engineering plan](6-week-study%20plan.md); next up is [Week 2 — Transformers](week-2-deep-learning-architectures-transformers.md).

```mermaid
flowchart LR
    A["Day 1: Linear algebra"] --> B["Day 2: Calculus and optimisers"]
    B --> C["Day 3: Probability and information theory"]
    C --> D["Day 4: Python ML ecosystem"]
    D --> E["Day 5: Classical ML and evaluation"]
    B --> F["Day 6: Neural nets and backprop"]
    E --> F
    F --> G["Day 7: PyTorch training loop"]
```

---

## Day 1 — Linear Algebra Deep Dive

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Read 3Blue1Brown linear algebra series notes + MIT OCW 18.06 Lecture 1-2 (vectors, linear combinations, span) |
| **Hour 2** | 📖 Core Reading | Study matrix operations: multiplication, transpose, inverse, determinant — geometric intuition from Immersive Math Ch 1-4 |
| **Hour 3** | 💻 Hands-on Coding | Implement basic matrix operations from scratch in NumPy: multiplication, transpose, inverse, determinant |
| **Hour 4** | 💻 Hands-on Coding | Implement eigenvalue decomposition and verify against `np.linalg.eig`; visualise eigenvectors as directions that don't change under transformation |
| **Hour 5** | 💻 Hands-on Lab | Full SVD implementation: derive from scratch, implement using NumPy, apply to MNIST dimensionality reduction |
| **Hour 6** | 🔨 Build Project | Implement PCA from scratch using SVD; visualise 2D projections of MNIST digits; compare with `sklearn.decomposition.PCA` |
| **Hour 7** | 🔨 Build Project | Implement a toy LoRA update with low-rank matrices: create W₀ (frozen), compute W₀ + BA where B∈ℝ^{d×r}, A∈ℝ^{r×k}; verify rank-r approximation |
| **Hour 8** | 📝 Review & Notes | Create Anki cards for: SVD formula, eigenvalue definition, L1/L2/Frobenius norms, rank, null space; write summary notes |

### Day 1 key concepts

**A matrix is a linear map.** `y = Wx` sends every input vector to an output vector, and every linear map is a rotation, then an axis-aligned stretch, then another rotation. That sentence is the SVD: `W = U Σ Vᵀ`, where `Vᵀ` rotates the input into a convenient basis, `Σ` (non-negative singular values on the diagonal) scales each axis, and `U` rotates into the output space. Once you see matrices this way, rank, null space and conditioning become geometric rather than algebraic.

- **Rank** is the number of non-zero singular values, i.e. the number of independent directions the map preserves. Everything in the **null space** gets squashed to zero, so that information can't be recovered.
- **Eigenvectors** are directions that a *square* matrix only scales (`Av = λv`). For symmetric matrices such as covariance matrices they are orthogonal, and eigen-decomposition and SVD coincide. SVD is the general tool: it exists for any rectangular matrix, which is why ML code uses it.
- **Condition number** (`σ_max / σ_min`) measures how much a small input error can be amplified. Ill-conditioned matrices are why you should call `np.linalg.solve` rather than computing an explicit inverse.

**PCA is SVD of centred data.** If `X` (n × d) is mean-centred, the right singular vectors `V` are the principal directions and `σᵢ² / (n − 1)` are the variances along them. Forgetting to centre is the classic bug: the first component then mostly points at the mean.

**Low-rank approximation is why LoRA works.** The Eckart–Young theorem says keeping the top-k singular triplets gives the best rank-k approximation in Frobenius (and spectral) norm. LoRA bets that the *update* a fine-tune needs, `ΔW`, is approximately low rank, so it trains `ΔW = BA` with `B ∈ ℝ^{d×r}`, `A ∈ ℝ^{r×k}` and `r ≪ min(d, k)`. Parameters drop from `d·k` to `r(d + k)`. LoRA initialises `B = 0` so the adapted model starts identical to the base model.

**Norms and products you will meet everywhere:**

| Concept | Definition | Where it shows up |
|---------|-----------|-------------------|
| L1 norm | `Σ abs(wᵢ)` | Lasso; encourages exact zeros (sparsity) |
| L2 norm | `√Σwᵢ²` | Weight decay, gradient-norm clipping |
| Frobenius norm | `√Σᵢⱼ Wᵢⱼ²` | Matrix reconstruction error, Eckart–Young |
| Matrix multiply | `(AB)ᵢⱼ = Σₖ AᵢₖBₖⱼ` | Every linear layer, attention scores `QKᵀ` |
| Hadamard product | `(A ⊙ B)ᵢⱼ = AᵢⱼBᵢⱼ` | Gates (LSTM, SwiGLU), dropout masks, ReLU backward |

**Pitfalls:** confusing eigenvalues with singular values for non-symmetric matrices; reading PCA components as "features" (they are linear mixtures); assuming high variance means high importance for a downstream label (it often doesn't).

### Day 1 worked example

PCA via SVD, a rank-k reconstruction, and the parameter count of a LoRA update.

```python
import numpy as np

rng = np.random.default_rng(0)
X = rng.normal(size=(200, 5)) @ rng.normal(size=(5, 50))   # rank-5 data living in 50-D
X += 0.01 * rng.normal(size=X.shape)                       # a little noise

# PCA via SVD: centre first, otherwise PC1 just points at the mean
Xc = X - X.mean(axis=0)
U, S, Vt = np.linalg.svd(Xc, full_matrices=False)
explained = S**2 / np.sum(S**2)
print(f"variance explained by top 5 PCs: {explained[:5].sum():.4f}")

Z = Xc @ Vt[:2].T                  # 2-D projection (the PCA "scores")
print("projection shape:", Z.shape)

# Eckart-Young: the best rank-k approximation keeps the top-k singular triplets
k = 5
Xk = (U[:, :k] * S[:k]) @ Vt[:k]
print(f"relative Frobenius error, rank 5: {np.linalg.norm(Xc - Xk) / np.linalg.norm(Xc):.1e}")

# LoRA-style low-rank update: W = W0 + B @ A
d, kdim, r = 512, 512, 8
B = rng.normal(size=(d, r))        # (LoRA starts B at zero; pretend training moved it)
A = rng.normal(scale=0.01, size=(r, kdim))
dW = B @ A
print("rank of update:", np.linalg.matrix_rank(dW))
print("trainable params full vs LoRA:", d * kdim, d * r + r * kdim)
```

```text
variance explained by top 5 PCs: 1.0000
projection shape: (200, 2)
relative Frobenius error, rank 5: 4.3e-03
rank of update: 8
trainable params full vs LoRA: 262144 8192
```

The remaining error is just the injected noise: five singular values carry the signal, which is exactly what a sharp "elbow" in a scree plot looks like.

### Topics Covered
- Scalars, vectors, matrices, tensors — notation and core operations
- Matrix multiplication, transpose, inverse, determinant — geometric intuition
- Rank, null space, column space
- Eigenvalues, eigenvectors, diagonalisation
- SVD (Singular Value Decomposition) — full derivation, applications in PCA, LSA, recommendation systems
- Low-rank approximations — why they matter for LoRA fine-tuning
- Norms: L1, L2, Frobenius — uses in regularisation
- Hadamard product vs. matrix multiply — where each appears in deep learning

### Resources
- [3Blue1Brown — Essence of Linear Algebra (YouTube)](https://www.youtube.com/playlist?list=PLZHQObOWTQDPD3MizzM2xVFitgF8hE_ab) — Start here for geometric intuition
- [MIT OCW 18.06 — Gilbert Strang](https://ocw.mit.edu/courses/18-06-linear-algebra-spring-2010/) — Rigorous treatment
- [The Matrix Cookbook](https://www.math.uwaterloo.ca/~hwolkowi/matrixcookbook.pdf) — Reference for identities and derivatives
- [Immersive Math — Interactive Linear Algebra](https://immersivemath.com/ila/index.html) — Interactive visualisations
- [Deep Learning Book Ch 2 — Linear Algebra](https://www.deeplearningbook.org/contents/linear_algebra.html) — ML-focused treatment

### Checkpoint ✅
- [ ] Can derive SVD decomposition and explain what U, Σ, V^T represent geometrically
- [ ] Implemented PCA from scratch and visualised MNIST in 2D
- [ ] Understand why low-rank approximation is the key idea behind LoRA
- [ ] Created 10+ Anki cards

---

## Day 2 — Calculus, Optimisation & Automatic Differentiation

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Khan Academy multivariable calculus: partial derivatives, gradients, Jacobians, Hessians |
| **Hour 2** | 📖 Core Reading | CS231n optimisation notes: SGD, Momentum, Adam — intuitions and update rules; read Adam paper sections 1-3 |
| **Hour 3** | 💻 Hands-on Coding | Implement forward and backward pass for a simple 2-layer network on paper, then in NumPy — manual chain rule |
| **Hour 4** | 💻 Hands-on Coding | Implement SGD with momentum from scratch: `v = μ*v - lr*grad; w += v`; visualise convergence on Rosenbrock function |
| **Hour 5** | 💻 Hands-on Lab | Implement Adam from scratch: first/second moment estimates, bias correction, epsilon for stability; compare convergence curves |
| **Hour 6** | 🔨 Build Project | Build a mini autograd engine: forward mode vs reverse mode (backprop); trace computational graph for `y = x1*x2 + sin(x1)` |
| **Hour 7** | 🔨 Build Project | Implement learning rate schedules (cosine annealing, warm-up + cosine decay); plot LR curves; train toy network with each schedule and compare |
| **Hour 8** | 📝 Review & Notes | Create Anki cards for: chain rule on computational graphs, Adam update rule, gradient clipping formulas; summarise when to use each optimiser |

### Day 2 key concepts

**Gradients point uphill; training walks downhill.** For a scalar loss `L(w)`, the gradient `∇L` is the direction of steepest increase. The Jacobian generalises this to vector outputs, and the Hessian (second derivatives) describes curvature. Curvature is what makes optimisation hard: in a long narrow valley (high condition number) plain gradient descent zig-zags across the valley walls and crawls along the floor.

**Backprop is reverse-mode automatic differentiation.** A network is a computational graph of simple ops. The chain rule says the gradient of the loss with respect to any node is the sum, over all paths to the loss, of the products of local derivatives. Reverse mode computes this for *all* parameters in one backward sweep, at roughly the cost of a couple of forward passes, which is why it wins when there is one scalar output and millions of inputs. Forward mode is the opposite: cheap when there are few inputs and many outputs (for example Jacobian-vector products). The price of reverse mode is memory, because the forward activations must be kept for the backward pass.

**Optimisers, as a progression of fixes:**

| Optimiser | Update idea | Problem it fixes | Cost |
|-----------|-------------|------------------|------|
| SGD | `w -= lr · g` | baseline | no extra state |
| Momentum | velocity `v = μv − lr·g; w += v` | zig-zag in ravines; noisy gradients | 1 buffer per param |
| RMSProp | divide by running RMS of `g` | parameters with very different gradient scales | 1 buffer |
| Adam | momentum + RMS scaling + bias correction | both of the above | 2 buffers (`m`, `v`) |
| AdamW | Adam with weight decay applied directly to `w` | L2 penalty in Adam gets distorted by the adaptive scale | 2 buffers |

Adam's **bias correction** (`m̂ = m / (1 − β₁ᵗ)`) exists because `m` and `v` start at zero and would otherwise underestimate the moments for the first few hundred steps. Even with it, the second-moment estimate is noisy early on, which is one reason Transformers use **learning-rate warm-up**.

**Schedules and clipping.** Warm-up (linear ramp over the first few hundred to few thousand steps) then cosine decay is the default for Transformers. **Gradient-norm clipping** rescales the whole gradient vector when `‖g‖₂ > max_norm` (direction preserved); value clipping clips each element independently (direction changes), so norm clipping is the usual choice. In LLM training, clipping turns rare loss spikes from fatal into survivable.

**High-dimensional landscapes:** true local minima are less of a problem than saddle points and flat regions. Momentum and noise from mini-batches help escape them.

### Day 2 worked example

Momentum and Adam from scratch on the Rosenbrock function, plus a finite-difference gradient check (always verify hand-written gradients this way).

```python
import numpy as np

def rosenbrock(p):
    x, y = p
    return (1 - x)**2 + 100 * (y - x**2)**2

def grad(p):
    x, y = p
    return np.array([-2 * (1 - x) - 400 * x * (y - x**2), 200 * (y - x**2)])

def sgd_momentum(p, lr=1e-3, mu=0.9, steps=5000):
    v = np.zeros_like(p)
    for _ in range(steps):
        v = mu * v - lr * grad(p)
        p = p + v
    return p

def adam(p, lr=1e-2, b1=0.9, b2=0.999, eps=1e-8, steps=5000):
    m = np.zeros_like(p); v = np.zeros_like(p)
    for t in range(1, steps + 1):
        g = grad(p)
        m = b1 * m + (1 - b1) * g          # first moment (momentum)
        v = b2 * v + (1 - b2) * g * g      # second moment (per-parameter scale)
        m_hat = m / (1 - b1**t)            # bias correction: m, v start at 0
        v_hat = v / (1 - b2**t)
        p = p - lr * m_hat / (np.sqrt(v_hat) + eps)
    return p

start = np.array([-1.5, 2.0])
for name, fn in [("momentum", sgd_momentum), ("adam", adam)]:
    p = fn(start.copy())
    print(f"{name:8s} -> {p.round(3)}  loss={rosenbrock(p):.2e}")

# Central finite differences: error should be tiny (around 1e-8 here)
p = np.array([0.3, -0.7]); h = 1e-6
num = np.array([(rosenbrock(p + h*e) - rosenbrock(p - h*e)) / (2*h) for e in np.eye(2)])
print(f"max grad error: {np.abs(num - grad(p)).max():.1e}")
```

```text
momentum -> [1. 1.]  loss=1.99e-19
adam     -> [1. 1.]  loss=1.68e-17
max grad error: 9.9e-09
```

Try plain SGD with the same `lr` and step count: it ends around `(0.92, 0.84)`, still crawling along the curved valley floor. That slow progress along a ravine is exactly what momentum was invented to fix.

### Topics Covered
- Partial derivatives, gradients, Jacobians, Hessians
- Chain rule — computational graph view, manual backprop on a toy network
- Gradient descent variants: SGD, Momentum, RMSProp, Adam, AdamW
- Learning rate schedules: constant, step decay, cosine annealing, warm-up + cosine decay
- Convex vs. non-convex optimisation — saddle points, local minima in high dimensions
- Why Adam works: adaptive per-parameter rates, bias correction, eps sensitivity
- Gradient clipping — norm clipping vs. value clipping for LLM training stability
- Automatic differentiation: forward mode vs. reverse mode (backprop)

### Resources
- [Khan Academy — Multivariable Calculus](https://www.khanacademy.org/math/multivariable-calculus) — Solid calculus foundation
- [CS231n — Optimization Notes](https://cs231n.github.io/optimization-1/) — Neural network optimisation context
- [Why Momentum Really Works — distill.pub](https://distill.pub/2017/momentum/) — Beautiful interactive explanation
- [Adam Paper — Kingma & Ba](https://arxiv.org/abs/1412.6980) — Original paper, very readable
- [Andrej Karpathy — micrograd (YouTube)](https://www.youtube.com/watch?v=VMj-3S1tku0) — Build autograd from scratch
- [CS231n Backpropagation Notes](https://cs231n.github.io/optimization-2/) — Backprop explained clearly

### Checkpoint ✅
- [ ] Can manually compute gradients through a computational graph with chain rule
- [ ] Implemented SGD, Momentum, and Adam from scratch and compared convergence
- [ ] Understand the difference between forward-mode and reverse-mode autodiff
- [ ] Can explain why gradient clipping is critical for LLM training

---

## Day 3 — Probability, Statistics & Information Theory

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Seeing Theory interactive chapters 1-3: probability distributions, Bayes' theorem, conditional probability |
| **Hour 2** | 📖 Core Reading | Bishop PRML Ch 1-2: MLE vs MAP derivation, connection to cross-entropy and L2 regularisation; Information Theory basics from MacKay Ch 2 |
| **Hour 3** | 💻 Hands-on Coding | Implement MLE and MAP for Gaussian parameters from scratch; show how MAP with Gaussian prior = Ridge regression |
| **Hour 4** | 💻 Hands-on Coding | Implement KL divergence: `KL(P||Q) = Σ P(x) log(P(x)/Q(x))`; demonstrate asymmetry; prove non-negativity numerically |
| **Hour 5** | 💻 Hands-on Lab | Compute perplexity for GPT-2 outputs on different text domains; compare perplexity across domains (news, code, poetry) |
| **Hour 6** | 🔨 Build Project | Build calibration analysis toolkit: plot reliability diagrams, compute Expected Calibration Error (ECE) for a classification model |
| **Hour 7** | 🔨 Build Project | Implement temperature scaling from scratch as post-hoc calibration; show before/after calibration curves; implement Platt scaling |
| **Hour 8** | 📝 Review & Notes | Create Anki cards for: KL divergence formula, perplexity definition, Bayes theorem, MLE vs MAP; write comparison table |

### Day 3 key concepts

**Most loss functions are negative log-likelihoods.** If you model labels as Categorical with probabilities from a softmax, maximising likelihood is the same as minimising cross-entropy. If you model regression targets as Gaussian with fixed variance, maximising likelihood is minimising squared error. Knowing this lets you derive a sensible loss for any new output type.

**MLE vs MAP.** MLE picks `argmax_θ p(data | θ)`. MAP adds a prior: `argmax_θ p(data | θ) p(θ)`. Taking logs, a Gaussian prior on weights adds `λ‖w‖²` (ridge / weight decay) and a Laplace prior adds `λ‖w‖₁` (lasso). Regularisation is a prior belief that weights are small.

**Entropy, cross-entropy, KL.** For a true distribution `P` and model `Q`:

- Entropy `H(P) = −Σ P log P`: irreducible uncertainty.
- Cross-entropy `H(P, Q) = −Σ P log Q`: average code length if you encode `P`'s data with `Q`'s code.
- KL divergence `KL(P‖Q) = H(P, Q) − H(P) ≥ 0`: the *extra* cost of using `Q`. Since `H(P)` is fixed by the data, minimising cross-entropy is minimising KL.

KL is **asymmetric**. `KL(P‖Q)` (forward) heavily penalises `Q` putting near-zero mass where `P` has mass, so `Q` spreads out to cover all modes. `KL(Q‖P)` (reverse) penalises `Q` putting mass where `P` has none, so `Q` locks onto one mode. RLHF and DPO use a KL penalty to the reference model to stop the policy drifting into degenerate text.

**Perplexity** is `exp(mean token cross-entropy)` with natural logs (or `2^` with bits). A perplexity of 20 means the model is, on average, as uncertain as a uniform choice among 20 tokens. It is only comparable between models that share a tokenizer and evaluation text; across tokenizers, compare bits-per-byte instead.

**Calibration.** A model is calibrated if, among predictions made with 80% confidence, about 80% are correct. Modern deep nets trained to low NLL tend to be **overconfident**. **Expected Calibration Error** bins predictions by confidence and averages `|accuracy − confidence|` weighted by bin size. **Temperature scaling** divides logits by a single scalar `T > 1` fitted on a validation set: it softens probabilities without changing the argmax, so accuracy is unchanged. Platt scaling fits a logistic regression on the scores (binary case).

**Monte Carlo estimation** approximates expectations by averaging samples; importance sampling reweights samples from an easy distribution `q` by `p/q` when you can't sample `p` directly. Both reappear in RL for LLMs (policy-gradient estimators, off-policy correction).

### Day 3 worked example

KL asymmetry, perplexity from token probabilities, and temperature scaling with ECE before and after.

```python
import numpy as np

def kl(p, q):
    p, q = np.asarray(p, float), np.asarray(q, float)
    return float(np.sum(p * np.log(p / q)))

P, Q = [0.7, 0.2, 0.1], [0.4, 0.4, 0.2]
print(f"KL(P||Q)={kl(P, Q):.4f}  KL(Q||P)={kl(Q, P):.4f}")   # not symmetric

probs_of_true_tokens = np.array([0.5, 0.25, 0.1, 0.8])
ce = -np.mean(np.log(probs_of_true_tokens))                  # nats per token
print(f"CE={ce:.4f} nats  perplexity={np.exp(ce):.3f}")

def log_softmax(z):
    z = z - z.max(axis=1, keepdims=True)                     # subtract max for stability
    return z - np.log(np.exp(z).sum(axis=1, keepdims=True))

def nll(logits, y, T):
    return -log_softmax(logits / T)[np.arange(len(y)), y].mean()

def ece(probs, y, n_bins=10):
    conf, pred = probs.max(1), probs.argmax(1)
    edges = np.linspace(0, 1, n_bins + 1)
    total = 0.0
    for lo, hi in zip(edges[:-1], edges[1:]):
        m = (conf > lo) & (conf <= hi)
        if m.any():
            total += m.mean() * abs((pred[m] == y[m]).mean() - conf[m].mean())
    return total

rng = np.random.default_rng(0)
n, k = 5000, 5
y = rng.integers(0, k, n)
logits = rng.normal(size=(n, k))
logits[np.arange(n), y] += 1.5          # real signal
logits *= 3.0                           # simulate an overconfident network

# In practice: fit T on a validation split, report ECE on a separate test split
Ts = np.linspace(0.5, 6, 111)
T_best = Ts[np.argmin([nll(logits, y, T) for T in Ts])]
before, after = np.exp(log_softmax(logits)), np.exp(log_softmax(logits / T_best))
print(f"T*={T_best:.2f}  ECE before={ece(before, y):.3f}  after={ece(after, y):.3f}")
print("argmax unchanged:", (before.argmax(1) == after.argmax(1)).all())
```

```text
KL(P||Q)=0.1838  KL(Q||P)=0.1920
CE=1.1513 nats  perplexity=3.162
T*=1.95  ECE before=0.152  after=0.011
argmax unchanged: True
```

### Topics Covered
- Probability distributions: Gaussian, Bernoulli, Categorical, Dirichlet, Beta
- Bayes' theorem, conditional probability, conjugate priors
- MLE vs. MAP — derivation, connection to cross-entropy and L2 regularisation
- KL divergence — definition, asymmetry, non-negativity proof, role in VAEs and RLHF
- Cross-entropy — relation to log-likelihood, NLL loss, label smoothing
- Entropy, mutual information — information gain in decision trees
- Perplexity — exact definition as exp(cross-entropy), why it measures LLM quality
- Calibration: ECE, Platt scaling, temperature scaling
- Monte Carlo estimation, importance sampling

### Resources
- [Seeing Theory — Visual Statistics](https://seeing-theory.brown.edu/) — Interactive probability visualisations
- [StatQuest — Statistics (YouTube)](https://www.youtube.com/@statquest) — Excellent visual explanations
- [Pattern Recognition and ML — Bishop Ch 1-2](https://www.microsoft.com/en-us/research/uploads/prod/2006/01/Bishop-Pattern-Recognition-and-Machine-Learning-2006.pdf) — Rigorous probabilistic ML
- [Information Theory, Inference and Learning — MacKay (free)](https://www.inference.org.uk/mackay/itila/) — Deep information theory
- [colah's blog — Visual Information Theory](https://colah.github.io/posts/2015-09-Visual-Information/) — Intuitive information theory

### Checkpoint ✅
- [ ] Can derive MLE for Gaussian and show how MAP connects to regularisation
- [ ] Implemented KL divergence and can explain its asymmetry
- [ ] Computed perplexity for real LLM outputs and understand what it means
- [ ] Built calibration curves and implemented temperature scaling

---

## Day 4 — Python ML Ecosystem & Data Engineering

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | NumPy internals: dtype, strides, memory layout, broadcasting rules — read NumPy docs on advanced indexing |
| **Hour 2** | 📖 Core Reading | DVC documentation: remote storage, pipeline stages, `dvc run`, `dvc repro`, `dvc push/pull`; Great Expectations quickstart |
| **Hour 3** | 💻 Hands-on Coding | NumPy performance exercises: vectorisation vs loops, broadcasting tricks, structured arrays; benchmark 10 operations |
| **Hour 4** | 💻 Hands-on Coding | Pandas deep dive: groupby with transform/apply, merge strategies (inner/outer/cross), pivot tables, chunked CSV reading for large files |
| **Hour 5** | 💻 Hands-on Lab | Build a sklearn Pipeline with ColumnTransformer: numeric (StandardScaler) + categorical (OneHotEncoder) + custom transformer (cyclic time features) |
| **Hour 6** | 🔨 Build Project | Set up DVC for a tabular dataset: initialise repo, add data, create pipeline stages (preprocess → train → evaluate), push to remote |
| **Hour 7** | 🔨 Build Project | Integrate W&B experiment tracking: log hyperparameters, metrics curves, confusion matrix, feature importance plots; compare 3 runs |
| **Hour 8** | 📝 Review & Notes | Write a data pipeline best practices checklist; create Anki cards for: data leakage types, DVC commands, W&B logging patterns |

### Topics Covered
- NumPy internals: dtype, strides, memory layout, broadcasting rules, vectorisation
- Pandas: groupby, merge, pivot, apply — performance patterns, chunked reading
- Scikit-learn pipelines: ColumnTransformer, Pipeline, custom transformers
- Dataset design: train/val/test splits, stratification, time-based splits
- Data leakage — sources, detection, prevention
- Feature engineering: embeddings as features, target encoding, cyclic time features
- Dataset versioning with DVC — remote storage, pipeline stages, repro
- Data validation: Great Expectations, Pandera
- Experiment tracking: MLflow + Weights & Biases

### Resources
- [NumPy Documentation](https://numpy.org/doc/stable/) — Official reference
- [DVC Documentation](https://dvc.org/doc) — Data versioning
- [Weights & Biases Docs](https://docs.wandb.ai/) — Experiment tracking
- [Great Expectations Docs](https://docs.greatexpectations.io/) — Data validation
- [Made With ML — MLOps Course](https://madewithml.com/) — End-to-end MLOps
- [Pandas Performance Tips](https://pandas.pydata.org/docs/user_guide/enhancingperf.html) — Optimise Pandas code
- [Scikit-learn Pipeline Tutorial](https://scikit-learn.org/stable/modules/compose.html) — Official guide

### Checkpoint ✅
- [ ] Can explain NumPy broadcasting rules and when they fail
- [ ] Built a complete sklearn Pipeline with custom transformers
- [ ] Set up DVC versioning with a reproducible pipeline
- [ ] Integrated W&B tracking and can compare experiments

---

## Day 5 — Classical ML, Ensemble Methods & Model Evaluation

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Hands-On ML Ch 4-5: Linear/Logistic Regression derivations, ridge/lasso, decision tree splitting criteria |
| **Hour 2** | 📖 Core Reading | XGBoost paper: gradient boosting algorithm, regularisation terms, system design; SHAP paper overview |
| **Hour 3** | 💻 Hands-on Coding | Derive and implement linear regression: normal equations, ridge (add λI), lasso (coordinate descent); verify against sklearn |
| **Hour 4** | 💻 Hands-on Coding | Implement a decision tree from scratch: information gain/Gini impurity splitting, recursive build, prediction; test on Iris dataset |
| **Hour 5** | 💻 Hands-on Lab | Train XGBoost + LightGBM on a Kaggle tabular dataset; set up Optuna HPO: define search space, create objective, run 50 trials |
| **Hour 6** | 🔨 Build Project | Build comprehensive evaluation suite: ROC-AUC, PR-AUC, F1, MCC, calibration curves; cross-validation with stratification |
| **Hour 7** | 🔨 Build Project | SHAP analysis deep dive: compute SHAP values for XGBoost model; create force plots, beeswarm plots, dependence plots, waterfall plots |
| **Hour 8** | 📝 Review & Notes | Create comparison table: RF vs XGBoost vs LightGBM vs CatBoost; Anki cards for bias-variance decomposition, SHAP formula |

### Topics Covered
- Linear Regression: normal equations, ridge, lasso, elastic net — full derivations
- Logistic Regression: sigmoid, softmax, cross-entropy loss, multi-class
- Decision Trees: information gain, Gini impurity, pruning
- Random Forest: bagging, OOB error, feature importance
- Gradient Boosting: XGBoost, LightGBM, CatBoost
- Bias-variance decomposition
- Regularisation: L1 sparsity, L2 weight decay, dropout
- Model evaluation: ROC-AUC, PR-AUC, F1, MCC, calibration curves
- Hyperparameter optimisation: Optuna Bayesian optimisation
- Cross-validation: k-fold, stratified, nested CV
- SHAP values: TreeSHAP, KernelSHAP

### Resources
- [Hands-On ML — Aurélien Géron (Ch 1-7)](https://www.oreilly.com/library/view/hands-on-machine-learning/9781492032632/) — Practical ML bible
- [XGBoost Paper](https://arxiv.org/abs/1603.02754) — Gradient boosting at scale
- [SHAP Docs](https://shap.readthedocs.io/) — Model interpretability
- [Optuna Docs](https://optuna.readthedocs.io/) — Bayesian HPO
- [StatQuest — XGBoost (YouTube)](https://www.youtube.com/watch?v=OtD8wVaFm6E) — Visual explanation
- [LightGBM Docs](https://lightgbm.readthedocs.io/) — Microsoft's gradient boosting

### Checkpoint ✅
- [ ] Can derive linear regression from normal equations to ridge to lasso
- [ ] Implemented a decision tree from scratch with Gini impurity
- [ ] Ran Optuna HPO with XGBoost and achieved competitive score
- [ ] Can interpret SHAP force plots and beeswarm plots

---

## Day 6 — Neural Networks, Backprop & Training Dynamics

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | Michael Nielsen Ch 1-2: perceptron, sigmoid neuron, network architecture, cost function, gradient descent intuition |
| **Hour 2** | 📖 Core Reading | Read BatchNorm, LayerNorm, residual connections papers: understand why each exists and what problem it solves |
| **Hour 3** | 💻 Hands-on Coding | Implement a 3-layer MLP from scratch in NumPy: forward pass with ReLU activations, compute cross-entropy loss |
| **Hour 4** | 💻 Hands-on Coding | Implement backpropagation from scratch: manually derive gradients for each layer, compute dW and db for all layers |
| **Hour 5** | 💻 Hands-on Lab | Add Xavier and Kaiming initialisation; implement batch normalisation (training vs inference); add dropout (inverted) |
| **Hour 6** | 🔨 Build Project | Train the NumPy MLP on MNIST; achieve >95% accuracy; add gradient magnitude logging per layer per epoch |
| **Hour 7** | 🔨 Build Project | Replicate the same network in PyTorch; verify gradients match NumPy implementation (< 1e-5 difference); compare training speed |
| **Hour 8** | 📝 Review & Notes | Create Anki cards for: backprop derivation, Xavier/Kaiming formulas, LayerNorm vs BatchNorm differences, residual connection formula |

### Topics Covered
- Perceptron, MLP, universal approximation theorem
- Activation functions: Sigmoid, ReLU, GELU, SiLU/Swish — comparison and why GELU dominates in Transformers
- Forward pass, computational graphs, backpropagation — manual derivation
- Vanishing/exploding gradients — causes, diagnosis, solutions
- Weight initialisation: Xavier/Glorot and Kaiming/He — full derivations
- Batch normalisation: training vs. inference, running stats
- Layer normalisation — why it replaced BatchNorm in Transformers
- Dropout: inverted dropout, MC dropout for uncertainty
- Residual connections — gradient highway

### Resources
- [Neural Networks and Deep Learning — Michael Nielsen (free)](http://neuralnetworksanddeeplearning.com/) — Best intro to neural nets
- [Andrej Karpathy — micrograd walkthrough (YouTube)](https://www.youtube.com/watch?v=VMj-3S1tku0) — Build autograd from scratch
- [Deep Residual Learning — He et al.](https://arxiv.org/abs/1512.03385) — ResNets paper
- [Layer Normalisation Paper](https://arxiv.org/abs/1607.06450) — Critical for Transformers
- [CS231n — Neural Networks (notes)](https://cs231n.github.io/neural-networks-1/) — Stanford course notes
- [Kaiming Init Paper](https://arxiv.org/abs/1502.01852) — Weight initialisation for ReLU

### Checkpoint ✅
- [ ] Implemented full MLP + backprop from scratch in NumPy
- [ ] Achieved >95% on MNIST with the NumPy implementation
- [ ] Verified PyTorch gradients match manual computation
- [ ] Can explain vanishing gradients and how residual connections fix them

---

## Day 7 — PyTorch Mastery & Training Infrastructure

### Hour-by-Hour Schedule

| Time Block | Activity | Details |
|------------|----------|---------|
| **Hour 1** | 📖 Core Reading | PyTorch internals blog (ezyang): tensor storage, views, contiguous memory, autograd graph construction |
| **Hour 2** | 📖 Core Reading | Mixed Precision Training paper: FP16 forward, FP32 master weights, loss scaling; PyTorch AMP documentation |
| **Hour 3** | 💻 Hands-on Coding | PyTorch tensor deep dive: experiment with views vs copies, `.contiguous()`, memory layout, `storage()`, `stride()` |
| **Hour 4** | 💻 Hands-on Coding | Custom Dataset + DataLoader: implement `__getitem__`, `__len__`, custom `collate_fn`, experiment with `pin_memory`, `num_workers`, `prefetch_factor` |
| **Hour 5** | 💻 Hands-on Lab | Implement production training loop: gradient accumulation (simulate larger batch), AMP with `torch.amp.autocast` + `GradScaler`, gradient clipping |
| **Hour 6** | 🔨 Build Project | Add LR schedulers: implement OneCycleLR, CosineAnnealingWarmRestarts; add checkpointing with best-model tracking and early stopping |
| **Hour 7** | 🔨 Build Project | Integrate W&B logging: gradient histograms, loss curves, learning rate curves, model topology; profile GPU utilisation with `torch.profiler` |
| **Hour 8** | 📝 Review & Notes | Create a PyTorch training loop template (reusable); Anki cards for: AMP workflow, gradient accumulation formula, DataLoader params |

### Topics Covered
- PyTorch tensor internals: views, contiguous(), memory layout, storage
- Autograd: leaf nodes, retain_graph, no_grad context, detach, grad_fn inspection
- nn.Module: parameters vs. buffers, register_buffer, state_dict, custom module design
- Custom Dataset and DataLoader: collate_fn, pin_memory, num_workers, prefetch_factor
- Training loop best practices: gradient accumulation, AMP, gradient clipping
- LR schedulers: OneCycleLR, CosineAnnealingWarmRestarts, ReduceLROnPlateau
- Checkpointing: mid-epoch saves, EarlyStopping, best-model tracking
- Debugging: detect_anomaly, NaN propagation, gradient magnitude monitoring
- Profiling: torch.profiler, GPU utilisation, CUDA memory snapshots

### Resources
- [PyTorch Official Tutorials](https://pytorch.org/tutorials/) — Start with "60 Minute Blitz"
- [PyTorch Internals — ezyang](http://blog.ezyang.com/2019/05/pytorch-internals/) — Under the hood
- [Mixed Precision Training Paper](https://arxiv.org/abs/1710.03740) — NVIDIA's foundational work
- [Fast.ai Practical Deep Learning Part 1](https://course.fast.ai/) — Excellent practical course
- [PyTorch Performance Tuning Guide](https://pytorch.org/tutorials/recipes/recipes/tuning_guide.html) — Official tuning tips
- [W&B PyTorch Integration](https://docs.wandb.ai/guides/integrations/pytorch) — Experiment tracking

### Checkpoint ✅
- [ ] Understand PyTorch tensor memory layout (views, strides, contiguous)
- [ ] Built a production-quality training loop with AMP + gradient accumulation
- [ ] Integrated W&B logging with gradient histograms and profiling
- [ ] Can profile GPU utilisation and identify bottlenecks

---

## Week 1 Summary

### Key Concepts Mastered
| Day | Core Concept | Key Takeaway |
|-----|-------------|--------------|
| 1 | Linear Algebra | SVD and low-rank approximations are the foundation of LoRA and dimensionality reduction |
| 2 | Calculus & Optimisation | Adam optimizer combines momentum + adaptive learning rates; gradient clipping stabilises training |
| 3 | Probability & Info Theory | Perplexity = exp(cross-entropy) measures LLM quality; KL divergence drives RLHF |
| 4 | Python ML Ecosystem | DVC + W&B + sklearn Pipelines form the backbone of reproducible ML |
| 5 | Classical ML | XGBoost/LightGBM still dominate tabular; SHAP provides reliable interpretability |
| 6 | Neural Networks | Backprop is just chain rule on computational graphs; LayerNorm > BatchNorm for Transformers |
| 7 | PyTorch Mastery | AMP + gradient accumulation + proper DataLoader config = efficient training |

### Weekly Project Deliverables
- [ ] PCA from scratch with MNIST visualisation
- [ ] SGD, Momentum, Adam implementations with convergence comparison
- [ ] Calibration analysis toolkit with temperature scaling
- [ ] End-to-end sklearn pipeline with DVC + W&B
- [ ] XGBoost + Optuna + SHAP analysis notebook
- [ ] NumPy MLP achieving >95% on MNIST
- [ ] Production PyTorch training loop template

### Recommended Reading Order
1. 3Blue1Brown Essence of Linear Algebra (video series)
2. Michael Nielsen Neural Networks and Deep Learning (Ch 1-3)
3. CS231n Optimization + Backprop notes
4. Adam paper (Kingma & Ba)
5. Hands-On ML Chapters 1-7
6. PyTorch internals blog post

---

## Week 1 — Scenario-Based Interview Questions (30)

### Linear Algebra & Math Foundations (Q1–Q6)

**Q1: You're fine-tuning a 7B parameter LLM but only have a single 24GB GPU. Your colleague suggests using LoRA with rank r=16. Explain the mathematical basis of why LoRA works, how it reduces memory, and how you'd choose the rank.**

**Answer:** LoRA exploits the hypothesis that weight updates during fine-tuning have low intrinsic rank. Instead of updating the full weight matrix W ∈ ℝ^{d×k}, we decompose the update as ΔW = BA where B ∈ ℝ^{d×r} and A ∈ ℝ^{r×k}, with r << min(d, k). For a 7B model with d=k=4096 and r=16, each LoRA adapter stores 2 × 4096 × 16 = 131K parameters per layer instead of 4096² = 16.7M — a 128× reduction. Memory savings come from: (1) the base model weights are frozen (no optimizer states for them), (2) only BA parameters need gradients and Adam states (2× for m and v). For a 7B model with QLoRA (4-bit base), this fits in ~6GB for the model + ~2GB for LoRA parameters and optimizer states. Rank selection: start with r=8 or r=16; higher rank captures more complex adaptations but risks overfitting on small datasets. Empirically, r=16 works well for most instruction tuning; r=64 is used for domain-specific tasks with abundant data. You can validate by comparing eval loss across ranks — diminishing returns indicate sufficient rank.

---

**Q2: Your PCA visualization of customer embeddings shows that the first 2 principal components only capture 15% of the variance. Your manager asks why the clusters aren't separable in the 2D plot. What's happening and what do you do?**

**Answer:** The data lives in a high-dimensional space where meaningful structure is distributed across many dimensions, not concentrated in the top 2. This is common with high-dimensional embeddings (e.g., 768-dim BERT embeddings). The issue is that PCA finds directions of maximum variance, which may not align with discriminative directions. Solutions: (1) Plot cumulative explained variance — you might need 50+ components to capture 80% of variance, indicating the data is genuinely high-dimensional. (2) Use t-SNE or UMAP instead — these nonlinear methods preserve local neighborhood structure and often produce better visual clusters, though they don't preserve global distances. (3) If the goal is classification, use supervised dimensionality reduction (LDA) which finds directions that maximize between-class variance. (4) Consider that the embeddings might not capture the relevant signal — try fine-tuned embeddings or different embedding models. (5) Check if the data actually has natural clusters (silhouette score in full dimension) before blaming the visualization.

---

**Q3: During LLM training, you observe that loss suddenly spikes to NaN at step 50K. The model was training stably before. Diagnose the problem using your knowledge of numerical stability and gradients.**

**Answer:** Likely causes in order of probability: (1) **Exploding gradients**: A rare but extreme gradient causes parameter updates that push activations to infinity. Check gradient norms before the spike — if they were growing, add gradient clipping (max_norm=1.0). (2) **FP16 overflow**: If using mixed precision with FP16 (not BF16), values exceeding 65,504 overflow to inf. Solution: switch to BF16 (range up to 3.4×10³⁸) or increase loss scaling. (3) **Learning rate too high**: If using a warmup schedule, the LR might reach a value too high for the loss landscape at that training stage. (4) **Data corruption**: A batch with anomalous values (e.g., extremely long sequences, corrupt tokens). Log the batch index and inspect. (5) **Softmax numerical instability**: If attention logits aren't divided by √d_k, large dot products cause softmax to output near-zero values, and log(0) = -inf. Debugging steps: enable `torch.autograd.set_detect_anomaly(True)`, log gradient norms per layer, check for inf/NaN in activations with hooks, and inspect the specific batch that caused the spike.

---

**Q4: You're building a recommendation system and need to find similar items in a 100K item catalog. Your colleague suggests using cosine similarity on SVD-reduced embeddings. Walk through the full pipeline and explain each mathematical choice.**

**Answer:** Pipeline: (1) Construct user-item interaction matrix R ∈ ℝ^{users × items}. (2) Apply SVD: R = UΣV^T. The columns of V (right singular vectors) represent item embeddings in latent factor space. (3) Truncate to rank-k approximation: keep top-k singular values/vectors. Choose k by looking at the singular value spectrum — if σ_k/σ_1 < 0.01, those dimensions contribute little. Typically k=50-200 for recommendation. (4) Item embeddings = rows of V_k^T (or equivalently columns of V_k), each a k-dimensional vector. (5) For similarity, use cosine similarity: cos(a,b) = a·b / (||a||·||b||). Cosine is preferred over Euclidean because it's magnitude-invariant — items with different popularity but similar taste profiles should be similar. (6) For fast retrieval over 100K items, build a FAISS index (IVF+PQ or HNSW) on the k-dimensional embeddings. Why SVD works: it finds the low-rank approximation that minimizes Frobenius norm of the reconstruction error (Eckart-Young theorem), effectively denoising the sparse interaction matrix and discovering latent factors.

---

**Q5: Your model's cross-entropy loss is 2.3 on the validation set. The PM asks "is that good?" How do you interpret this number, and what additional metrics would you compute?**

**Answer:** Cross-entropy of 2.3 in isolation is meaningless — it depends on the task. For a 10-class classification problem, random guessing gives CE = -log(1/10) = 2.303, so 2.3 means the model is barely better than random. For a language model with 50K vocabulary, random baseline CE = log(50000) ≈ 10.8, so 2.3 would be excellent (perplexity = e^2.3 ≈ 10, meaning the model is "choosing" among ~10 plausible tokens). Additional metrics: (1) **Perplexity** = exp(CE) for language models — compare against published benchmarks for same dataset. (2) **Baseline comparison**: compute CE for a naive baseline (majority class, unigram LM). (3) **Calibration**: CE can be low but poorly calibrated — plot reliability diagram and compute ECE. (4) **Task-specific metrics**: accuracy, F1, BLEU, ROUGE depending on the task. (5) **Compare train vs val CE**: if train CE << val CE, you're overfitting. (6) **Per-class breakdown**: CE averaged over classes can mask poor performance on rare classes. Always contextualize loss values against baselines and domain-specific benchmarks.

---

**Q6: You need to regularize a neural network. Your colleague used L2 regularization (weight decay) but the model still overfits. Another suggests dropout. Explain the mathematical relationship between L2, dropout, and Bayesian inference.**

**Answer:** L2 regularization adds λ||w||² to the loss, which is equivalent to placing a Gaussian prior N(0, 1/2λ) on weights and doing MAP estimation. It shrinks all weights uniformly toward zero. Dropout randomly sets activations to 0 with probability p during training, then scales by 1/(1-p) at inference (inverted dropout). Mathematically, dropout approximates a Bayesian ensemble — each forward pass uses a different sub-network (2^n possible networks for n units), and inference averages predictions. Gal & Ghahramani (2016) showed dropout is equivalent to variational inference in a deep Gaussian process. The connection: both act as regularizers by constraining the effective model capacity, but differently. L2 penalizes large weights but doesn't prevent co-adaptation of features. Dropout breaks co-adaptation by forcing redundant representations. If L2 alone fails: (1) try dropout (0.1-0.3 for Transformers), (2) combine both (AdamW implements decoupled weight decay), (3) increase data (augmentation), (4) reduce model capacity, (5) use early stopping. For Transformers specifically, dropout is applied after attention and FFN layers, while weight decay is applied to all parameters except biases and LayerNorm.

---

### Optimization & Training (Q7–Q12)

**Q7: You're training a Transformer model and notice that Adam optimizer with lr=1e-3 diverges, but lr=1e-5 converges very slowly. Walk through your systematic approach to finding the optimal learning rate and schedule.**

**Answer:** Systematic approach: (1) **LR range test** (Smith, 2017): start from lr=1e-7, increase exponentially each batch to lr=1, plot loss vs LR. The optimal LR is where loss decreases most steeply (typically 10× below the divergence point). (2) **Warmup**: Transformers need linear warmup (100-2000 steps) because Adam's adaptive estimates (m, v) are biased toward zero initially. Without warmup, early updates are too large. (3) **Schedule**: After warmup, use cosine decay to a minimum LR (e.g., lr_min = lr_max/10). This helps in the late stages of training where the loss landscape is flatter. (4) **AdamW vs Adam**: Use AdamW (decoupled weight decay) — Adam's L2 regularization interacts poorly with adaptive learning rates. (5) **Typical Transformer LRs**: 1e-4 to 5e-4 for pretraining, 1e-5 to 5e-5 for fine-tuning. For fine-tuning, the model is already in a good basin, so smaller LR prevents catastrophic forgetting. (6) **Per-parameter LR**: Consider lower LR for pretrained layers, higher for new layers (discriminative fine-tuning). (7) **Batch size interaction**: Larger batch → can use larger LR (linear scaling rule: LR × k when batch × k). Practical solution for the scenario: use lr=3e-4 with 500-step warmup + cosine decay, AdamW with weight_decay=0.01.

---

**Q8: Your team is training a model with batch size 8 (GPU memory limited) but the paper used batch size 256. The results are significantly worse. Explain gradient accumulation and how it helps, including the mathematical equivalence.**

**Answer:** Gradient accumulation simulates larger batch sizes by accumulating gradients over multiple forward-backward passes before updating weights. Mathematical equivalence: for batch size B=256 with N=32 accumulation steps of micro-batch b=8: the accumulated gradient is (1/N) Σᵢ ∇L(xᵢ) where each xᵢ is a micro-batch of 8 samples. This equals the gradient computed on the full batch of 256 samples (assuming the loss is averaged over samples). Implementation: (1) Forward + backward pass (gradients accumulate in `.grad`), (2) repeat N times without `optimizer.zero_grad()`, (3) divide gradients by N (or scale loss by 1/N), (4) `optimizer.step()` + `optimizer.zero_grad()`. Key differences from true large batch: (1) BatchNorm statistics are computed per micro-batch (8 samples), not 256 — this is why LayerNorm is preferred in Transformers (no batch dependency). (2) Memory for activations is still per micro-batch. (3) Training is N× slower per step (N forward passes). Caveats: gradient accumulation with AMP requires keeping the GradScaler and only stepping the scaler once per accumulation cycle. The `loss.backward()` should use scaled loss, but `scaler.step()` and `scaler.update()` happen once per optimizer step.

---

**Q9: Your model training shows train loss decreasing steadily but validation loss starts increasing after epoch 5. However, the task-specific metric (F1) on validation is still improving until epoch 8. Explain this apparent contradiction and what you should do.**

**Answer:** This isn't actually contradictory — it reveals important nuances about loss vs metrics. Cross-entropy loss penalizes confidence calibration: the model can become more accurate (higher F1) while becoming overconfident on its predictions (higher val CE loss). Example: if the model correctly predicts class 1 with probability 0.7 at epoch 5, but predicts 0.99 at epoch 8, the prediction is still correct (F1 unchanged or improved) but CE increases if the true probability distribution is softer. Additionally, F1 is a threshold metric (argmax of probabilities) while CE is a continuous measure of distributional fit. What to do: (1) **Use the metric you care about for model selection** — if F1 matters, checkpoint at epoch 8, not epoch 5. (2) **Apply temperature scaling** post-training to recalibrate: learn T that minimizes val CE on held-out data, then divide logits by T at inference. (3) **Add label smoothing** (ε=0.1): replace hard labels y=[0,1,0] with y=[0.033, 0.933, 0.033], which penalizes overconfidence during training. (4) **Plot calibration curves** to confirm overconfidence. (5) If calibration matters (e.g., medical decisions), optimize for CE; if only ranking/classification matters, optimize for F1.

---

**Q10: You're debugging a deep network (20 layers) that isn't learning. Gradients in the first few layers are 1000× smaller than in the last layers. Diagnose and fix this using first principles.**

**Answer:** This is the **vanishing gradient problem**. In a 20-layer network, gradients are computed via chain rule: ∂L/∂W₁ = ∂L/∂z₂₀ × ∂z₂₀/∂z₁₉ × ... × ∂z₂/∂z₁ × ∂z₁/∂W₁. Each factor ∂zᵢ/∂zᵢ₋₁ involves the activation function derivative and weight matrix. If these factors are consistently < 1, the product shrinks exponentially. Root causes and fixes: (1) **Activation function**: If using sigmoid, σ'(x) ∈ (0, 0.25), so after 20 layers: 0.25²⁰ ≈ 10⁻¹². Fix: use ReLU (derivative = 1 for positive inputs) or GELU. (2) **Weight initialization**: If weights are too small, activations shrink per layer. Fix: use Kaiming initialization for ReLU (Var(W) = 2/fan_in) or Xavier for sigmoid/tanh (Var(W) = 2/(fan_in + fan_out)). (3) **Add residual connections**: y = F(x) + x. The gradient of the identity shortcut is exactly 1, creating a gradient highway. This is why ResNets and Transformers can train 100+ layers. (4) **Add normalization**: LayerNorm stabilizes activations to zero mean, unit variance per layer, preventing both vanishing and exploding. (5) **Gradient clipping**: max_norm=1.0 prevents occasional explosions. Verification: log gradient norms per layer per epoch — they should be within 1-2 orders of magnitude of each other after fixes.

---

**Q11: Your production model uses AdamW. A junior engineer asks why not just use SGD since "it generalizes better." Give a nuanced technical answer about when each is appropriate.**

**Answer:** The claim that SGD generalizes better has evidence from computer vision (Wilson et al., 2017) but is nuanced. **SGD + Momentum** advantages: (1) tends to find flatter minima (better generalization), (2) lower memory (2 buffers vs 3 for Adam), (3) simpler to tune (LR + momentum). **AdamW** advantages: (1) adaptive per-parameter learning rates handle heterogeneous gradient scales (crucial in Transformers where attention and FFN layers have very different gradient magnitudes), (2) much faster convergence in early training, (3) more stable with sparse gradients (NLP embeddings). **When to use each**: SGD + cosine annealing for CNNs (ResNet, etc.) — proven to generalize well with proper tuning. AdamW for Transformers — near-universal choice because: (a) multi-head attention creates vastly different gradient scales across heads, (b) embedding layers have sparse gradients, (c) deep Transformers are harder to train with fixed LR. Key insight: AdamW decouples weight decay from the adaptive gradient — in standard Adam, L2 regularization is scaled by the adaptive term, making it inconsistent. AdamW applies weight decay directly: w = w - lr × (m̂/(√v̂ + ε) + λw). For LLM fine-tuning, AdamW with lr=2e-5, weight_decay=0.01 is nearly always the right choice.

---

**Q12: You're implementing mixed precision training (AMP) and your model occasionally produces NaN losses. The model trains fine in FP32. Diagnose and fix the issue.**

**Answer:** FP16 has limited range (max ~65,504) and precision (10-bit mantissa ≈ 3 decimal digits). Common NaN sources: (1) **Overflow in FP16**: activations or intermediate values exceed 65,504. This happens in attention when softmax input (QK^T/√d_k) has large values. Fix: ensure √d_k scaling is applied; use BF16 instead (range up to 3.4×10³⁸, same as FP32). (2) **Underflow in gradients**: small gradients round to zero in FP16, causing dead parameters. Fix: loss scaling — multiply loss by a large factor (e.g., 1024) before backward, then divide gradients by the same factor. PyTorch's `GradScaler` does this automatically with dynamic scaling. (3) **Exp/log precision**: softmax involves exp() which can overflow, and log() which produces -inf for zero inputs. Fix: use numerically stable implementations (subtract max before exp). (4) **Reduction operations**: summing many FP16 values loses precision. Fix: AMP keeps certain ops in FP32 automatically (LayerNorm, softmax, loss computation). **Best practice**: use `torch.amp.autocast('cuda', dtype=torch.bfloat16)` instead of FP16 — BF16 has the same exponent range as FP32 (no overflow risk) with slightly less precision. If GPU doesn't support BF16 (pre-Ampere), use FP16 with GradScaler and set `enabled=True` for dynamic loss scaling.

---

### Classical ML & Data Engineering (Q13–Q18)

**Q13: Your XGBoost model achieves 0.95 AUC on cross-validation but only 0.82 AUC in production. Walk through your debugging process to identify and fix the data drift or leakage.**

**Answer:** Systematic debugging: (1) **Check for data leakage first**: (a) Target leakage — is any feature derived from the target (e.g., "customer_satisfaction_score" predicting churn)? (b) Temporal leakage — are future features used to predict past events? Check if time-based splitting was used in CV. (c) Train-test contamination — any shared IDs between splits? (2) **Check distribution drift**: Compare feature distributions between training and production data using KS test, PSI (Population Stability Index), or visual comparison. Common drifts: date-dependent features (day_of_week, month), categorical cardinality changes (new categories in production), numerical range shifts. (3) **Check preprocessing pipeline**: Is the same StandardScaler/encoder applied? Are missing value strategies consistent? Production might have different missing patterns. (4) **Feature importance analysis**: If top features in training are unavailable or stale in production, the model degrades. (5) **Evaluate on recent data**: If the model was trained on 2023 data but production is 2025, retrain on recent data. Fixes: (a) Use time-series CV (train on past, validate on future), (b) add monitoring for feature drift (Evidently AI), (c) implement a retraining pipeline triggered by performance degradation, (d) use only features available at prediction time.

---

**Q14: A stakeholder wants you to explain why the model rejected a specific loan application. You used a LightGBM model. How do you provide a faithful, interpretable explanation?**

**Answer:** Use SHAP (SHapley Additive exPlanations) for faithful, game-theory-based explanations: (1) **Local explanation (this specific application)**: Compute SHAP values using TreeSHAP (exact, polynomial-time for tree models). Generate a waterfall plot showing: base value (average prediction) → how each feature pushes the prediction up or down → final prediction. Example: "The base approval probability is 65%. Your debt-to-income ratio of 0.45 decreased it by 20%, your credit score of 580 decreased it by 15%, your income of $85K increased it by 5%, resulting in 35% approval probability (below the 50% threshold)." (2) **Why SHAP over alternatives**: LIME is model-agnostic but uses local linear approximation (may be unfaithful for tree models). Feature importance (gain-based) only gives global rankings, not per-prediction explanations. SHAP satisfies three desirable properties: local accuracy, missingness, consistency. (3) **Visualization**: Force plot for single prediction, beeswarm plot for global patterns, dependence plots for feature interactions. (4) **Regulatory considerations**: For regulated domains (lending), provide both the SHAP explanation and the top adverse action reasons (top N features pushing toward rejection). (5) **Caveats**: SHAP explains the model's reasoning, not whether the model is correct. If the model learned spurious correlations, SHAP faithfully shows those spurious features.

---

**Q15: You have a dataset with 1M rows and 500 features, but 40% of values are missing. How do you handle this for a gradient boosting model vs. a neural network?**

**Answer:** **For gradient boosting (XGBoost/LightGBM)**: These natively handle missing values — during tree construction, at each split, samples with missing values for that feature are sent to the direction that minimizes the loss. This often outperforms imputation because the model learns whether "missing" is informative. Strategy: (1) Don't impute — let the model handle it. (2) Add binary indicators for missingness only if missingness is not random (MNAR). (3) If specific features are >80% missing, evaluate if they add value via feature importance. **For neural networks**: NNs can't handle NaN natively. Strategy: (1) For numerical features: impute with median (robust to outliers), then add a binary "is_missing" indicator feature — this lets the network learn that missingness matters. (2) For categorical features: treat missing as a separate category (add an "unknown" embedding). (3) Consider learned imputation: train an autoencoder on complete cases, use it to impute. (4) For features with >60% missing, consider dropping them unless missingness is strongly predictive. **For both**: (1) Analyze missing patterns: MCAR (Missing Completely At Random), MAR, MNAR — this determines appropriate strategies. (2) Never impute the target variable. (3) Imputation must be fit on training data only — apply the same imputer to test/production to prevent leakage. (4) With 500 features, run feature selection first (mutual information, boruta) to reduce dimensionality.

---

**Q16: Your binary classifier has 95% accuracy but the stakeholder is unhappy because it misses 60% of fraud cases. Explain the problem and propose a solution.**

**Answer:** The dataset is severely imbalanced — likely 97%+ legitimate, 3%- fraud. With 95% accuracy, the model could be predicting "legitimate" for everything (97% accuracy but 0% fraud recall). The problem: accuracy is misleading for imbalanced classes. **Better metrics**: (1) **Precision-Recall curve and PR-AUC** — more informative than ROC-AUC for imbalanced data because it focuses on the minority class. (2) **F1 score** (harmonic mean of precision and recall) — specifically F2 score if recall is more important than precision (fraud: missing fraud is costlier than false alarms). (3) **MCC (Matthews Correlation Coefficient)** — balanced metric even with imbalanced classes. **Solutions**: (1) **Threshold tuning**: Don't use 0.5 as the decision threshold. Plot precision vs recall at different thresholds, choose based on business cost (cost of missing fraud vs cost of false alarm). For fraud, threshold=0.1 might be appropriate. (2) **Class weights**: Set `scale_pos_weight = n_negative/n_positive` in XGBoost, or `class_weight='balanced'` in sklearn. (3) **Resampling**: SMOTE for oversampling minority, or random undersampling of majority. (4) **Cost-sensitive learning**: Define a cost matrix — missing fraud costs $10K, false alarm costs $50 — optimize for total cost. (5) **Ensemble of specialists**: train one model on balanced subset, another on full data, combine predictions. For fraud specifically, a two-stage system often works: high-recall first stage (catch 99% of fraud + some false positives), then high-precision second stage to filter false positives.

---

**Q17: You're building an ML pipeline that will be used by 5 data scientists. Data formats change monthly. How do you design it for reliability?**

**Answer:** Design principles: (1) **Scikit-learn Pipeline + ColumnTransformer**: Encapsulate all preprocessing in a single pipeline object. Custom transformers inherit from `BaseEstimator` + `TransformerMixin`. This ensures consistent preprocessing between training and inference. (2) **Data contracts with Pandera/Great Expectations**: Define schema expectations — column types, value ranges, non-null constraints, referential integrity. Run validation at pipeline ingestion and fail early with clear error messages. Example: `pa.Column("age", pa.Check.in_range(0, 150), nullable=False)`. (3) **DVC for data versioning**: Track datasets and pipeline stages. `dvc repro` reruns only changed stages. Remote storage (S3/GCS) for data, git for code + DVC metadata. (4) **Feature store pattern**: Compute features once, store with timestamps, serve consistently across training and inference. Even a simple PostgreSQL table with feature versions works. (5) **Testing**: Unit tests for each transformer, integration tests for the full pipeline, data quality tests that run on each new data batch. (6) **Configuration management**: Use Hydra or YAML config files for hyperparameters, feature lists, data paths — no magic numbers in code. (7) **Experiment tracking**: W&B or MLflow to log every run with parameters, metrics, data hash, model artifacts. (8) **CI/CD**: On PR, run pipeline on a small sample, check data validation passes, verify metrics are within acceptable range.

---

**Q18: Your sklearn pipeline with nested cross-validation takes 6 hours. The PM wants results today. How do you speed it up without sacrificing statistical validity?**

**Answer:** Strategies in order of impact: (1) **Reduce inner CV folds**: If using 5×5 nested CV, switch to 5×3 (outer×inner). The inner CV for hyperparameter selection doesn't need as many folds — 3-fold is often sufficient. Saves 40% time. (2) **Use Optuna with early pruning instead of grid search**: Optuna's Bayesian optimization + median pruning stops unpromising trials early. Set `n_trials=50` instead of exhaustive grid search. Can be 10× faster. (3) **Reduce search space**: Fix parameters that rarely matter (e.g., XGBoost's `colsample_bytree`=0.8 is almost always good). Focus search on learning_rate, max_depth, n_estimators. (4) **Subsample for HPO**: Run inner CV on 20% of training data for hyperparameter selection, then retrain best params on full data. HPO results are usually stable across data sizes. (5) **Parallelism**: `n_jobs=-1` for cross_val_score; Optuna supports parallel trials. (6) **Use LightGBM instead of XGBoost**: 2-5× faster training with histogram-based splitting. (7) **Stratified sampling**: If data is large (>100K), even outer CV on 50K samples gives reliable estimates. (8) **Profile first**: Is the bottleneck training or preprocessing? If feature engineering dominates, cache transformed features. Preserving validity: keep outer CV strict (never peek), use stratified splits for imbalanced data, report confidence intervals.

---

### Neural Networks & PyTorch (Q19–Q24)

**Q19: You're training a Transformer model and the training loss is stuck at a plateau after 1000 steps. It's not decreasing anymore. Walk through your systematic debugging approach.**

**Answer:** Systematic checklist: (1) **Check learning rate**: If LR is too low, loss decreases very slowly. If too high, loss oscillates. Plot LR schedule — is warmup done? Try LR range test. (2) **Check gradient flow**: Log gradient norms per layer. If all near zero → vanishing gradients (check activations, init). If some layers have zero gradients → check for dead ReLU (switch to GELU) or detached tensors. (3) **Check data pipeline**: (a) Verify labels are correct (visualize a batch), (b) check if DataLoader shuffling is enabled, (c) ensure data isn't constant (accidentally repeating one batch). (4) **Overfit one batch first**: Take a single batch and train for 1000 steps — loss should reach near zero. If it doesn't: model architecture bug, loss function bug, or data issue. This is the most important debugging step. (5) **Check loss function**: Is it computing CE with correct class indices? Are logits (not probabilities) passed to CrossEntropyLoss? Is the loss averaged correctly with gradient accumulation? (6) **Check model output**: Print predictions — are they all the same class? (collapsed mode). (7) **Weight initialization**: Did custom modules get initialized? Print parameter stats. (8) **Numerical issues**: Enable `torch.autograd.set_detect_anomaly(True)` to catch NaN/inf. (9) **Compare with known good config**: Reproduce a published result on the same architecture with the same hyperparameters before customizing.

---

**Q20: A colleague asks: "Why do Transformers use LayerNorm instead of BatchNorm?" Give a complete technical explanation including scenarios where each fails.**

**Answer:** **BatchNorm**: normalizes across the batch dimension for each feature: `BN(x) = (x - μ_batch) / σ_batch`. Problems for Transformers: (1) **Variable sequence lengths**: In a batch, sequences have different lengths. Padding means positions have different "batch" compositions — normalizing across the batch mixes real and padding statistics. (2) **Small batch sizes**: With gradient accumulation (effective batch=256, micro-batch=4), BN statistics from 4 samples are noisy, causing training instability. (3) **Autoregressive inference**: At generation time, batch size = 1. BN relies on running statistics computed during training, which may not match inference distribution. (4) **Distributed training**: BN statistics must be synchronized across GPUs (SyncBatchNorm), adding communication overhead. **LayerNorm**: normalizes across the feature dimension for each sample: `LN(x) = (x - μ_features) / σ_features`. Advantages: (1) Independent of batch size — works with batch=1 at inference. (2) No running statistics needed — same computation in train and eval mode. (3) Each token is normalized independently — no interaction with padding. (4) No cross-GPU synchronization needed. **RMSNorm** (used in LLaMA): simplification of LayerNorm that only divides by RMS (root mean square), dropping the mean subtraction: `RMS(x) = x / √(mean(x²) + ε)`. Empirically equivalent quality with ~10% speedup. Exception where BN is better: CNNs with large batch sizes — BN provides implicit regularization through batch noise that improves generalization.

---

**Q21: You need to train a model on a dataset of 10M images but only have 2 GPUs with 24GB each. The model alone takes 8GB. Walk through your memory optimization strategy.**

**Answer:** Memory budget per GPU: 24GB. Model = 8GB. Remaining for activations + optimizer + gradients = 16GB. **Step 1 — Quantify memory needs**: For Adam, optimizer states = 2× model size = 16GB (m and v buffers). Gradients = 1× model size = 8GB. Total without activations: 8 + 16 + 8 = 32GB — doesn't fit on one GPU! **Step 2 — Mixed precision (AMP)**: Model in BF16 = 4GB. Gradients in BF16 = 4GB. Master weights in FP32 = 8GB. Adam states in FP32 = 16GB. Total = 32GB → still too much for one GPU. **Step 3 — Gradient checkpointing**: Instead of storing all intermediate activations for backward pass, only store activations at selected layers (every 3rd layer). Recompute intermediate activations during backward. Reduces activation memory by ~60-70%, costs ~30% more compute. **Step 4 — FSDP (Fully Sharded Data Parallelism)**: Shard model parameters, gradients, and optimizer states across 2 GPUs. Each GPU stores 1/2 of everything. Per GPU: 4GB model + 8GB optimizer + 4GB grads = 16GB. With activation memory ~6GB (checkpointed), total = 22GB. Fits! **Step 5 — DataLoader optimization**: `pin_memory=True`, `num_workers=4`, `prefetch_factor=2` to keep GPU fed. **Step 6 — Gradient accumulation**: If batch_size=8 per GPU is too large for activation memory, use micro_batch=2 with 4 accumulation steps. Final config: FSDP + AMP(BF16) + gradient checkpointing + gradient accumulation = training multi-billion parameter models on consumer GPUs.

---

**Q22: Your PyTorch model runs 3× slower than expected. The GPU utilization shows only 30%. Diagnose and fix the throughput bottleneck.**

**Answer:** Low GPU utilization (30%) means the GPU is idle waiting for data or CPU operations. Diagnostic steps: (1) **Profile with torch.profiler**: Identify whether bottleneck is data loading, CPU ops, or GPU-CPU sync. Look for "CUDA idle" gaps between kernel launches. (2) **DataLoader bottleneck** (most common): If CPU can't load/preprocess data fast enough, GPU starves. Fixes: increase `num_workers` (start with 4× GPUs), enable `pin_memory=True` (speeds up CPU→GPU transfer), increase `prefetch_factor=4`, use `persistent_workers=True` to avoid worker respawning. (3) **CPU-GPU synchronization**: Operations like `.item()`, `print(tensor)`, `.numpy()` force GPU synchronization. Remove these from the training loop — log losses by accumulating on GPU, sync only for logging intervals. (4) **Non-contiguous tensors**: Operations on non-contiguous memory are slower. After transpose/permute, call `.contiguous()` if the tensor feeds into a CUDA kernel. (5) **Small batch size**: GPU kernels have fixed launch overhead. If batch is too small, overhead dominates. Increase batch size or use gradient accumulation with larger micro-batches. (6) **CPU preprocessing**: Move augmentations to GPU using Kornia or NVIDIA DALI. (7) **Compilation**: Use `torch.compile(model)` (PyTorch 2.0+) for kernel fusion — can give 20-50% speedup. (8) **Memory format**: Use `model = model.to(memory_format=torch.channels_last)` for CNNs — optimizes for NVIDIA Tensor Cores.

---

**Q23: You need to implement a custom loss function that combines cross-entropy with a contrastive term. How do you ensure it works correctly with PyTorch autograd and AMP?**

**Answer:** Implementation approach: ```python
class CustomLoss(nn.Module):
    def __init__(self, alpha=0.5, temperature=0.07):
        super().__init__()
        self.alpha = alpha
        self.temperature = temperature
        self.ce = nn.CrossEntropyLoss()
    
    def forward(self, logits, labels, embeddings):
        ce_loss = self.ce(logits, labels)
        # Contrastive: InfoNCE
        sim = embeddings @ embeddings.T / self.temperature
        # Mask diagonal (self-similarity)
        mask = ~torch.eye(sim.size(0), dtype=torch.bool, device=sim.device)
        # Positive pairs: same label
        pos_mask = labels.unsqueeze(0) == labels.unsqueeze(1)
        pos_mask = pos_mask & mask
        # InfoNCE per anchor
        exp_sim = torch.exp(sim) * mask.float()
        contrastive = -torch.log(
            (torch.exp(sim) * pos_mask.float()).sum(1) / exp_sim.sum(1) + 1e-8
        ).mean()
        return self.alpha * ce_loss + (1 - self.alpha) * contrastive
``` 
**Correctness with autograd**: (1) Use only differentiable PyTorch ops — no numpy, no .item(). (2) Verify gradients: `torch.autograd.gradcheck(loss_fn, inputs, eps=1e-6)` with double precision. (3) Check gradient magnitude: if contrastive term dominates, scale α. **AMP compatibility**: (1) Cross-entropy is auto-cast to FP32 by AMP (safe). (2) The contrastive term involves exp() and log() — numerically unstable in FP16. Fix: subtract max for numerical stability (`sim = sim - sim.max(dim=1, keepdim=True).values`), or wrap in `torch.amp.autocast(enabled=False)` and cast inputs to float32 explicitly. (3) Add `eps=1e-8` inside log to prevent log(0). (4) Test: run 100 steps in AMP and check for NaN; compare loss curve to FP32 training.

---

**Q24: You're deploying a model that was trained with dropout=0.3. A junior engineer forgot to call model.eval() before inference. What are the consequences and how would you catch this bug?**

**Answer:** Consequences of inference with dropout still active (train mode): (1) **Stochastic outputs**: Each forward pass gives different predictions for the same input because 30% of neurons are randomly zeroed. This causes inconsistent API responses. (2) **Reduced effective capacity**: With dropout active, only 70% of neurons contribute, so predictions are noisier and generally worse. The inverted dropout scaling (multiply by 1/0.7) compensates in expectation, but individual predictions are noisy. (3) **BatchNorm issues**: If the model also has BatchNorm layers, train mode uses batch statistics instead of running statistics — with batch=1 at inference, this gives meaningless normalization. (4) **Quantification**: Accuracy typically drops 2-10% depending on dropout rate and model size. How to catch: (1) **Assertion in inference code**: `assert not model.training, "Model must be in eval mode"`. (2) **CI test**: Run inference on a fixed input 10 times — outputs should be identical. If they differ, model is in train mode. (3) **Wrapper class**: ```python
class InferenceModel:
    def __init__(self, model):
        self.model = model.eval()
    def predict(self, x):
        with torch.no_grad():  # Also saves memory
            return self.model(x)
``` (4) **Note**: MC Dropout intentionally uses train mode at inference to estimate uncertainty — run N forward passes, compute mean (prediction) and variance (uncertainty). But this must be a deliberate design choice, not a bug.

---

### Data Engineering & MLOps (Q25–Q30)

**Q25: Your model performs well on English text but fails on multilingual data that started appearing in production. You didn't anticipate this during training. How do you handle this retroactively?**

**Answer:** Immediate triage: (1) **Quantify the impact**: What % of production traffic is non-English? What languages? Use a language detection model (fastText's lid.176.bin is fast and accurate) to classify incoming requests. (2) **Short-term fix**: Route non-English inputs to a multilingual model (e.g., swap to a multilingual variant or translate first with a translation API, then use the English model). Add language detection as a preprocessing step with explicit fallback behavior. (3) **Medium-term fix**: Fine-tune on multilingual data. Options: (a) If using an encoder model (BERT), switch to mBERT or XLM-RoBERTa which were pretrained on 100+ languages. (b) If using an LLM, most modern LLMs (GPT-4, Claude, LLaMA 3) handle multilingual reasonably — test before fine-tuning. (c) Collect labeled data in top languages from production distribution. (4) **Pipeline improvements**: (a) Add language distribution monitoring to data pipeline — alert when distribution shifts. (b) Include multilingual test cases in evaluation suite. (c) Stratify evaluation by language. (5) **Prevention**: During design phase, always ask "what languages will this encounter?" and include multilingual test data even if current data is English-only. Add a Great Expectations check for language distribution.

---

**Q26: You have a training pipeline that reads from a PostgreSQL database. One day, a DBA adds a column and the pipeline breaks. How do you design a robust data contract system?**

**Answer:** Implement data contracts at multiple levels: (1) **Schema contract (Pandera/Great Expectations)**: Define expected schema explicitly: ```python
schema = pa.DataFrameSchema({
    "user_id": pa.Column(int, nullable=False, unique=True),
    "feature_a": pa.Column(float, pa.Check.in_range(-1, 1)),
    "label": pa.Column(int, pa.Check.isin([0, 1])),
})
# Validate at pipeline ingestion
schema.validate(df)
``` Run validation at the start of every pipeline run. Fail fast with clear error messages. (2) **Column selection, not star queries**: Never use `SELECT * FROM table`. Explicitly list columns: `SELECT user_id, feature_a, label FROM training_data`. New columns don't break the query. (3) **Versioned views/tables**: DBA creates versioned views (`training_data_v2`). Pipeline config references specific version. Migration requires explicit pipeline update. (4) **Data quality tests in CI**: On every PR to the pipeline, run tests against a staging database replica. Tests check: column existence, data types, value distributions, null rates, row counts within expected range. (5) **Change detection**: Compute data profile (statistics per column) each run, compare against baseline. Alert on: new columns, type changes, distribution shifts (PSI > 0.1), null rate changes > 5%. (6) **dbt-style documentation**: Document each column's meaning, valid ranges, and which models depend on it. Create a dependency DAG so DBAs know what breaks when they change the schema.

---

**Q27: Your team trains models using Jupyter notebooks. Experiments are not reproducible and results conflict between team members. Design a reproducibility system.**

**Answer:** Reproducibility stack: (1) **Convert notebooks to scripts**: Use nbconvert or Papermill for parameterized execution. Keep notebooks for exploration only; production training uses `.py` scripts. (2) **Experiment tracking (W&B or MLflow)**: Every training run logs: git commit hash, all hyperparameters, random seeds, data version (DVC hash), metrics over time, model artifacts, environment info. ```python
wandb.init(project="fraud-detection", config={
    "lr": 1e-4, "batch_size": 32, "seed": 42,
    "data_version": dvc.api.get_url("data/train.csv"),
    "git_commit": subprocess.check_output(["git", "rev-parse", "HEAD"])
})
``` (3) **Seed everything**: ```python
def set_seed(seed=42):
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    torch.cuda.manual_seed_all(seed)
    torch.backends.cudnn.deterministic = True
``` Note: full determinism with CUDA requires `torch.use_deterministic_algorithms(True)` but may be slower. (4) **DVC for data versioning**: `dvc add data/train.csv` tracks data alongside code. Anyone can `dvc pull` the exact dataset used for any experiment. (5) **Docker/conda for environments**: Lock dependencies with `pip freeze > requirements.txt` or `conda env export`. Even better: Docker image per experiment. (6) **Code review for training configs**: All hyperparameter changes go through PR review. No ad-hoc notebook experiments affect shared results.

---

**Q28: You're asked to build a feature that predicts user churn, but the label (churned/not) is only known 30 days after the prediction point. How do you handle this temporal challenge?**

**Answer:** This is a **prediction window** problem. Design: (1) **Define the prediction task precisely**: "Given user features up to time T, predict whether the user churns within [T, T+30 days]." (2) **Data construction**: For each user at each eligible time T: features = all data before T, label = did user churn in [T, T+30]? This creates multiple samples per user at different time points. (3) **Prevent temporal leakage**: Strict rule: no feature can use data from after time T. Common leaks: (a) aggregate features like "total_purchases" that include future purchases, (b) "days_since_last_login" computed at data extraction time (not at time T), (c) derived features from future events. (4) **Train/val/test split by time**: Train on months 1-6, validate on month 7, test on month 8. Never use random splits — this leaks temporal patterns. (5) **Production gap**: At inference time, you predict at time T_now, but won't know the label until T_now + 30. This means your most recent validated model was trained on data up to T_now - 30. Design retraining cadence accordingly (weekly or monthly). (6) **Label maturation**: Some users who appear "not churned" at T+30 might churn at T+31. Define churn unambiguously (e.g., no login for 30 consecutive days). (7) **Evaluation**: Use time-forward CV (walk-forward validation): train on [0, T₁], test on [T₁, T₂]; train on [0, T₂], test on [T₂, T₃]; etc. This simulates real deployment.

---

**Q29: Your model training completes successfully but when you load the checkpoint for inference, you get a 5% accuracy drop compared to the last training epoch's validation accuracy. What could cause this?**

**Answer:** Common causes: (1) **Saved wrong checkpoint**: You saved the model at the last epoch, but the best validation accuracy was at epoch 15 (before overfitting). Fix: implement `best_model` tracking — save whenever val metric improves: `if val_acc > best_val_acc: torch.save(model.state_dict(), 'best.pt')`. (2) **Missing model.eval()**: BatchNorm and Dropout behave differently in train vs eval mode. Always call `model.eval()` before inference. (3) **Preprocessing mismatch**: Training used a fitted StandardScaler, but inference used a freshly fitted scaler (different mean/std). Fix: save the scaler alongside the model: `joblib.dump(scaler, 'scaler.pkl')` and load it at inference. (4) **Data augmentation applied at inference**: If augmentation (random crop, flip) is in the dataset's `__getitem__` without a train/test flag, it's applied during inference too. Fix: parameterize augmentation with a flag. (5) **State dict mismatch**: If model architecture changed between training and loading, keys won't match. Use `model.load_state_dict(state_dict, strict=True)` to catch this. (6) **Moving average weights**: Some training setups use EMA (Exponential Moving Average) weights for evaluation. If you saved the raw model instead of EMA weights, there's a discrepancy. (7) **Different precision**: If you trained in FP32 but inference runs in FP16, precision loss causes accuracy drop. Cast model to the same dtype. (8) **Random seed**: If evaluation uses random sampling (e.g., Monte Carlo dropout), set deterministic seeds.

---

**Q30: You're building an ML system that needs to serve predictions in <50ms at p99 while handling 1000 requests/second. The model is a fine-tuned BERT-base. Design the serving architecture.**

**Answer:** Architecture for BERT-base at 1000 QPS with p99 < 50ms: (1) **Model optimization**: (a) **ONNX export**: Convert PyTorch model to ONNX, then optimize with ONNX Runtime. Typically 2-3× speedup over PyTorch. (b) **Quantization**: INT8 dynamic quantization reduces model size 4× and gives ~2× speedup on CPU. For GPU: TensorRT FP16 optimization. (c) **Distillation**: If latency is still too high, distill to DistilBERT (6 layers vs 12) — 2× faster, ~97% quality. (d) **Max sequence length**: Pad to actual max length in batch (not model max 512). Short sequences are much faster. (2) **Serving infrastructure**: (a) **Triton Inference Server**: GPU batching, concurrent model execution, shared memory. Dynamic batching: wait up to 5ms to batch 8-16 requests → amortize GPU launch overhead. (b) **Multiple replicas**: At 1000 QPS, if one BERT inference takes ~10ms (GPU, batch=8), each replica handles ~100 QPS (accounting for overhead). Need ~12-15 replicas for headroom. (c) **Auto-scaling**: HPA based on request queue depth or GPU utilization. (3) **Infrastructure**: (a) GPU: NVIDIA T4 (cost-effective for inference) or L4. (b) Load balancer: Kubernetes Service with round-robin. (c) Health checks: liveness + readiness probes that run inference on a test input. (4) **Latency budget**: Network ingress: 2ms, preprocessing (tokenization): 3ms, model inference: 10-15ms, postprocessing: 2ms, network egress: 2ms. Total: ~25ms at p50, target p99 < 50ms. (5) **Monitoring**: Track p50/p95/p99 latency, throughput, GPU memory, model accuracy on shadow traffic.
