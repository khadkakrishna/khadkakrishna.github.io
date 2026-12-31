# All Python MCQs — Comprehensive Reference

> **110 questions** covering mutability, references, default arguments, closures, generators, scope, OOP, concurrency, and object behavior. Targeted at Senior Data Engineer and Backend Engineer interviews.

---

## Sections

| # | Topic | Questions |
|---|---|---|
| 1 | Mutability & References | Q1–Q15 |
| 2 | Default Arguments & Closures | Q16–Q23 |
| 3 | Generators & Iterators | Q24–Q31 |
| 4 | Classes, OOP & MRO | Q32–Q39 |
| 5 | Built-in Behaviors & Edge Cases | Q40–Q66 |
| 6 | Decorators & Context Managers | Q67–Q70 |
| 7 | Concurrency: GIL, Threading, Multiprocessing & Async | Q71–Q85 |
| 8 | Object Identity, Memory & Advanced Edge Cases | Q86–Q110 |

---

# 1. Mutable Default Argument

```python
def add_item(item, lst=[]):
    lst.append(item)
    return lst

print(add_item(1))
print(add_item(2))
```

### Output

```python
[1]
[1, 2]
```

### Why?

Default arguments are evaluated **once** when the function is defined.

Correct:

```python
def add_item(item, lst=None):
    if lst is None:
        lst = []
    lst.append(item)
    return lst
```

---

# 2. List Multiplication Trap

```python
arr = [[0] * 3] * 3

arr[0][0] = 1

print(arr)
```

### Output

```python
[
 [1,0,0],
 [1,0,0],
 [1,0,0]
]
```

### Why?

All rows reference the same inner list.

Correct:

```python
arr = [[0] * 3 for _ in range(3)]
```

---

# 3. is vs ==

```python
a = [1,2]
b = [1,2]

print(a == b)
print(a is b)
```

### Output

```python
True
False
```

`==` → value equality

`is` → object identity

---

# 4. Integer Caching

```python
a = 256
b = 256

print(a is b)
```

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

---

# 5. Tuple Mutability Trick

```python
t = ([1,2], [3,4])

t[0].append(5)

print(t)
```

### Output

```python
([1,2,5], [3,4])
```

Tuple is immutable, but objects inside may be mutable.

---

# 6. Late Binding Closure

```python
funcs = []

for i in range(3):
    funcs.append(lambda: i)

print([f() for f in funcs])
```

### Output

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

---

# 7. Scope Question

```python
x = 10

def func():
    print(x)
    x = 20

func()
```

### Output

```python
UnboundLocalError
```

Python sees assignment and treats `x` as local.

---

# 8. Generator Exhaustion

```python
g = (x*x for x in range(3))

print(list(g))
print(list(g))
```

### Output

```python
[0,1,4]
[]
```

Generators are consumed once.

---

# 9. Dictionary Key Trick

```python
d = {}

d[True] = "A"
d[1] = "B"

print(d)
```

### Output

```python
{True: 'B'}
```

Because:

```python
True == 1
```

and hash values are same.

---

# 10. Empty List Check

```python
lst = []

if lst:
    print("Yes")
else:
    print("No")
```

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

---

# 11. Set Duplicate Removal

```python
print(len(set([1,1.0,True])))
```

Output:

```python
1
```

Because:

```python
1 == 1.0 == True
```

---

# 12. Shallow Copy

```python
import copy

a = [[1,2],[3,4]]

b = a.copy()

b[0][0] = 100

print(a)
```

Output:

```python
[[100,2],[3,4]]
```

Need:

```python
copy.deepcopy(a)
```

---

# 13. Finally Always Executes

```python
def f():
    try:
        return 1
    finally:
        return 2

print(f())
```

Output:

```python
2
```

Finally overrides return.

---

# 14. String Interning

```python
a = "hello"
b = "hello"

print(a is b)
```

Often:

```python
True
```

But don't rely on it.

Always use:

```python
==
```

---

# 15. Mutable While Iterating

```python
nums = [1,2,3,4]

for n in nums:
    if n % 2 == 0:
        nums.remove(n)

print(nums)
```

Output:

```python
[1,3]
```

Modifying during iteration can skip elements.

---

# 16. Class Variable vs Instance Variable

```python
class A:
    x = []

a1 = A()
a2 = A()

a1.x.append(1)

print(a2.x)
```

Output:

```python
[1]
```

Shared class variable.

---

# 17. Exception Order

```python
try:
    1/0
except Exception:
    print("Exception")
except ZeroDivisionError:
    print("Zero")
```

### Result

Syntax Error

