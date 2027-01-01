# Impression Counting

> **TLDR:** Impression counting records every time content is rendered in a user's viewport, with strict viewability standards and audit trails because impressions are often directly tied to advertising revenue and billing.

## Description

- Impression counting records every time a piece of content -- an ad, a sponsored post, a search result, or a recommended item -- is rendered in a user's viewport.
- Unlike simple page-view counting, impressions carry high-stakes attribution requirements. An advertiser paying $10 CPM needs confidence that those impressions represent real humans actually seeing their ad, not bots, hidden iframes, or pixels stuffed below the fold.
- The industry has converged on formal viewability standards from the MRC and IAB: for display ads, at least 50% of pixels must be visible for a continuous 1 second; for video, at least 50% visible with the video playing for 2 continuous seconds.
- These standards mean impression counting requires sophisticated client-side instrumentation that observes the DOM and viewport in real time, not just backend aggregation.
- On the client side, a lightweight JavaScript SDK or tracking pixel fires a beacon when viewability criteria are met, typically using the browser's Intersection Observer API to efficiently detect when an element enters or leaves the viewport.
- The beacon carries metadata: a unique impression ID, campaign and placement identifiers, an anonymized user ID, a timestamp, and the viewability signal.
- On the server side, beacon events flow into a streaming pipeline (typically Kafka or Kinesis) where they are deduplicated, enriched with additional context (device type, geography, publisher metadata), and aggregated by campaign, placement, advertiser, and time bucket.
- The aggregated counts feed real-time dashboards and, critically, the billing system. Because money is involved, the pipeline must be auditable -- every impression should be traceable from the raw beacon to the final billed count.
- Late-arriving events are an inherent challenge, especially from mobile devices that may buffer beacons while offline and flush them hours later.
- Stream processors handle this with watermarking and allowed-lateness windows that specify how long after a watermark the system will still accept late events. Events arriving after the allowed lateness are typically logged for auditing but excluded from real-time aggregates.

## Types / Categories

- **Served impression** -- The ad server records that an ad response was sent to the client; does not confirm the ad was actually rendered or seen by the user.
- **Rendered impression** -- The client confirms the ad creative was loaded and painted into the DOM, but does not confirm it was in the visible viewport.
- **Viewable impression** -- The ad met the MRC/IAB viewability threshold (50% pixels visible for 1 second for display, 2 seconds for video); this is the industry billing standard.
- **Audited impression** -- A viewable impression that has passed through fraud detection, deduplication, and third-party verification (e.g., by Moat, IAS, or DoubleVerify); used for final billing reconciliation.
- **Engagement impression** -- An impression where the user interacted with the content (clicked, hovered, expanded); a stricter signal of attention used for performance campaigns.

## Key Concepts

- **Viewability standards** -- Industry bodies (MRC, IAB) define what counts as a "viewed" impression (e.g., 50% of pixels visible for 1 second for display ads, 2 seconds for video). These standards are legally and contractually binding in advertising agreements, and adherence is verified by accredited third-party auditors. Systems must track not just whether the ad was served, but whether it was actually seen.

- **Client-side beaconing** -- A lightweight pixel or JavaScript SDK fires an event when the element enters the viewport, using the Intersection Observer API. The beacon must be small (typically under 1 KB) to minimize impact on page performance and must fire reliably even on slow connections. Retries with idempotency keys ensure delivery without duplication.

- **Server-side aggregation** -- Raw beacon events are collected into a streaming pipeline (Kafka, Kinesis) and aggregated by campaign, placement, and time bucket. Aggregation is multi-dimensional: advertisers need counts by geography, device type, time of day, and creative variant. Pre-aggregation at the edge reduces the volume flowing into the central pipeline.

- **Deduplication** -- Remove duplicates caused by retries, network replays, or client bugs using event IDs or idempotency keys. In high-volume systems, exact dedup requires maintaining a set of seen IDs, which is expensive. Bloom filters or time-windowed dedup stores (e.g., Redis with TTL) provide a practical trade-off: they catch most duplicates with minimal memory overhead.

- **Fraud detection** -- Filter out bot traffic, ad stacking, and pixel stuffing before the impression is billed. Sophisticated invalid traffic (SIVT) detection uses machine learning models trained on behavioral signals, while general invalid traffic (GIVT) is caught by simpler rules (known bot user-agents, datacenter IP ranges). The financial incentive for fraud is high, making this an ongoing arms race.

- **Late-arriving events** -- Handle out-of-order or delayed beacons with watermarking and allowed-lateness windows in the stream processor. Mobile apps are the primary source of late arrivals: a user might view an ad while offline, and the beacon only fires when connectivity is restored hours later. The system must decide whether to include these in billing aggregates or log them separately.

