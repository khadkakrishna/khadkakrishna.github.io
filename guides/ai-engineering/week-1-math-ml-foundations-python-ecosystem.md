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

### Day 4 key concepts

Split by the unit that will be new at prediction time. If production scores a new customer, keep entire customers together. If it scores a returning customer at a later date, split by time and reconstruct features using only information then available. Fit imputation, scaling and feature selection inside each training fold.

### Day 4 worked example — Why a validation fold can look too easy

Two customers each generate observations on two days. A row split puts both customers in training and evaluation. A model that memorizes customer IDs can now score well even if it fails on every new customer. Inspect overlap before fitting anything.

```python
rows = [("A", 1), ("B", 1), ("A", 2), ("B", 2)]
def ids(rows):
    return {user for user, day in rows}
print(ids(rows[:2]) & ids(rows[2:]) == {"A", "B"})
print(ids(rows[::2]) & ids(rows[1::2]))
```

```text
True
set()
```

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

### Day 5 key concepts

A score orders examples. A threshold turns scores into actions. Tune the threshold on validation predictions using the operational cost of each kind of mistake, then evaluate the frozen rule on untouched data. Ranking quality can remain unchanged while the cost of acting changes dramatically.

### Day 5 worked example — Budget the errors

A missed positive costs five units and a false alarm costs one. Compare three thresholds on the same validation rows.

```python
rows = [(0.95, 1), (0.80, 0), (0.60, 1), (0.40, 0)]
for cutoff in [0.9, 0.6, 0.3]:
    missed = sum(y == 1 and p < cutoff for p, y in rows)
    false_alarms = sum(y == 0 and p >= cutoff for p, y in rows)
    print(cutoff, 5 * missed + false_alarms)
```

```text
0.9 5
0.6 1
0.3 2
```

The middle rule recovers the second positive for one false alarm. Halving the threshold again adds an unnecessary review. Recheck the choice on a representative sample before using it outside the exercise.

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

### Day 6 key concepts

When a parameter contributes through several computation paths, the chain rule adds the contributions. A common error in a hand-written backward pass is replacing the first contribution with the second. A finite-difference test can catch that error without a training run.

### Day 6 worked example — Check a shared weight

The same scalar weight appears in a squared branch and a linear skip path. Check their combined derivative at two.

```python
from math import isclose

def loss(w):
    return (3 * w) ** 2 + w

w, h = 2.0, 1e-5
numerical = (loss(w + h) - loss(w - h)) / (2 * h)
analytic = 18 * w + 1
assert isclose(numerical, analytic, rel_tol=1e-7)
print(round(numerical, 4), analytic)
```

```text
37.0 37.0
```

The squared branch contributes 36. Missing the skip path produces an error of one, far larger than the rounding error here.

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

### Day 7 key concepts

Keep separate counts for examples, microbatches and optimizer steps. The mean of microbatch losses reproduces a full-batch mean only when every microbatch has the same effective weight. In language modeling the weight may be the number of valid tokens after padding is masked.

### Day 7 worked example — Handle the short final batch

Here each number is one example’s contribution to a scalar gradient. Compute the mean once over all contributions and compare it with the result of averaging two microbatch means.

```python
from statistics import mean

batches = [[1, 1, 1], [9]]
print(mean(mean(batch) for batch in batches))
print(sum(map(sum, batches)) / sum(map(len, batches)))
```

```text
5
3.0
```

The last example gets half the weight in the first calculation and a quarter in the second. In a PyTorch loop, accumulate summed losses divided by the total valid count for the update. Clip after all contributions have arrived, step once, and clear gradients for the next group. Test the final partial group separately.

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

**Q1. You're fine-tuning a 7B parameter LLM but only have a single 24GB GPU. Your colleague suggests using LoRA with rank r=16. Explain the mathematical basis of why LoRA works, how it reduces memory, and how you'd choose the rank.**

**Answer**

