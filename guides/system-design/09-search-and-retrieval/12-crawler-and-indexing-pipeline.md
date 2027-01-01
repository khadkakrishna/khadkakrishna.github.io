# Crawler and Indexing Pipeline

> **TLDR:** A crawler systematically discovers and fetches web pages or documents, feeding them into an indexing pipeline that processes, transforms, and stores content in a search index -- this is the foundational infrastructure behind web search engines and content aggregation platforms.

## Description

- A web crawler (also called a spider or bot) systematically traverses the web by following hyperlinks, downloading pages, and extracting new URLs to visit.
- The crawler feeds raw content into an indexing pipeline -- a series of processing stages that clean, analyze, and transform documents into a search-optimized format (typically an inverted index).
- Together, the crawler and indexing pipeline form the data ingestion backbone of every web search engine, site search system, and content discovery platform.
- The URL frontier -- a prioritized queue of URLs to crawl -- drives scheduling decisions, enforcing politeness constraints, respecting robots.txt directives, and prioritizing high-value and frequently-changing pages.
- Production crawlers like Googlebot manage frontiers with billions of entries, requiring specialized data structures and distributed coordination.
- Politeness is non-negotiable: best practices include per-domain rate limits (typically one request per second per host), descriptive user-agent strings, and honoring Crawl-delay directives. A crawler that overwhelms a site can degrade performance or get blocked.
- The crawler must also handle the adversarial web: spider traps (infinite URL spaces), redirect loops, extremely large pages, and malformed HTML.
- URL deduplication prevents refetching the same content. A URL-seen set (Bloom filter or distributed hash set) tracks visited URLs, while content fingerprinting (SimHash, MinHash) detects near-duplicate pages at different URLs.
- Once content is fetched, the indexing pipeline processes it through multiple stages: HTML parsing and boilerplate removal, main content extraction, tokenization, language detection, text normalization, entity extraction, and inverted index construction.
- Modern pipelines often run as streaming or micro-batch systems (using Kafka, Flink, or Spark) to handle the continuous flow of crawled content, with separate slow-path stages for CPU-intensive tasks like embedding generation.

## Types / Categories

- **Broad Crawlers**: Attempt to crawl the entire web or very large portions of it; used by major search engines like Google, Bing, and Yandex.
- **Focused / Topical Crawlers**: Crawl only pages relevant to a specific topic or domain; use classifiers to decide whether to follow links.
- **Incremental Crawlers**: Revisit previously crawled pages based on change frequency estimates, prioritizing pages that change often to keep the index fresh.
- **Deep Web Crawlers**: Access content behind forms, login walls, or dynamic JavaScript rendering that standard link-following crawlers cannot reach.
- **Site-Specific Crawlers**: Crawl a single website or a small set of sites, typically for internal site search or data extraction.

## Key Concepts

- **URL frontier**: A prioritized queue of URLs to crawl, organized by politeness (respecting robots.txt and per-host rate limits) and priority (freshness, importance, depth). The frontier drives the crawl order and is the central data structure of any crawler. At web scale, it is distributed across multiple machines and can contain billions of entries.

- **Politeness and robots.txt**: Crawlers must respect `robots.txt` directives, impose per-domain rate limits (typically 1 request per second per host), and use appropriate user-agent identification. Violating politeness norms can get the crawler blocked, damage the crawled site's performance, or create legal liability.

- **URL deduplication**: The crawler must avoid recrawling the same URL. A URL-seen set (implemented with a Bloom filter for space efficiency or a hash set for exactness) eliminates duplicates, while content fingerprinting (SimHash, MinHash) detects near-duplicate pages at different URLs, preventing index bloat.

- **Content extraction**: Raw HTML is parsed, boilerplate is removed (navigation, ads, headers, footers), and the main content is extracted along with metadata (title, headings, links, structured data like schema.org markup). The quality of content extraction directly impacts search relevance.

- **Incremental crawling**: Rather than re-crawling the entire web from scratch, the system tracks change frequencies per page and prioritizes re-crawling pages that change often. This adaptive scheduling keeps the index fresh while making efficient use of crawl bandwidth.

- **Indexing pipeline stages**: Fetched content flows through tokenization, language detection, normalization, entity extraction, and finally inverted index construction. This is often implemented as a streaming data pipeline (Kafka + Flink) or a batch pipeline (Spark, MapReduce) depending on freshness requirements.

- **Spider traps and adversarial content**: The crawler must detect and avoid infinite URL spaces (calendar URLs with no end date, session ID parameters that generate unique URLs), redirect loops, and extremely large pages that could consume excessive resources.

## Diagram

The URL frontier feeds polite fetchers, extracted links are deduplicated and fed back to the frontier, and parsed content flows through the indexing pipeline into the search index.

