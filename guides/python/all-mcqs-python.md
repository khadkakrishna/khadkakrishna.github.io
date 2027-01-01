# Python MCQs

> **110 questions** on Python behavior, from mutable defaults and closures to generators, threading and async code.

## Topics {#python}

Predict the output or exception, then select **Show answer** to check your reasoning.

| Topic | Questions |
|---|---|
| [Mutability, identity and references](#python-1) | Q1–Q15 |
| [Classes, scope and expressions](#python-16) | Q16–Q25 |
| [Function arguments, exceptions and dictionaries](#python-26) | Q26–Q31 |
| [Iterators, types and inheritance](#python-32) | Q32–Q40 |
| [Sorting, closures and built-ins](#python-41) | Q41–Q50 |
| [Threads, locks and the GIL](#python-51) | Q51–Q60 |
| [Futures, async and multiprocessing](#python-61) | Q61–Q70 |
| [Copying, memory and context managers](#python-71) | Q71–Q80 |
| [Assignment, collections and exceptions](#python-81) | Q81–Q90 |
| [Iteration, scope and Boolean logic](#python-91) | Q91–Q98 |
| [Concurrency and object behavior](#python-99) | Q99–Q110 |

---

## Mutability, identity and references {#python-1}

### 1. Mutable Default Argument

```python
def add_item(item, lst=[]):
    lst.append(item)
    return lst

print(add_item(1))
print(add_item(2))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
[1]
[1, 2]
```

#### Why?

Default arguments are evaluated **once** when the function is defined.

Correct:

```python
def add_item(item, lst=None):
    if lst is None:
        lst = []
    lst.append(item)
    return lst
```

</details>

---

### 2. List Multiplication Trap

```python
arr = [[0] * 3] * 3

arr[0][0] = 1

print(arr)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
[
 [1,0,0],
 [1,0,0],
 [1,0,0]
]
```

#### Why?

All rows reference the same inner list.

Correct:

```python
arr = [[0] * 3 for _ in range(3)]
```

</details>

---

### 3. is vs ==

```python
a = [1,2]
b = [1,2]

print(a == b)
print(a is b)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
True
False
```

`==` → value equality

`is` → object identity

</details>

---

### 4. Integer Caching

```python
a = 256
b = 256

print(a is b)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
True
```

But:

```python
a = 257
b = 257

print(a is b)
```

Can vary by implementation.

Never use `is` for numeric equality.

</details>

---

### 5. Tuple Mutability Trick

```python
t = ([1,2], [3,4])

t[0].append(5)

print(t)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
([1,2,5], [3,4])
```

Tuple is immutable, but objects inside may be mutable.

</details>

---

### 6. Late Binding Closure

```python
funcs = []

for i in range(3):
    funcs.append(lambda: i)

print([f() for f in funcs])
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
[2,2,2]
```

Not:

```python
[0,1,2]
```

Fix:

```python
funcs.append(lambda i=i: i)
```

</details>

---

### 7. Scope Question

```python
x = 10

def func():
    print(x)
    x = 20

func()
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
UnboundLocalError
```

Python sees assignment and treats `x` as local.

</details>

---

### 8. Generator Exhaustion

```python
g = (x*x for x in range(3))

print(list(g))
print(list(g))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
[0,1,4]
[]
```

Generators are consumed once.

</details>

---

### 9. Dictionary Key Trick

```python
d = {}

d[True] = "A"
d[1] = "B"

print(d)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
{True: 'B'}
```

Because:

```python
True == 1
```

and hash values are same.

</details>

---

### 10. Empty List Check

```python
lst = []

if lst:
    print("Yes")
else:
    print("No")
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
No
```

Falsy values:

```python
[]
{}
()
0
0.0
''
None
False
```

</details>

---

### 11. Set Duplicate Removal

```python
print(len(set([1,1.0,True])))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
1
```

Because:

```python
1 == 1.0 == True
```

</details>

---

### 12. Shallow Copy

```python
import copy

a = [[1,2],[3,4]]

b = a.copy()

b[0][0] = 100

print(a)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[[100,2],[3,4]]
```

Need:

```python
copy.deepcopy(a)
```

</details>

---

### 13. Finally Always Executes

```python
def f():
    try:
        return 1
    finally:
        return 2

print(f())
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
2
```

Finally overrides return.

</details>

---

### 14. String Interning

```python
a = "hello"
b = "hello"

print(a is b)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Often:

```python
True
```

But don't rely on it.

Always use:

```python
==
```

</details>

---

### 15. Mutable While Iterating

```python
nums = [1,2,3,4]

for n in nums:
    if n % 2 == 0:
        nums.remove(n)

print(nums)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[1,3]
```

Modifying during iteration can skip elements.

</details>

---

## Classes, scope and expressions {#python-16}

### 16. Class Variable vs Instance Variable

```python
class A:
    x = []

a1 = A()
a2 = A()

a1.x.append(1)

print(a2.x)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[1]
```

Shared class variable.

</details>

---

### 17. Exception Order

```python
try:
    1/0
except Exception:
    print("Exception")
except ZeroDivisionError:
    print("Zero")
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Result

It prints `Exception`.

Python runs the first matching handler. `ZeroDivisionError` is a subclass of `Exception`, so the broader handler catches it. Put the specific handler first to print `Zero` instead.

</details>

---

### 18. Walrus Operator

```python
if (n := len([1,2,3])) > 2:
    print(n)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
3
```

Introduced in Python 3.8.

</details>

---

### 19. List Comprehension Scope

```python
x = 10

lst = [x for x in range(3)]

print(x)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output (Python 3):

```python
10
```

In Python 2 it would be 2.

</details>

---

### 20. Hashability

```python
s = set()

s.add([1,2])
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
TypeError
```

Lists are mutable and unhashable.

Works:

```python
s.add((1,2))
```

</details>

---

### 21. Strange Equality

```python
print(float('nan') == float('nan'))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
False
```

NaN is not equal to itself.

Check using:

```python
import math

math.isnan(x)
```

</details>

---

### 22. Chained Comparison

```python
print(1 < 2 < 3)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
True
```

Equivalent to:

```python
1 < 2 and 2 < 3
```

</details>

---

### 23. Tuple Comma Trick

```python
a = (1)
b = (1,)

print(type(a))
print(type(b))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
int
tuple
```

Comma creates tuple, not parentheses.

</details>

---

### 24. Negative Zero

```python
print(-0 == 0)
print(hash(-0))
print(hash(0))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
True
0
0
```

</details>

---

### 25. Deep Python Interview Favorite

```python
a = [1,2,3]

b = a

a += [4]

print(a)
print(b)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[1,2,3,4]
[1,2,3,4]
```

Because list `+=` mutates in place.

Now compare:

```python
a = (1,2,3)

b = a

a += (4,)

print(a)
print(b)
```

Output:

```python
(1,2,3,4)
(1,2,3)
```

Tuple is immutable, so a new object is created.

</details>

---

These are exactly the kinds of Python questions that appear in interviews for senior engineering roles because they test whether you understand Python's object model, not just syntax.


Here are some **more advanced Python interview traps** that frequently appear in senior engineer interviews.

---

## Function arguments, exceptions and dictionaries {#python-26}

### 26. Mutable Dictionary Keys

```python
d = {}

key = [1,2]

d[key] = "hello"
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Result

```python
TypeError: unhashable type: 'list'
```

Why?

Dictionary keys must be **hashable** (immutable).

Works:

```python
d[(1,2)] = "hello"
```

</details>

---

### 27. Function Argument Passing

```python
def func(x):
    x += [4]

a = [1,2,3]

func(a)

print(a)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[1,2,3,4]
```

Now:

```python
def func(x):
    x = x + [4]

a = [1,2,3]

func(a)

print(a)
```

Output:

```python
[1,2,3]
```

Why?

* `+=` mutates existing object.
* `x = x + [4]` creates new object.

</details>

---

### 28. Dictionary Iteration

```python
d = {"a":1, "b":2}

for k in d:
    del d[k]
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
RuntimeError:
dictionary changed size during iteration
```

Correct:

```python
for k in list(d.keys()):
    del d[k]
```

</details>

---

### 29. try/finally Return

```python
def f():
    try:
        return "try"
    finally:
        print("finally")

print(f())
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
finally
try
```

---

Now:

```python
def f():
    try:
        return "try"
    finally:
        raise Exception()
```

Output:

```python
Exception
```

The exception overrides the return.

</details>

---

### 30. else with try

```python
try:
    print("A")
except:
    print("B")
else:
    print("C")
finally:
    print("D")
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
A
C
D
```

Many people forget `else`.

`else` runs only if no exception occurred.

</details>

---

### 31. Dictionary View Object

```python
d = {"a":1}

keys = d.keys()

d["b"] = 2

print(keys)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
dict_keys(['a', 'b'])
```

Why?

`keys()` returns a dynamic view, not a copy.

</details>

---

## Iterators, types and inheritance {#python-32}

### 32. Any vs All

```python
print(any([0, "", None, False]))
print(all([1, True, "abc"]))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
False
True
```

---

Trick:

```python
print(all([]))
```

Output:

```python
True
```

(Vacuous truth)

</details>

---

### 33. String Multiplication

```python
print("ab" * 3)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
ababab
```

Now:

```python
print([[]] * 3)
```

Output:

```python
[[], [], []]
```

Looks fine.

But:

```python
arr = [[]] * 3

arr[0].append(1)

print(arr)
```

Output:

```python
[[1], [1], [1]]
```

Same reference issue.

</details>

---

### 34. Generator Function

```python
def f():
    yield 1
    yield 2

g = f()

print(next(g))
print(next(g))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
1
2
```

Now:

```python
print(next(g))
```

Output:

```python
StopIteration
```

</details>

---

### 35. Enumerate Start Value

```python
for i,v in enumerate(["a","b"], start=1):
    print(i,v)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
1 a
2 b
```

Useful but often forgotten.

</details>

---

### 36. Zip Exhaustion

```python
a = [1,2,3]
b = [4,5]

print(list(zip(a,b)))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[(1,4),(2,5)]
```

Stops at shortest iterable.

</details>

---

### 37. Class Attribute Lookup

```python
class A:
    x = 1

a = A()

a.x = 2

print(A.x)
print(a.x)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
1
2
```

Instance attribute shadows class attribute.

</details>

---

### 38. Method Resolution Order

```python
class A:
    def f(self):
        print("A")

class B(A):
    def f(self):
        print("B")

class C(A):
    def f(self):
        print("C")

class D(B,C):
    pass

D().f()
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
B
```

MRO:

```python
D → B → C → A
```

</details>

---

### 39. isinstance vs type

```python
class A:
    pass

class B(A):
    pass

b = B()

print(type(b) == A)
print(isinstance(b, A))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
False
True
```

</details>

---

### 40. Open File Resource Leak

```python
f = open("file.txt")
```

Interview Question:

"When is file closed?"

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Answer:

Not guaranteed immediately.

Use:

```python
with open("file.txt") as f:
    ...
```

</details>

---

## Sorting, closures and built-ins {#python-41}

### 41. Sorting with None

```python
arr = [1, None, 2]

arr.sort()
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
TypeError
```

Python 3 doesn't compare unrelated types.

</details>

---

### 42. Lambda in Loop

```python
funcs = []

for i in range(5):
    funcs.append(lambda: i)

print(funcs[0]())
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
4
```

Classic closure trap.

</details>

---

### 43. Default Dict Trap

```python
from collections import defaultdict

d = defaultdict(list)

d["a"].append(1)

print(d)
```

What does this print, and why does the first access to `d["a"]` succeed?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
defaultdict(<class 'list'>,
{'a':[1]})
```

The default factory calls `list()` to create and store an empty list for the missing key.

</details>

---

### 44. *args and **kwargs

```python
def f(*args, **kwargs):
    print(args)
    print(kwargs)

f(1,2,x=3,y=4)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
(1,2)
{'x':3,'y':4}
```

</details>

---

### 45. Identity of Empty Tuples

```python
a = ()
b = ()

print(a is b)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
True
```

CPython interns empty tuples.

</details>

---

### 46. Slice Assignment

```python
a = [1,2,3]

b = a

a[:] = [4,5]

print(a)
print(b)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[4,5]
[4,5]
```

Mutates original list.

---

Compare:

```python
a = [1,2,3]

b = a

a = [4,5]

print(b)
```

Output:

```python
[1,2,3]
```

</details>

---

### 47. Reversed Iterator

```python
r = reversed([1,2,3])

print(list(r))
print(list(r))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[3,2,1]
[]
```

Iterator exhausted.

</details>

---

### 48. Boolean Arithmetic

```python
print(True + True)
print(False + True)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
2
1
```

Because:

```python
True == 1
False == 0
```

</details>

---

### 49. Dictionary Merge

```python
d1 = {"a":1}
d2 = {"a":2}

print({**d1, **d2})
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
{'a':2}
```

Right-most wins.

</details>

---

### 50. Most Common Senior-Level Question

```python
a = [1,2,3]

print(a[::-1])
```

What does this print? Does it reverse the list in place?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[3,2,1]
```

The slice creates a new list. The original list keeps its order.

In-place:

```python
a.reverse()
```

or

```python
a[:] = a[::-1]
```

</details>

---

#### One-Liner Rapid Fire

Predict outputs:

```python
bool("False")
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

→ `True`

</details>

---

```python
len({1,1,1,1})
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

→ `1`

</details>

---

```python
[1,2] + [3]
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

→ `[1,2,3]`

</details>

---

```python
[1,2] * 2
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

→ `[1,2,1,2]`

</details>

---

```python
"5" * 3
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

→ `"555"`

</details>

---

```python
3 * [1]
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

→ `[1,1,1]`

</details>

---

```python
{} == dict()
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

→ `True`

</details>

---

```python
bool({})
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

→ `False`

</details>

---

```python
bool(set())
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

→ `False`

</details>

---

```python
min("abc")
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

→ `'a'`

(lexicographical ordering)

</details>

These are the kinds of questions interviewers use to test whether you understand Python internals, references, mutability, iterators, scope, and object identity rather than just being able to write syntax.

Now we're getting into the kinds of Python questions that show up in **senior backend, data engineering, and platform engineering interviews**.

---

## Threads, locks and the GIL {#python-51}

### 51. GIL Question

```python
import threading

count = 0

def increment():
    global count
    for _ in range(100000):
        count += 1

t1 = threading.Thread(target=increment)
t2 = threading.Thread(target=increment)

t1.start()
t2.start()

t1.join()
t2.join()

print(count)
```

Question:

Will output always be:

```python
200000
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

**No.**

`count += 1` is not atomic.

Race condition exists.

Possible outputs:

```python
198765
199834
200000
...
```

Need:

```python
threading.Lock()
```

</details>

---

### 52. Is List Append Thread Safe?

```python
lst = []

def worker():
    for i in range(100000):
        lst.append(i)
```

Question:

Can append corrupt the list?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

In CPython:

```python
list.append()
```

is atomic due to GIL.

List won't be corrupted.

However:

```python
if len(lst) < 100:
    lst.append(x)
```

is NOT atomic.

</details>

---

### 53. Deadlock

```python
lock1.acquire()
lock2.acquire()
```

Thread 1.

```python
lock2.acquire()
lock1.acquire()
```

Thread 2.

What happens if each thread acquires its first lock before either requests its second?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Classic deadlock.

Both wait forever.

</details>

---

### 54. Lock vs RLock

```python
lock = threading.Lock()

lock.acquire()
lock.acquire()
```

What happens on the second call to `acquire()`? How would using `threading.RLock()` change the result?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Deadlock.

---

Now:

```python
lock = threading.RLock()

lock.acquire()
lock.acquire()
```

Works.

RLock = Reentrant Lock.

Same thread can acquire multiple times.

</details>

---

### 55. Multiprocessing vs Multithreading

Question:

Which is faster for CPU-intensive tasks?

```python
threading
```

or

```python
multiprocessing
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Usually:

```python
multiprocessing
```

Because each process has its own Python interpreter and GIL.

---

Example:

```python
finding primes
image processing
matrix multiplication
```

→ multiprocessing

</details>

---

### 56. I/O Bound vs CPU Bound

Would you choose threads, async I/O or multiprocessing for each task?

1. Downloading 10,000 URLs.
2. Computing Fibonacci(45) 100 times in pure Python.

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

1. **Threads or async I/O** let other downloads progress while one waits for the network.
2. **Multiprocessing** lets separate CPU cores run the computations in parallel on a GIL-enabled Python build.

</details>

---

### 57. Queue Thread Safety

```python
from queue import Queue

q = Queue()
```

Question:

Need lock?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

No.

Queue is thread-safe.

Very common interview question.

</details>

---

### 58. What Does GIL Protect?

Question:

Does GIL prevent race conditions?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

No.

Big misconception.

GIL only ensures:

```text
One thread executes Python bytecode at a time
```

Race conditions still happen.

</details>

---

### 59. Atomic Operations

Which of these operations are typically atomic in CPython with the GIL enabled?

```python
a = b
```

```python
lst.append(x)
```

```python
count += 1
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

A simple name assignment and a single built-in list append are generally atomic under the GIL. The increment reads a value, adds one and stores the result. Use a lock when threads update a shared counter.

</details>

---

### 60. Daemon Threads

```python
import threading
import time

def worker():
    while True:
        print("working")

t = threading.Thread(
    target=worker,
    daemon=True
)

t.start()

time.sleep(1)

print("done")
```

Question:

What happens?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Program exits.

Daemon threads don't keep process alive.

</details>

---

## Futures, async and multiprocessing {#python-61}

### 61. Future Result

```python
from concurrent.futures import ThreadPoolExecutor

executor = ThreadPoolExecutor()

future = executor.submit(lambda: 10)

print(future.result())
```

What does this print? What happens if the task is still running when `result()` is called?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

```python
10
```

`result()` waits for the task to finish before returning its value.

</details>

---

### 62. Async Function Trap

```python
async def f():
    return 1

print(f())
```

Output?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

```python
<coroutine object ...>
```

Not:

```python
1
```

Need:

```python
await f()
```

</details>

---

### 63. Async Sleep

```python
asyncio.sleep(1)
```

Question:

Does it block?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

No.

Suspends coroutine.

Event loop can run others.

</details>

---

### 64. Time Sleep in Async

```python
async def worker():
    time.sleep(5)
```

What happens to other tasks on the same event loop while this call runs?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Blocks entire event loop.

Should use:

```python
await asyncio.sleep(5)
```

</details>

---

### 65. ThreadPool Execution Order

```python
executor.map(func, [1,2,3,4])
```

Do tasks finish in order? Does `map()` yield results in order?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Tasks can finish in any order. `map()` yields results in input order.

</details>

---

### 66. ThreadPool vs ProcessPool

Question:

```python
ThreadPoolExecutor
```

or

```python
ProcessPoolExecutor
```

for:

```python
Pandas ETL
Spark Driver CPU Work
Heavy JSON Parsing
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Usually:

```python
ProcessPoolExecutor
```

for CPU-heavy workloads.

</details>

---

### 67. Mutable Shared State

```python
balance = 100

def withdraw():
    global balance

    if balance >= 50:
        balance -= 50
```

If two threads call `withdraw()` simultaneously, what final balances are possible?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Possible:

```python
balance = 0
```

or

```python
balance = 50
```

Race condition.

Need lock.

</details>

---

### 68. Singleton Thread Safety

```python
if instance is None:
    instance = MyClass()
```

Question:

Safe?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

No.

Two threads may create two objects.

Need synchronization.

</details>

---

### 69. Producer Consumer

```python
producer -> queue
consumer -> queue
```

Question:

Best synchronization primitive?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

```python
queue.Queue
```

Not list.

Not dictionary.

</details>

---

### 70. Multiprocessing Data Sharing

```python
x = 10
```

Main process.

Child modifies:

```python
x = 20
```

Question:

Will parent see 20?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

No.

Processes have separate memory.

Need:

```python
multiprocessing.Queue
multiprocessing.Manager
SharedMemory
```

</details>

---

## Copying, memory and context managers {#python-71}

### 71. Copy vs DeepCopy Interview Favorite

```python
import copy

a = [[1],[2]]

b = copy.copy(a)

b[0].append(10)

print(a)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[[1,10],[2]]
```

Shallow copy copies outer object only.

</details>

---

### 72. Iterator Protocol

Question:

What makes an object iterable?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Must implement:

```python
__iter__()
```

Iterator must implement:

```python
__next__()
```

</details>

---

### 73. Generator Memory Question

```python
nums = [x for x in range(100000000)]
```

vs

```python
nums = (x for x in range(100000000))
```

Which uses less memory?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Generator.

Classic Data Engineering question.

</details>

---

### 74. Context Manager

```python
with open("a.txt") as f:
    ...
```

Question:

What methods are called?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

```python
__enter__()
__exit__()
```

</details>

---

### 75. Thread-safe Counter

Implement a thread-safe counter. Why is relying on the GIL alone risky?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

```python
class Counter:
    def __init__(self):
        self.value = 0
        self.lock = threading.Lock()

    def increment(self):
        with self.lock:
            self.value += 1
```

The lock protects the entire read, increment and write sequence.

</details>

---

### 76. Threading Output Order

```python
import threading

def worker():
    print("A")

for _ in range(5):
    threading.Thread(target=worker).start()
```

Question:

Output order guaranteed?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

No.

Scheduling dependent.

</details>

---

### 77. Python Memory Leak Question

```python
a = []
a.append(a)
```

Question:

Can Python free it?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Yes.

Python's garbage collector handles cyclic references.

Reference counting alone wouldn't.

</details>

---

### 78. `id()` Question

```python
a = [1,2]
b = a

print(id(a) == id(b))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
True
```

Both variables reference same object.

</details>

---

### 79. Decorator Question

```python
def deco(f):
    def wrapper():
        print("before")
        f()
    return wrapper
```

Question:

What is a decorator?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Function that takes another function and returns a function.

</details>

---

### 80. Python Interview Final Boss

```python
def func(val=[]):
    val.append(len(val))
    return val

print(func())
print(func())
print(func())
```

Output?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

```python
[0]
[0,1]
[0,1,2]
```

Reason:

Mutable default argument reused across calls.

This single question tests:

* Function definition time
* Mutability
* References
* Memory model

and still trips up experienced engineers.

These are the kinds of questions that make even senior engineers pause for a few seconds.

</details>

---

## Assignment, collections and exceptions {#python-81}

### 81. Mutable + Tuple

```python
t = (1, 2, [3, 4])

t[2] += [5]

print(t)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

```python
TypeError
```

But surprisingly:

```python
print(t)
```

would show:

```python
(1, 2, [3, 4, 5])
```

Why?

Python first mutates the list (`+=`), then tries to assign it back into the tuple and fails.

One of the most famous Python gotchas.

</details>

---

### 82. Dictionary Key Mutation

```python
class A:
    def __init__(self, x):
        self.x = x

    def __hash__(self):
        return hash(self.x)

    def __eq__(self, other):
        return self.x == other.x

a = A(1)

d = {a: "hello"}

a.x = 2

print(d[a])
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

May raise:

```python
KeyError
```

Never mutate objects used as dictionary keys.

</details>

---

### 83. Closure + Mutable State

```python
def outer():
    x = []

    def inner():
        x.append(1)
        return len(x)

    return inner

f1 = outer()
f2 = outer()

print(f1())
print(f1())
print(f2())
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
1
2
1
```

Each closure gets its own environment.

</details>

---

### 84. Generator + Exception

```python
def gen():
    yield 1
    raise ValueError
    yield 2

g = gen()

print(next(g))
print(next(g))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
1
ValueError
```

Generator stops permanently.

</details>

---

### 85. Multiple Assignment

```python
a = b = []

a.append(1)

print(b)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
[1]
```

Both variables reference the same list.

</details>

---

### 86. Swap Variables

```python
a = 1
b = 2

a, b = b, a

print(a, b)
```

Question:

Is there a temporary variable?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Conceptually yes.

Python internally creates a tuple.

Equivalent to:

```python
temp = (b, a)
a = temp[0]
b = temp[1]
```

</details>

---

### 87. List Comprehension Memory

```python
sum([x*x for x in range(1000000)])
```

vs

```python
sum(x*x for x in range(1000000))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Second uses significantly less memory.

Generator expression.

</details>

---

### 88. Deepcopy Trap

```python
import copy

a = [[1], [2]]

b = copy.deepcopy(a)

b[0].append(10)

print(a)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
[[1], [2]]
```

Completely independent.

</details>

---

### 89. Sorting Key Function

```python
names = ["aaa", "bb", "c"]

names.sort(key=len)

print(names)
```

What does this print, and how many times is `len()` called?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
['c', 'bb', 'aaa']
```

Python calls `len()` once per element.

Python caches keys internally during sorting.

</details>

---

### 90. Finally Overrides Exception

```python
def f():
    try:
        1/0
    finally:
        return "done"

print(f())
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
done
```

ZeroDivisionError disappears.

</details>

---

## Iteration, scope and Boolean logic {#python-91}

### 91. Set Ordering

```python
s = {1,2,3,4}

print(s)
```

Question:

Guaranteed order?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

No.

Sets are unordered collections.

</details>

---

### 92. Chained Assignment

```python
x = y = z = [0]

x.append(1)

print(y)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[0,1]
```

All point to same object.

</details>

---

### 93. Any Generator Execution

```python
def f():
    print("A")
    yield 1

g = f()

print("B")
```

Output?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

```python
B
```

Generator code doesn't execute until iteration starts.

</details>

---

### 94. Iterator vs Iterable

```python
nums = [1,2,3]

it = iter(nums)

print(next(it))
print(next(it))
```

What does this print? Is the list itself an iterator?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
1
2
```

The list is iterable. `iter(nums)` returns a separate iterator that tracks the current position.

</details>

---

### 95. Global Keyword

```python
x = 10

def f():
    global x
    x = 20

f()

print(x)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
20
```

Without `global`, local variable created.

</details>

---

### 96. Nonlocal

```python
def outer():
    x = 10

    def inner():
        nonlocal x
        x = 20

    inner()
    print(x)

outer()
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
20
```

Common closure interview question.

</details>

---

### 97. Boolean Operator Return Value

```python
print(0 or 5)
print(3 and 7)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
5
7
```

Not:

```python
True
True
```

Python returns actual operand.

</details>

---

### 98. Short Circuit

```python
def f():
    print("called")
    return True

print(True or f())
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
True
```

`f()` never runs.

</details>

---

## Concurrency and object behavior {#python-99}

### 99. Thread Race Condition

```python
import threading

counter = 0

def work():
    global counter

    for _ in range(10000):
        counter += 1
```

Question:

Final value after two threads?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Not guaranteed:

```python
20000
```

Race condition despite GIL.

</details>

---

### 100. Lock Granularity

```python
lock.acquire()

for i in range(1000000):
    process(i)

lock.release()
```

Question:

Correct but bad. Why?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

Lock held too long.

Reduces concurrency.

Prefer locking only critical section.

</details>

---

### 101. Async Trap

```python
import asyncio

async def f():
    return 10

result = f()

print(result)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
<coroutine object ...>
```

Need:

```python
await f()
```

or

```python
asyncio.run(f())
```

</details>

---

### 102. Process Memory Sharing

```python
from multiprocessing import Process

x = 0

def worker():
    global x
    x = 10

p = Process(target=worker)
p.start()
p.join()

print(x)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
0
```

Different process memory.

</details>

---

### 103. Decorator Execution Order

```python
def deco(f):
    print("decorating")
    return f

@deco
def hello():
    pass
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
decorating
```

Runs during function definition, not function call.

</details>

---

### 104. Class Variable Mutation

```python
class A:
    nums = []

a = A()
b = A()

a.nums.append(1)

print(b.nums)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
[1]
```

Shared class attribute.

</details>

---

### 105. MRO Question

```python
class A:
    def show(self):
        print("A")

class B(A):
    pass

class C(A):
    def show(self):
        print("C")

class D(B, C):
    pass

D().show()
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Output

```python
C
```

MRO:

```python
D → B → C → A
```

</details>

---

### 106. Hashability

```python
s = set()

s.add((1,2,[3]))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
TypeError
```

Tuple contains mutable list.

Therefore tuple itself becomes unhashable.

</details>

---

### 107. Generator Exhaustion

```python
g = (x for x in range(3))

print(sum(g))
print(sum(g))
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
3
0
```

Generator already consumed.

</details>

---

### 108. Monkey Patching

```python
class A:
    pass

def hello(self):
    return "hello"

A.hello = hello

print(A().hello())
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
hello
```

Methods can be added dynamically at runtime.

</details>

---

### 109. Circular References

```python
a = []
b = []

a.append(b)
b.append(a)
```

Question:

Memory leak?

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

#### Answer

No.

Python's cyclic garbage collector handles this.

</details>

---

### 110. Combined Final Boss

```python
def f(x=[]):
    x.append(len(x))
    return x

a = f()
b = f()

print(a is b)
print(a)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Output:

```python
True
[0,1]
```

Tests:

* Mutable defaults
* References
* Identity (`is`)
* Function definition timing

</details>

If a candidate gets all 30–40 of these right quickly, they usually have a very strong grasp of Python internals, which is what senior data engineering and backend interviews often probe.

## Trace references through a generator

A generator can observe later mutations because it reads objects as it advances. A shallow copy freezes which objects belong to the outer list while leaving the nested lists shared. Compare the three results before reading the output.

```python
rows = [[1], [2]]
lazy = (row[0] for row in rows)
shallow = rows.copy()
snapshot = [row.copy() for row in rows]
rows[0].append(9)
rows[1][0] = 7
print(list(lazy), list(lazy))
print(shallow, snapshot)
```

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

```text
[1, 7] []
[[1, 9], [7]] [[1], [2]]
```

</details>

## Review questions

**1. Why is the second conversion empty?**

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

The first list consumed the single generator iterator to exhaustion.

</details>

**2. Would rebinding rows change the generator source?**

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

The outer iterable is evaluated at creation. Rebinding the name leaves that iterator pointing at the original list.

</details>

**3. When does the snapshot still share state?**

<details class="mcq-answer" markdown="1">
<summary><span>Show answer</span> <span>Hide answer</span></summary>

Copying each row once still shares any mutable objects inside its cells. Choose the copy depth to match the ownership boundary.

</details>