A rank-16 update to a 4096 × 4096 projection trains two factors with 131,072 parameters together. That is 1/128 of the projection. Only those factors need optimizer slots, but seven billion frozen BF16 weights still take roughly 14 GB before activations. Profile a real sequence, then sweep ranks 4, 8 and 16 with the same validation split. More rank buys more possible update directions.

---

**Q2. Your PCA visualization of customer embeddings shows that the first 2 principal components only capture 15% of the variance. Your manager asks why the clusters aren't separable in the 2D plot. What's happening and what do you do?**

**Answer**

The plot discarded 85% of the variance. A low-variance direction can separate classes perfectly if within-class variance along it is small. Compare neighbor overlap and held-out classification in the full space, the two-dimensional projection and progressively larger projections. Fit PCA on training data alone.

---

**Q3. During LLM training, you observe that loss suddenly spikes to NaN at step 50K. The model was training stably before. Diagnose the problem using your knowledge of numerical stability and gradients.**

**Answer**

Save the offending batch and preceding checkpoint. Replay once in full precision, then record the first non-finite activation, loss or gradient. Ratios with an empty denominator require a data or masking fix. A finite forward pass followed by huge gradient norms warrants inspecting scaling, clipping after unscaling and the learning rate. Clipping a NaN cannot recover the step.

---

**Q4. You're building a recommendation system and need to find similar items in a 100K item catalog. Your colleague suggests using cosine similarity on SVD-reduced embeddings. Walk through the full pipeline and explain each mathematical choice.**

**Answer**

Fit a truncated SVD on the training item matrix and project both catalog and queries with the same basis. Normalize each projected vector to unit length so its dot product equals cosine similarity. Handle zero vectors separately. Compare top-ten overlap against an exact full-dimensional search on sampled queries before choosing a rank or adding an approximate index.

---

**Q5. Your model's cross-entropy loss is 2.3 on the validation set. The PM asks "is that good?" How do you interpret this number, and what additional metrics would you compute?**

**Answer**

With natural logs, 2.3 corresponds to perplexity about ten. A uniform predictor on ten classes already achieves about that loss. Compare with training class frequencies on the same held-out rows. For classification inspect calibration and per-class recall. For language models compare on matching text and tokenization because splitting a word changes the unit of loss.

---

**Q6. You need to regularize a neural network. Your colleague used L2 regularization (weight decay) but the model still overfits. Another suggests dropout. Explain the mathematical relationship between L2, dropout, and Bayesian inference.**

**Answer**

An L2 penalty on parameters corresponds to a zero-mean Gaussian prior in a maximum a posteriori objective with matching scale. Dropout samples masks, changing which features the model can rely on together. Under particular assumptions it admits a variational interpretation. Ordinary dropout alone gives no calibration guarantee. Tune both on the same split and inspect the train–validation gap.

---

### Optimization & Training (Q7–Q12)

**Q7. You're training a Transformer model and notice that Adam optimizer with lr=1e-3 diverges, but lr=1e-5 converges very slowly. Walk through your systematic approach to finding the optimal learning rate and schedule.**

**Answer**

Restore the same initialization for short trials at logarithmically spaced rates. Record gradient norms and the ratio of update magnitude to weight magnitude alongside validation loss. Try warmup when early steps destabilize the model. Compare decay schedules at equal token budgets and confirm the chosen rate across several seeds.

---

**Q8. Your team is training a model with batch size 8 (GPU memory limited) but the paper used batch size 256. The results are significantly worse. Explain gradient accumulation and how it helps, including the mathematical equivalence.**

**Answer**

Accumulate 32 microbatches of eight. Divide each equally sized mean loss by 32, backpropagate each time, clip once, step once and clear gradients. This works because differentiation distributes over the sum. For uneven token counts weight each sum by the total valid tokens. BatchNorm statistics and cross-example losses can change with microbatch size.

---