## Diagram

A client beacon fires only after viewability criteria are met, then flows through dedupe and enrichment into billing-grade aggregates.

```mermaid
sequenceDiagram
    participant U as "Browser (Intersection Observer)"
    participant C as "Collector"
    participant K as "Kafka"
    participant S as "Stream processor"
    participant B as "Billing store"
    U->>U: "Ad 50% visible for 1 continuous second"
    U->>C: "Beacon (impression_id, campaign, ts)"
    C->>K: "Append raw beacon"
    K->>S: "Consume"
    S->>S: "Dedupe by impression_id"
    S->>S: "Enrich (device, geo) and fraud check"
    S->>B: "Aggregate per campaign / placement / minute"
    Note over S,B: "Late beacons accepted within allowed lateness"
```

## Sample Code

Client-side viewability detection that fires one beacon after 50% of the ad has been visible for a continuous second.

```typescript
const VIEWABLE_RATIO = 0.5; // MRC: at least 50% of pixels visible
const VIEWABLE_MS = 1000;   // ...for 1 continuous second (display ads)

function trackImpression(el: HTMLElement, campaignId: string): void {
  const impressionId = crypto.randomUUID(); // server dedupes on this id
  let timer: number | undefined;
  let fired = false;

  const observer = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (entry.intersectionRatio >= VIEWABLE_RATIO) {
          // Start the continuous-visibility clock once
          timer ??= window.setTimeout(() => {
            if (fired) return;
            fired = true;
            navigator.sendBeacon(
              "/v1/impressions",
              JSON.stringify({
                impressionId,
                campaignId,
                ts: Date.now(),
                viewable: true,
              })
            );
            observer.disconnect();
          }, VIEWABLE_MS);
        } else {
          // Visibility broken: the "continuous" requirement resets
          clearTimeout(timer);
          timer = undefined;
        }
      }
    },
    { threshold: [0, VIEWABLE_RATIO, 1] }
  );
  observer.observe(el);
}
```

## Require continuous visibility

In this illustrative product rule an item must be at least half visible for two consecutive one-second intervals. Three scattered intervals do not establish continuous exposure. Reset the streak whenever visibility drops.

```python
for samples in [[0.6, 0.2, 0.8], [0.6, 0.5, 0.8]]:
    streak = best = 0
    for fraction in samples:
        streak = streak + 1 if fraction >= 0.5 else 0
        best = max(best, streak)
    print(best >= 2)
```

```text
False
True
```

## Common Interview Questions

- Design an impression counting system for an ad platform that handles 500,000 impressions per second and supports real-time billing dashboards.
- How would you implement viewability tracking on the client side without degrading page performance?
- Explain how you would handle late-arriving impression events in a streaming pipeline.
- How do you prevent impression fraud, and what are the differences between GIVT and SIVT?
- How would you design an audit trail that allows an advertiser to trace any billed impression back to the raw beacon event?

## Real-World Examples

- **Google Ads (DV360/Ad Manager)** -- Google's ad platform processes hundreds of billions of impressions daily, using Active View technology (built on Intersection Observer) for viewability measurement. Impressions flow through a multi-stage pipeline that handles deduplication, fraud filtering (via Google's invalid traffic detection systems), and aggregation into advertiser-facing reports.
- **Meta (Facebook/Instagram Ads)** -- Meta's impression pipeline ingests events from mobile SDKs and web pixels, aggregating them in near-real-time for campaign dashboards. They use a combination of on-device viewability detection and server-side ML models for fraud filtering, with MRC-accredited measurement for billing.
- **The Trade Desk** -- As a demand-side platform, The Trade Desk reconciles impression counts from multiple supply sources, using third-party verification providers (IAS, DoubleVerify, Moat) to audit viewability and filter invalid traffic before settling payments with publishers.

## Review questions

**1. Why count only once when the streak reaches three?**

The unit is one impression per placement instance. Extra qualifying intervals extend the same exposure.

**2. What if measurement pauses?**

An unknown interval cannot prove continuity. Reset or mark the observation incomplete under the measurement contract.

## Useful Links

- [IAB -- Impression Measurement Guidelines](https://www.iab.com/guidelines/iab-measurement-guidelines/)
- [Google Ads -- About Viewable Impressions](https://support.google.com/google-ads/answer/3480641)
- [Media Rating Council -- Viewable Impression Standards](http://mediaratingcouncil.org/)
- [Apache Kafka Documentation](https://kafka.apache.org/documentation/)
- [W3C Intersection Observer API](https://developer.mozilla.org/en-US/docs/Web/API/Intersection_Observer_API)
