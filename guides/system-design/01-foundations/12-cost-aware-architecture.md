# Cost-Aware Architecture

> **TLDR:** Cost-aware architecture treats cost as a first-class design constraint alongside performance and reliability, ensuring systems deliver business value efficiently rather than optimizing purely for technical elegance.

## Description

- Cost-aware architecture integrates financial accountability into every layer of system design, positioning cost alongside performance, reliability, and scalability as a primary design constraint
- Rather than treating cost as an afterthought that surfaces as a surprise cloud bill, teams make explicit decisions about where to invest infrastructure budget and where to economize
- The rise of cloud computing has made cost awareness both more important and more complex -- cloud infrastructure has minimal upfront costs but ongoing expenses that scale with usage and can spike unpredictably
- A misconfigured auto-scaling policy, an unoptimized query scanning terabytes of data, or cross-region data transfer can generate thousands of dollars in charges overnight
- Cost observability -- knowing what you are spending, where, and why -- is the first step toward cost optimization
- FinOps (Financial Operations) is the emerging discipline that brings financial accountability to cloud spending, requiring collaboration between engineering, finance, and business teams
- Engineers tag resources with cost allocation labels, finance teams set budgets and track actuals, and business teams validate that spend aligns with revenue and growth
- Practical cost optimization happens at multiple levels: right-sizing matches resources to actual needs, tiered storage places data on hot/warm/cold tiers based on access frequency, and reserved/spot instances offer discounts for predictable or flexible workloads
- Data transfer costs -- often the hidden driver of cloud bills -- must be considered when designing cross-region or cross-service architectures
- The most important principle is that cost optimization should not compromise service level objectives -- the goal is to achieve required quality attributes at the lowest sustainable cost, not to minimize cost absolutely

## Types / Categories

- **Compute optimization** includes right-sizing instances, using reserved/spot pricing, auto-scaling, and choosing serverless for bursty workloads.
- **Storage optimization** uses tiered storage (hot/warm/cold), lifecycle policies, compression, and deduplication to minimize storage costs.
- **Network optimization** reduces data transfer costs by co-locating services, using CDNs, compressing payloads, and avoiding unnecessary cross-region traffic.
- **Database optimization** involves choosing the right database tier, using read replicas instead of scaling the primary, and optimizing queries to reduce compute usage.
- **Architectural optimization** makes structural choices (caching, batch processing, async patterns) that reduce the total resource footprint of the system.

## Key Concepts

- **FinOps** is the practice of bringing financial accountability to cloud spending through collaboration between engineering, finance, and business teams. It establishes processes for tracking, allocating, and optimizing cloud costs. Without FinOps, cloud spending tends to grow faster than revenue because there is no feedback loop between usage and cost.

- **Right-sizing** matches compute and storage resources to actual workload needs rather than over-provisioning for worst-case scenarios. Many organizations run instances at 10-20% average utilization, wasting 80-90% of their compute budget. Regular right-sizing reviews, informed by utilization metrics, can cut costs by 30-50%.

- **Tiered storage** uses hot, warm, and cold tiers to place data on the most cost-effective medium based on access frequency. S3 Standard costs roughly 10x more per GB than S3 Glacier Deep Archive. Lifecycle policies that automatically move aging data to cheaper tiers can dramatically reduce storage costs for data-heavy systems.

- **Reserved vs. spot vs. on-demand** pricing models offer different cost-performance tradeoffs for compute resources. Reserved instances provide 30-60% discounts for 1-3 year commitments. Spot instances offer 60-90% discounts but can be reclaimed with short notice. On-demand is the most expensive but most flexible. A well-optimized fleet uses a mix of all three.

- **Data transfer costs** are often the hidden driver of cloud bills and must be considered when designing cross-region or cross-service architectures. Intra-region transfer between services in the same availability zone is often free, while cross-region transfer is charged per GB. This cost structure should influence decisions about service placement and replication topology.

- **Cost observability** requires tagging resources, setting budgets, and monitoring spend per service to catch anomalies early. Without per-service cost attribution, it is impossible to know which team or feature is driving spending. Cloud cost anomaly detection tools can alert on unexpected spending spikes before they become budget crises.

## Diagram