**Q9. Your model training shows train loss decreasing steadily but validation loss starts increasing after epoch 5. However, the task-specific metric (F1) on validation is still improving until epoch 8. Explain this apparent contradiction and what you should do.**

**Answer**

F1 depends on decisions at a threshold. A few increasingly confident errors can raise log loss while other predictions cross the threshold correctly. Plot both curves and inspect those errors. Preselect the deployment metric, pick a checkpoint on validation data and evaluate once on a separate test set. Check calibration if downstream decisions use probabilities.

---

**Q10. You're debugging a deep network (20 layers) that isn't learning. Gradients in the first few layers are 1000× smaller than in the last layers. Diagnose and fix this using first principles.**

**Answer**

Backpropagation multiplies layer Jacobians. Repeated factors below one shrink early gradients. Plot activation variance and gradient norms by layer on one batch. Look for saturated nonlinearities and detached tensors. Compare appropriate initialization and residual paths on a tiny overfit test before changing the entire training recipe.

---

**Q11. Your production model uses AdamW. A junior engineer asks why not just use SGD since "it generalizes better." Give a nuanced technical answer about when each is appropriate.**

**Answer**

AdamW rescales updates using moment estimates and applies weight decay separately. SGD with momentum uses less optimizer memory and can perform well with a tuned schedule. Compare them at equal compute with independent learning-rate and decay sweeps. Reusing the AdamW rate for SGD can turn a tuning error into a misleading generalization claim.

---

**Q12. You're implementing mixed precision training (AMP) and your model occasionally produces NaN losses. The model trains fine in FP32. Diagnose and fix the issue.**

**Answer**

Replay a failing batch in FP32 and locate the first non-finite tensor. FP16 may overflow during a forward reduction even with gradient scaling. Keep sensitive reductions in FP32 and use stable log-domain operations. For gradient underflow use dynamic loss scaling and unscale before clipping. Compare skipped updates and validation quality against the FP32 reference.

---

### Classical ML & Data Engineering (Q13–Q18)

**Q13. Your XGBoost model achieves 0.95 AUC on cross-validation but only 0.82 AUC in production. Walk through your debugging process to identify and fix the data drift or leakage.**

**Answer**

Reconstruct one production prediction using only features available at its timestamp. Compare those features with the training join. Then rerun validation with time and entity boundaries matching deployment. If the gap survives, inspect missingness, delayed labels and per-segment AUC. An overall shift in the customer mix can change the aggregate metric.

---

**Q14. A stakeholder wants you to explain why the model rejected a specific loan application. You used a LightGBM model. How do you provide a faithful, interpretable explanation?**

**Answer**

Reproduce the exact model version, input transforms and decision threshold. For a tree model decompose the raw score relative to a documented reference population, then verify that baseline plus contributions reconstructs the score in the same units. Correlated inputs can redistribute attribution. Explain the model calculation without inferring causality and route decisions through the established human review process.

---

**Q15. You have a dataset with 1M rows and 500 features, but 40% of values are missing. How do you handle this for a gradient boosting model vs. a neural network?**

**Answer**

Profile missingness by column, source and time. For a tree implementation with learned missing branches, compare native handling with explicit indicators. For a neural net fit imputation and scaling on training rows and pass a missingness mask alongside values. Evaluate on a simulated source outage as well as ordinary holdout rows.

---

**Q16. Your binary classifier has 95% accuracy but the stakeholder is unhappy because it misses 60% of fraud cases. Explain the problem and propose a solution.**

**Answer**

Missing 60% of positive cases means recall is 40%. Out of 100 true cases that is 60 misses, even in a dataset where predicting the majority class looks accurate. Plot precision against recall, select a threshold against review capacity and missed-case cost, and estimate performance on a later period once labels mature.

---

**Q17. You're building an ML pipeline that will be used by 5 data scientists. Data formats change monthly. How do you design it for reliability?**

**Answer**