Specific exceptions must come first.

---

# 18. Walrus Operator

```python
if (n := len([1,2,3])) > 2:
    print(n)
```

Output:

```python
3
```

Introduced in Python 3.8.

---

# 19. List Comprehension Scope

```python
x = 10

lst = [x for x in range(3)]

print(x)
```

Output (Python 3):

```python
10
```

In Python 2 it would be 2.

---

# 20. Hashability

```python
s = set()

s.add([1,2])
```

Output:

```python
TypeError
```

Lists are mutable and unhashable.

Works:

```python
s.add((1,2))
```

---

# 21. Strange Equality

```python
print(float('nan') == float('nan'))
```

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

---

# 22. Chained Comparison

```python
print(1 < 2 < 3)
```

Output:

```python
True
```

Equivalent to:

```python
1 < 2 and 2 < 3
```

---

# 23. Tuple Comma Trick

```python
a = (1)
b = (1,)

print(type(a))
print(type(b))
```

Output:

```python
int
tuple
```

Comma creates tuple, not parentheses.

---

# 24. Negative Zero

```python
print(-0 == 0)
print(hash(-0))
print(hash(0))
```

Output:

```python
True
0
0
```

---

# 25. Deep Python Interview Favorite

```python
a = [1,2,3]

b = a

a += [4]

print(a)
print(b)
```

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

---

These are exactly the kinds of Python questions that appear in interviews for senior engineering roles because they test whether you understand Python's object model, not just syntax.


Here are some **more advanced Python interview traps** that frequently appear in senior engineer interviews.

---

# 26. Mutable Dictionary Keys

```python
d = {}

key = [1,2]

d[key] = "hello"
```

### Result

```python
TypeError: unhashable type: 'list'
```

Why?

Dictionary keys must be **hashable** (immutable).

Works:

```python
d[(1,2)] = "hello"
```

---

# 27. Function Argument Passing

```python
def func(x):
    x += [4]

a = [1,2,3]

func(a)

print(a)
```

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

---

# 28. Dictionary Iteration

```python
d = {"a":1, "b":2}

for k in d:
    del d[k]
```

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

---

# 29. try/finally Return

```python
def f():
    try:
        return "try"
    finally:
        print("finally")

print(f())
```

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

---

# 30. else with try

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

Output:

```python
A
C
D
```

Many people forget `else`.

`else` runs only if no exception occurred.

---

# 31. Dictionary View Object

```python
d = {"a":1}

keys = d.keys()

d["b"] = 2

print(keys)
```

Output:

```python
dict_keys(['a', 'b'])
```

Why?

`keys()` returns a dynamic view, not a copy.

---

# 32. Any vs All

```python
print(any([0, "", None, False]))
print(all([1, True, "abc"]))
```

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

---

# 33. String Multiplication

```python
print("ab" * 3)
```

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

---

# 34. Generator Function

```python
def f():
    yield 1
    yield 2

g = f()

print(next(g))
print(next(g))
```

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

---

# 35. Enumerate Start Value

```python
for i,v in enumerate(["a","b"], start=1):
    print(i,v)
```

Output:

```python
1 a
2 b
```

Useful but often forgotten.

---

# 36. Zip Exhaustion

```python
a = [1,2,3]
b = [4,5]

print(list(zip(a,b)))
```

Output:

```python
[(1,4),(2,5)]
```

Stops at shortest iterable.

---

# 37. Class Attribute Lookup

```python
class A:
    x = 1

a = A()

a.x = 2

print(A.x)
print(a.x)
```

Output:

```python
1
2
```

Instance attribute shadows class attribute.

---

# 38. Method Resolution Order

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

Output:

```python
B
```

MRO:

```python
D → B → C → A
```

---

# 39. isinstance vs type

```python
class A:
    pass

class B(A):
    pass

b = B()

print(type(b) == A)
print(isinstance(b, A))
```

Output:

```python
False
True
```

---

# 40. Open File Resource Leak

```python
f = open("file.txt")
```

Interview Question:

"When is file closed?"

Answer:

Not guaranteed immediately.

Use:

```python
with open("file.txt") as f:
    ...
```

---

# 41. Sorting with None

```python
arr = [1, None, 2]

arr.sort()
```

Output:

```python
TypeError
```

Python 3 doesn't compare unrelated types.

---

# 42. Lambda in Loop

```python
funcs = []

for i in range(5):
    funcs.append(lambda: i)

print(funcs[0]())
```

Output:

```python
4
```

Classic closure trap.

---

# 43. Default Dict Trap

```python
from collections import defaultdict

d = defaultdict(list)

d["a"].append(1)

print(d)
```