Cost-awareness is a feedback loop of tagging, observing, and optimizing, while data ages through cheaper storage tiers automatically.

```mermaid
flowchart TD
    subgraph LOOP["FinOps feedback loop"]
        T["Tag resources by team and service"] --> O["Observe spend per tag"]
        O --> A{"Anomaly or over budget?"}
        A -- "Yes" --> OPT["Right-size, switch pricing model, cut transfer"]
        A -- "No" --> O
        OPT --> SLO{"SLOs still met?"}
        SLO -- "No" --> REV["Revert change"]
        SLO -- "Yes" --> T
    end
    subgraph TIER["Storage lifecycle"]
        H["Hot: Standard, 0-30 days"] --> W["Warm: Infrequent Access, 30-90 days"]
        W --> CD["Cold: Glacier, 90+ days"]
        CD --> X["Expire after retention"]
    end
```

## Sample Code

Terraform that enforces cost allocation tags and an S3 lifecycle policy so aging log data moves to cheaper tiers automatically.

```hcl
locals {
  # Cost allocation tags: without these, spend cannot be attributed to a team
  tags = {
    team        = "data-platform"
    service     = "request-logs"
    environment = "prod"
    cost_center = "cc-1042"
  }
}

resource "aws_s3_bucket" "logs" {
  bucket = "acme-request-logs-prod"
  tags   = local.tags
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    id     = "tier-down-and-expire"
    status = "Enabled"
    filter { prefix = "logs/" }

    transition {
      days          = 30
      storage_class = "STANDARD_IA"     # cheaper per GB, retrieval fee applies
    }
    transition {
      days          = 90
      storage_class = "GLACIER"
    }
    expiration {
      days = 730                         # delete after the retention requirement
    }
  }
}

resource "aws_budgets_budget" "logs" {
  name         = "request-logs-monthly"
  budget_type  = "COST"
  limit_amount = "500"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  cost_filter {
    name   = "TagKeyValue"
    values = ["user:service$request-logs"]
  }
}
```

## Find the break-even traffic level

Compare a fixed monthly service fee plus variable cost with a usage-only option. Quantities below are millions of requests. Keep the same performance and reliability requirements for both options.

```python
for volume in (10, 50, 100):
    print(volume, 100 + 2 * volume, 4 * volume)
```

```text
10 120 40
50 200 200
100 300 400
```

## Common Interview Questions

- How would you design a system that needs to process 10 TB of data daily while minimizing cloud costs?
- What are the tradeoffs between reserved instances and on-demand instances, and how would you decide the mix?
- How does data transfer pricing affect the decision to deploy services in multiple regions?
- Describe a scenario where cost optimization conflicts with reliability, and how you would resolve the tension.
- What is FinOps, and how does it change the way engineering teams think about infrastructure decisions?

## Real-World Examples

- **Spotify's cost management:** Spotify uses a dedicated FinOps team and custom tooling to track cloud costs per team and per feature, enabling engineers to see the cost impact of their architectural decisions in near real-time.
- **Dropbox's repatriation:** Dropbox famously moved a significant portion of its storage from AWS S3 to custom on-premises infrastructure, saving $75 million over two years. This decision was driven by their massive, predictable storage needs that made cloud pricing unfavorable.
- **Netflix's use of reserved and spot instances:** Netflix runs its encoding pipeline on AWS spot instances (accepting occasional interruptions for 60-90% cost savings) while running its user-facing services on reserved and on-demand instances for reliability.

## Review questions

**1. Where do costs meet?**

At 50 million requests both cost 200 units. The fixed fee wins above that under these assumptions.

**2. What changes the crossover?**

A staffing cost or extra standby increases the fixed fee. Tiered usage pricing can change both slopes.

## Useful Links

- [AWS Well-Architected Framework — Cost Optimization Pillar](https://docs.aws.amazon.com/wellarchitected/latest/cost-optimization-pillar/welcome.html)
- [FinOps Foundation](https://www.finops.org/)
- [Google Cloud — Cost Management Best Practices](https://cloud.google.com/docs/enterprise/best-practices-for-enterprise-organizations#cost-management)
- [Spotify Engineering — Cost-Aware Architecture](https://engineering.atspotify.com/2023/04/managing-cloud-costs-at-spotify/)