```mermaid
flowchart LR
    Seeds["Seed URLs"] --> Frontier["URL frontier: priority and politeness queues"]
    Frontier --> Fetch["Fetcher: robots.txt, rate limit per host"]
    Fetch --> Parse["Parse HTML, extract links"]
    Parse --> Seen{"URL already seen?"}
    Seen -->|"no"| Frontier
    Seen -->|"yes"| Drop["Discard"]
    Parse --> Fp{"Near-duplicate content?"}
    Fp -->|"no"| Pipe["Indexing pipeline: tokenize, language, entities"]
    Fp -->|"yes"| Drop
    Pipe --> Idx[("Search index")]
```

## Sample Code

A minimal URL frontier that deduplicates URLs and enforces a per-host politeness delay before handing out the next URL to fetch.

```python
import heapq
import time
from urllib.parse import urlparse

class Frontier:
    def __init__(self, crawl_delay=1.0):
        self.delay = crawl_delay
        self.seen = set()            # URL-seen set (use a Bloom filter at web scale)
        self.queues = {}             # host -> list of (priority, url)
        self.next_ok = {}            # host -> earliest time we may hit it again

    def add(self, url, priority=0):
        if url in self.seen:
            return False
        self.seen.add(url)
        host = urlparse(url).netloc
        heapq.heappush(self.queues.setdefault(host, []), (priority, url))
        return True

    def next_url(self):
        """Return a URL whose host is currently allowed, or None if all hosts are cooling down."""
        now = time.monotonic()
        ready = [h for h, q in self.queues.items() if q and self.next_ok.get(h, 0) <= now]
        if not ready:
            return None
        host = min(ready, key=lambda h: self.queues[h][0][0])   # best priority among ready hosts
        _, url = heapq.heappop(self.queues[host])
        self.next_ok[host] = now + self.delay                   # politeness: one request per delay
        return url

f = Frontier(crawl_delay=1.0)
for u in ["https://a.com/1", "https://a.com/2", "https://b.com/x", "https://a.com/1"]:
    f.add(u)                                                    # duplicate a.com/1 is rejected
print(f.next_url(), f.next_url(), f.next_url())                 # third call is None: both hosts cooling down
```

## Publish only changed content

Simulate a crawl of an approved document collection from two local snapshots. Separate new pages from modified pages and avoid reindexing unchanged documents. Treat omissions as uncertain until the snapshot is known to be complete.

```python
old = {"a": "v1", "b": "v2", "c": "v3"}
new = {"a": "v1", "b": "v3", "d": "v1"}
print(sorted(k for k in new if old.get(k) != new[k]))
print(sorted(old.keys() - new.keys()))
```

```text
['b', 'd']
['c']
```

## Common Interview Questions

- How would you design a web crawler that can crawl billions of pages while respecting politeness constraints?
- How do you prioritize which URLs to crawl next, and how do you handle pages that change at different frequencies?
- What data structures would you use for URL deduplication at web scale, and what are the trade-offs?
- How would you design the indexing pipeline to handle both batch reprocessing and real-time updates?
- How do you detect and handle spider traps, duplicate content, and adversarial web pages?

## Real-World Examples

- **Googlebot**: Google's crawler operates at the largest scale, crawling hundreds of billions of pages with a sophisticated URL frontier that balances freshness, importance, and politeness. It uses a rendering service to execute JavaScript and index dynamically generated content.
- **Common Crawl**: An open-source project that crawls the web and makes petabytes of crawl data freely available, serving as a training data source for many language models and research projects.
- **Scrapy/Nutch in E-commerce**: Companies like Trivago and PriceRunner use focused crawlers built on frameworks like Scrapy or Apache Nutch to aggregate product listings from thousands of merchant websites for price comparison search.

## Review questions

**1. Why avoid deleting c immediately?**

A partial collection run can omit an existing page. Require a confirmed removal or complete source snapshot.

**2. What if the parser changed but content did not?**

Include the parser revision in processing identity so unchanged pages can be reprocessed.

## Useful Links

- [Introduction to Information Retrieval -- Web Crawling and Indexes (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/web-crawling-and-indexes-1.html)
- [Google -- How Search Crawling Works](https://developers.google.com/search/docs/crawling-indexing/overview-google-crawlers)
- [Apache Nutch -- Open Source Web Crawler](https://nutch.apache.org/)
- [Mercator: A Scalable, Extensible Web Crawler (Heydon & Najork, WWW 1999)](https://courses.cs.washington.edu/courses/cse454/15wi/papers/mercator.pdf)
- [Scrapy -- Web Scraping Framework](https://docs.scrapy.org/en/latest/)