Output:

```python
defaultdict(<class 'list'>,
{'a':[1]})
```

Question:

Why no KeyError?

Because list() is automatically called.

---

# 44. *args and **kwargs

```python
def f(*args, **kwargs):
    print(args)
    print(kwargs)

f(1,2,x=3,y=4)
```

Output:

```python
(1,2)
{'x':3,'y':4}
```

---

# 45. Identity of Empty Tuples

```python
a = ()
b = ()

print(a is b)
```

Output:

```python
True
```

CPython interns empty tuples.

---

# 46. Slice Assignment

```python
a = [1,2,3]

b = a

a[:] = [4,5]

print(a)
print(b)
```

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

---

# 47. Reversed Iterator

```python
r = reversed([1,2,3])

print(list(r))
print(list(r))
```

Output:

```python
[3,2,1]
[]
```

Iterator exhausted.

---

# 48. Boolean Arithmetic

```python
print(True + True)
print(False + True)
```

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

---

# 49. Dictionary Merge

```python
d1 = {"a":1}
d2 = {"a":2}

print({**d1, **d2})
```

Output:

```python
{'a':2}
```

Right-most wins.

---

# 50. Most Common Senior-Level Question

```python
a = [1,2,3]

print(a[::-1])
```

Output:

```python
[3,2,1]
```

Question:

Does this reverse in-place?

Answer:

No.

Creates a new list.

In-place:

```python
a.reverse()
```

or

```python
a[:] = a[::-1]
```

---

### One-Liner Rapid Fire

Predict outputs:

```python
bool("False")
```

→ `True`

---

```python
len({1,1,1,1})
```

→ `1`

---

```python
[1,2] + [3]
```

→ `[1,2,3]`

---

```python
[1,2] * 2
```

→ `[1,2,1,2]`

---

```python
"5" * 3
```

→ `"555"`

---

```python
3 * [1]
```

→ `[1,1,1]`

---

```python
{} == dict()
```

→ `True`

---

```python
bool({})
```

→ `False`

---

```python
bool(set())
```

→ `False`

---

```python
min("abc")
```

→ `'a'`

(lexicographical ordering)

These are the kinds of questions interviewers use to test whether you understand Python internals, references, mutability, iterators, scope, and object identity rather than just being able to write syntax.

Now we're getting into the kinds of Python questions that show up in **senior backend, data engineering, and platform engineering interviews**.

---

# 51. GIL Question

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

### Answer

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

---

# 52. Is List Append Thread Safe?

```python
lst = []

def worker():
    for i in range(100000):
        lst.append(i)
```

Question:

Can append corrupt the list?

### Answer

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

---

# 53. Deadlock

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

Question?

### Answer

Classic deadlock.

Both wait forever.

---

# 54. Lock vs RLock

```python
lock = threading.Lock()

lock.acquire()
lock.acquire()
```

Result?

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

---

# 55. Multiprocessing vs Multithreading

Question:

Which is faster for CPU-intensive tasks?

```python
threading
```

or

```python
multiprocessing
```

### Answer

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

---

# 56. I/O Bound vs CPU Bound

Question:

Which is better?

Downloading 10,000 URLs.

### Answer

Threads or AsyncIO.

Reason:

Most time spent waiting for network.

---

Question:

Computing Fibonacci(45) 100 times.

### Answer

Multiprocessing.

CPU bound.

---

# 57. Queue Thread Safety

```python
from queue import Queue

q = Queue()
```

Question:

Need lock?

### Answer

No.

Queue is thread-safe.

Very common interview question.

---

# 58. What Does GIL Protect?

Question:

Does GIL prevent race conditions?

### Answer

No.

Big misconception.

GIL only ensures:

```text
One thread executes Python bytecode at a time
```

Race conditions still happen.

---

# 59. Atomic Operations

Which are atomic in CPython?

```python
a = b
```

Generally yes.

```python
lst.append(x)
```

Generally yes.

```python
count += 1
```

No.

Because:

```python
LOAD
ADD
STORE
```

multiple bytecodes.

---

# 60. Daemon Threads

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

### Answer

Program exits.

Daemon threads don't keep process alive.

---

# 61. Future Result

```python
from concurrent.futures import ThreadPoolExecutor

executor = ThreadPoolExecutor()

future = executor.submit(lambda: 10)

print(future.result())
```

Output?

```python
10
```

Question:

What does result() do?

### Answer

Blocks until completion.

---

# 62. Async Function Trap

```python
async def f():
    return 1

print(f())
```

Output?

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

---

# 63. Async Sleep