Give each source an owner and a versioned schema. Separate parsing from feature logic and test both with a small shared fixture. Accept compatible extra columns through named projection, quarantine incompatible records with reason counts and publish a run manifest. Replay a historical partition under both pipelines before switching consumers.

---

**Q18. Your sklearn pipeline with nested cross-validation takes 6 hours. The PM wants results today. How do you speed it up without sacrificing statistical validity?**

**Answer**

Use a small predeclared search space, cache fold-local transforms and parallelize one level at a time. Each outer fold must stay unseen during tuning. If the deadline rules out nested validation, freeze a configuration and evaluate on an untouched holdout. Report the different protocol and uncertainty explicitly.

---

### Neural Networks & PyTorch (Q19–Q24)

**Q19. You're training a Transformer model and the training loss is stuck at a plateau after 1000 steps. It's not decreasing anymore. Walk through your systematic debugging approach.**

**Answer**

Overfit a tiny deterministic batch. Inspect shifted labels, padding masks, the count of valid targets and the optimizer parameter groups. Compare a weight before and after one step. Nonzero gradients with an unchanged weight suggest a skipped step, a zero learning rate or a missing parameter group. Restore regularization only after this test passes.

---

**Q20. A colleague asks: "Why do Transformers use LayerNorm instead of BatchNorm?" Give a complete technical explanation including scenarios where each fails.**

**Answer**

LayerNorm computes statistics across features of one token, so an unrelated sequence cannot change its normalization. BatchNorm can couple examples or leak future positions if it pools over time, and small batches give noisy estimates. LayerNorm also has limits. A one-feature input loses its signal after mean subtraction. Check the normalized axes explicitly.

---

**Q21. You need to train a model on a dataset of 10M images but only have 2 GPUs with 24GB each. The model alone takes 8GB. Walk through your memory optimization strategy.**

**Answer**

Count model weights, gradients, optimizer state and peak activations separately. Eight GB of weights per replica leaves 16 GB for everything else. Ordinary data parallelism duplicates the weights. Use state sharding when optimizer slots dominate, activation checkpointing when activations dominate and a streaming loader for the images. Measure peak allocation through the first optimizer step.

---

**Q22. Your PyTorch model runs 3× slower than expected. The GPU utilization shows only 30%. Diagnose and fix the throughput bottleneck.**

**Answer**

Time a training loop with synthetic device-resident inputs, then repeat with the real loader. A large gap suggests input or transfer costs. Check a profiler trace for idle gaps and host synchronization. Change worker count, pinned buffers or logging frequency one at a time and compare samples per second at the same batch size.

---

**Q23. You need to implement a custom loss function that combines cross-entropy with a contrastive term. How do you ensure it works correctly with PyTorch autograd and AMP?**

**Answer**

For each anchor, compare the score mass of other examples with its label to the mass of all other examples. A singleton label has no positive partner. Exclude that anchor from the contrastive mean while retaining its classification loss.

```python
import torch
import torch.nn.functional as F

def joint_loss(logits, z, labels):
    ce = F.cross_entropy(logits, labels)
    with torch.autocast(device_type=z.device.type, enabled=False):
        u = F.normalize(z.float(), dim=1)
        scores = (u @ u.T) / 0.1
        other = ~torch.eye(len(z), dtype=torch.bool, device=z.device)
        pos = (labels[:, None] == labels[None, :]) & other
        keep = pos.any(1)
        if not keep.any():
            return ce
        def mass(mask):
            return scores[keep].masked_fill(~mask[keep], -torch.inf).logsumexp(1)
        return ce + 0.2 * (mass(other) - mass(pos)).mean()
```

Test singleton, mixed and all-same-label batches. Compare gradients against an all-FP32 run. Mask before log-sum-exp to exclude self-pairs from both sums.

---

**Q24. You're deploying a model that was trained with dropout=0.3. A junior engineer forgot to call model.eval() before inference. What are the consequences and how would you catch this bug?**

**Answer**