```python
asyncio.sleep(1)
```

Question:

Does it block?

### Answer

No.

Suspends coroutine.

Event loop can run others.

---

# 64. Time Sleep in Async

```python
async def worker():
    time.sleep(5)
```

Question?

### Answer

Blocks entire event loop.

Should use:

```python
await asyncio.sleep(5)
```

---

# 65. ThreadPool Execution Order

```python
executor.map(func, [1,2,3,4])
```

Question:

Do tasks finish in order?

### Answer

No.

Question:

Do results come back in order?

### Answer

Yes.

`map()` preserves input order.

---

# 66. ThreadPool vs ProcessPool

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

Usually:

```python
ProcessPoolExecutor
```

for CPU-heavy workloads.

---

# 67. Mutable Shared State

```python
balance = 100

def withdraw():
    global balance

    if balance >= 50:
        balance -= 50
```

Two threads call simultaneously.

Question?

### Answer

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

---

# 68. Singleton Thread Safety

```python
if instance is None:
    instance = MyClass()
```

Question:

Safe?

### Answer

No.

Two threads may create two objects.

Need synchronization.

---

# 69. Producer Consumer

```python
producer -> queue
consumer -> queue
```

Question:

Best synchronization primitive?

### Answer

```python
queue.Queue
```

Not list.

Not dictionary.

---

# 70. Multiprocessing Data Sharing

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

### Answer

No.

Processes have separate memory.

Need:

```python
multiprocessing.Queue
multiprocessing.Manager
SharedMemory
```

---

# 71. Copy vs DeepCopy Interview Favorite

```python
import copy

a = [[1],[2]]

b = copy.copy(a)

b[0].append(10)

print(a)
```

Output:

```python
[[1,10],[2]]
```

Shallow copy copies outer object only.

---

# 72. Iterator Protocol

Question:

What makes an object iterable?

Must implement:

```python
__iter__()
```

Iterator must implement:

```python
__next__()
```

---

# 73. Generator Memory Question

```python
nums = [x for x in range(100000000)]
```

vs

```python
nums = (x for x in range(100000000))
```

Which uses less memory?

Generator.

Classic Data Engineering question.

---

# 74. Context Manager

```python
with open("a.txt") as f:
    ...
```

Question:

What methods are called?

### Answer

```python
__enter__()
__exit__()
```

---

# 75. Thread-safe Counter

Question:

Implement thread-safe counter.

```python
class Counter:
    def __init__(self):
        self.value = 0
        self.lock = threading.Lock()

    def increment(self):
        with self.lock:
            self.value += 1
```

Interviewers often ask:

"Why not rely on GIL?"

Answer:

Because increment is not atomic.

---

# 76. Threading Output Order

```python
import threading

def worker():
    print("A")

for _ in range(5):
    threading.Thread(target=worker).start()
```

Question:

Output order guaranteed?

### Answer

No.

Scheduling dependent.

---

# 77. Python Memory Leak Question

```python
a = []
a.append(a)
```

Question:

Can Python free it?

### Answer

Yes.

Python's garbage collector handles cyclic references.

Reference counting alone wouldn't.

---

# 78. `id()` Question

```python
a = [1,2]
b = a

print(id(a) == id(b))
```

Output:

```python
True
```

Both variables reference same object.

---

# 79. Decorator Question

```python
def deco(f):
    def wrapper():
        print("before")
        f()
    return wrapper
```

Question:

What is a decorator?

### Answer

Function that takes another function and returns a function.

---

# 80. Python Interview Final Boss

```python
def func(val=[]):
    val.append(len(val))
    return val

print(func())
print(func())
print(func())
```

Output?

### Answer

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

---

# 81. Mutable + Tuple

```python
t = (1, 2, [3, 4])

t[2] += [5]

print(t)
```

### Answer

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

---

# 82. Dictionary Key Mutation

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

### Answer

May raise:

```python
KeyError
```

Never mutate objects used as dictionary keys.

---

# 83. Closure + Mutable State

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

### Output

```python
1
2
1
```

Each closure gets its own environment.

---

# 84. Generator + Exception

```python
def gen():
    yield 1
    raise ValueError
    yield 2

g = gen()

print(next(g))
print(next(g))
```

### Output

```python
1
ValueError
```

Generator stops permanently.

---

# 85. Multiple Assignment

```python
a = b = []

a.append(1)

print(b)
```

### Output

```python
[1]
```

Both variables reference the same list.

---

# 86. Swap Variables

```python
a = 1
b = 2

a, b = b, a

print(a, b)
```

Question:

Is there a temporary variable?

### Answer

Conceptually yes.

Python internally creates a tuple.

Equivalent to:

```python
temp = (b, a)
a = temp[0]
b = temp[1]
```

---

# 87. List Comprehension Memory

```python
sum([x*x for x in range(1000000)])
```

vs

```python
sum(x*x for x in range(1000000))
```

### Answer

Second uses significantly less memory.

Generator expression.

---

# 88. Deepcopy Trap

```python
import copy

a = [[1], [2]]

b = copy.deepcopy(a)

b[0].append(10)

print(a)
```

### Output

```python
[[1], [2]]
```

Completely independent.

---

# 89. Sorting Key Function

```python
names = ["aaa", "bb", "c"]

names.sort(key=len)

print(names)
```

Output:

```python
['c', 'bb', 'aaa']
```

Question:

How many times is `len()` called?

### Answer

Once per element.

Python caches keys internally during sorting.

---

# 90. Finally Overrides Exception

```python
def f():
    try:
        1/0
    finally:
        return "done"

print(f())
```

### Output

```python
done
```

ZeroDivisionError disappears.

---

# 91. Set Ordering

```python
s = {1,2,3,4}

print(s)
```

Question:

Guaranteed order?

### Answer

No.

Sets are unordered collections.

---

# 92. Chained Assignment

```python
x = y = z = [0]

x.append(1)

print(y)
```

Output:

```python
[0,1]
```

All point to same object.

---

# 93. Any Generator Execution

```python
def f():
    print("A")
    yield 1

g = f()

print("B")
```

Output?

### Answer

```python
B
```

Generator code doesn't execute until iteration starts.

---

# 94. Iterator vs Iterable

```python
nums = [1,2,3]

it = iter(nums)

print(next(it))
print(next(it))
```

Output:

```python
1
2
```

Question:

Is list an iterator?

### Answer

No.

List is iterable.

Iterator is returned by `iter()`.

---

# 95. Global Keyword

```python
x = 10

def f():
    global x
    x = 20

f()

print(x)
```

Output:

```python
20
```

Without `global`, local variable created.

---

# 96. Nonlocal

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

Output:

```python
20
```

Common closure interview question.

---

# 97. Boolean Operator Return Value

```python
print(0 or 5)
print(3 and 7)
```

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

---

# 98. Short Circuit

```python
def f():
    print("called")
    return True

print(True or f())
```

Output:

```python
True
```

`f()` never runs.

---

# 99. Thread Race Condition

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

### Answer

Not guaranteed:

```python
20000
```

Race condition despite GIL.

---

# 100. Lock Granularity

```python
lock.acquire()

for i in range(1000000):
    process(i)

lock.release()
```

Question:

Correct but bad. Why?

### Answer

Lock held too long.

Reduces concurrency.

Prefer locking only critical section.

---

# 101. Async Trap

```python
import asyncio

async def f():
    return 10

result = f()

print(result)
```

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

---

# 102. Process Memory Sharing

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

Output:

```python
0
```

Different process memory.

---

# 103. Decorator Execution Order

```python
def deco(f):
    print("decorating")
    return f

@deco
def hello():
    pass
```

Output:

```python
decorating
```

Runs during function definition, not function call.

---

# 104. Class Variable Mutation

```python
class A:
    nums = []

a = A()
b = A()

a.nums.append(1)

print(b.nums)
```

Output:

```python
[1]
```

Shared class attribute.

---

# 105. MRO Question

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

### Output

```python
C
```

MRO:

```python
D → B → C → A
```

---

# 106. Hashability

```python
s = set()

s.add((1,2,[3]))
```

Output:

```python
TypeError
```

Tuple contains mutable list.

Therefore tuple itself becomes unhashable.

---

# 107. Generator Exhaustion

```python
g = (x for x in range(3))

print(sum(g))
print(sum(g))
```

Output:

```python
3
0
```

Generator already consumed.

---

# 108. Monkey Patching

```python
class A:
    pass

def hello(self):
    return "hello"

A.hello = hello

print(A().hello())
```

Output:

```python
hello
```

Methods can be added dynamically at runtime.

---

# 109. Circular References

```python
a = []
b = []

a.append(b)
b.append(a)
```

Question:

Memory leak?

### Answer

No.

Python's cyclic garbage collector handles this.

---

# 110. Combined Final Boss

```python
def f(x=[]):
    x.append(len(x))
    return x

a = f()
b = f()

print(a is b)
print(a)
```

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

If a candidate gets all 30–40 of these right quickly, they usually have a very strong grasp of Python internals, which is what senior data engineering and backend interviews often probe.