Dropout stays active and BatchNorm can update running statistics. Set evaluation mode explicitly. Disabling gradient recording alone does not change either module's behavior.

```python
model.eval()
with torch.inference_mode():
    a, b = model(x), model(x)
torch.testing.assert_close(a, b)
```

Use a fixed input and deterministic preprocessing. Also inspect module modes directly because two dropout draws can agree by chance.

---

### Data Engineering & MLOps (Q25–Q30)

**Q25. Your model performs well on English text but fails on multilingual data that started appearing in production. You didn't anticipate this during training. How do you handle this retroactively?**

**Answer**

Measure language-specific coverage, token lengths, truncation and labeled quality. Route unsupported languages to a reviewed fallback. Compare translation and multilingual models with native speakers on a fixed sample, including mixed-language text. Preserve an English regression set during adaptation.

---

**Q26. You have a training pipeline that reads from a PostgreSQL database. One day, a DBA adds a column and the pipeline breaks. How do you design a robust data contract system?**

**Answer**

Pin the training view and select the required columns by name. Test the projection against both schemas before the migration. This minimal check accepts added metadata while detecting a renamed label.

```python
def project(row):
    return tuple(row[k] for k in ("user_id", "feature_a", "label"))

row = {"user_id": 7, "feature_a": 2, "label": 1}
assert project(dict(row, region="east")) == project(row)
```

Check types, null rates and point-in-time semantics separately. A column can keep its name while changing meaning.

---

**Q27. Your team trains models using Jupyter notebooks. Experiments are not reproducible and results conflict between team members. Design a reproducibility system.**

**Answer**

Move training into a parameterized entry point. Save the commit, dependency lock, immutable dataset snapshot, split IDs, seeds and metrics with each run. Have a teammate replay a small fixture in a fresh environment. Define tolerances for numeric differences across hardware and compare prediction distributions as well as aggregate scores.

---

**Q28. You're asked to build a feature that predicts user churn, but the label (churned/not) is only known 30 days after the prediction point. How do you handle this temporal challenge?**

**Answer**

At a training cutoff of day 100, the latest fully observed 30-day outcome starts at day 70, assuming immediate reporting. Restrict features to information available at each prediction time, then delay training until labels mature. Apply the same cutoff inside each walk-forward fold. A random split can expose later outcomes to an earlier evaluation.

---

**Q29. Your model training completes successfully but when you load the checkpoint for inference, you get a 5% accuracy drop compared to the last training epoch's validation accuracy. What could cause this?**

**Answer**

Save a fixed batch, its transformed tensors and the logits at the selected checkpoint. Reload in a new process and compare each stage in order. A mismatch before inference implicates preprocessing. Matching tensors with different logits suggest weights, precision or model mode. Matching logits with different accuracy point to label encoding or metric aggregation.

---

**Q30. You're building an ML system that needs to serve predictions in <50ms at p99 while handling 1000 requests/second. The model is a fine-tuned BERT-base. Design the serving architecture.**

**Answer**

Measure throughput by input length and batch size under realistic traffic. A replica sustaining eight requests every 10 ms delivers 800 requests per second before overhead. At a target utilization of 60%, three such replicas supply 1,440 requests per second of planned capacity. Losing one drops that to 960, so test a fourth if the service must survive that failure.

Bound queue time, bucket similar lengths and measure end-to-end p99 under bursts. Check quality and latency together before adopting quantization. Per-stage percentiles cannot simply be added to predict the end-to-end percentile.

## Review questions

**1. When is overlap intentional?**

Predicting tomorrow for returning customers allows past observations of those customers. Reconstruct the features available at each cutoff and withhold later labels.

**2. Where should a scaler learn its mean?**

Fit inside each training fold, then apply the frozen transform to validation. Otherwise the validation distribution influences the fitted representation.

**3. How could a model win on accuracy and lose on log loss?**

Correcting several borderline classifications can increase accuracy while one confident mistake incurs an arbitrarily large negative log probability.
