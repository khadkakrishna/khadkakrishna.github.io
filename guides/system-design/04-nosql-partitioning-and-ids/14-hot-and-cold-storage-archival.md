# Hot and Cold Storage, Archival

> **TLDR:** Hot, warm, and cold storage tiers match data to appropriate storage media based on access frequency, optimizing the balance between access latency and cost across the data lifecycle.

## Description

- Modern applications generate data at an extraordinary rate, but not all data is accessed with equal frequency -- recent data may be viewed thousands of times while years-old data is accessed once a month.
- This fundamental pattern (recent data accessed frequently, older data accessed rarely) is the basis for tiered storage architecture.
- By placing frequently accessed data on fast, expensive storage (hot tier) and infrequently accessed data on slow, cheap storage (cold tier), organizations can reduce storage costs by 60-90% without meaningfully impacting user experience.
- The storage tier spectrum typically includes hot storage (NVMe SSDs, Redis, high-IOPS EBS), warm storage (standard SSDs, standard EBS), cold storage (S3 Standard-IA, high-capacity HDDs), and archive storage (S3 Glacier, Azure Archive) at approximately $1 per TB per month -- roughly 95% cheaper than hot storage.
- Tiering criteria typically include access recency, access frequency, data size, regulatory requirements, and business value, with most systems implementing time-based policies as the primary criterion.
- More sophisticated systems like AWS S3 Intelligent-Tiering track actual access patterns and make dynamic tiering decisions automatically.
- Migration between tiers can be implemented via batch jobs (periodic nightly/weekly), CDC pipelines (continuous monitoring), storage engine features (transparent tiering), or object storage lifecycle policies (automatic transitions).
- The migration process must handle the transition period gracefully so that reads to data mid-migration either block or redirect to the source tier.
- Compliance and data retention requirements (GDPR, HIPAA, SOX) add another dimension, requiring data to be retained for specific periods, stored in specific regions, encrypted appropriately, and ultimately deleted after retention expires.
- Archive storage with WORM (Write Once Read Many) capabilities addresses these requirements by preventing modification or deletion during the retention period.

## Types / Categories

- **Hot Storage (High-Performance):** NVMe SSDs, in-memory databases, Redis/Memcached caches, provisioned IOPS EBS volumes. Sub-millisecond access latency. $0.10-$0.25 per GB/month (cloud). Used for active application data, real-time analytics, session state, and frequently accessed content. Typically represents 5-15% of total data volume but consumes the majority of the storage budget.
- **Warm Storage (Standard):** General-purpose SSDs, S3 Standard, standard EBS volumes, managed database instances. Millisecond-range access latency. $0.02-$0.10 per GB/month. Used for recent historical data, less-active user profiles, and operational dashboards. Often the default tier for data that has aged out of hot but is still accessed regularly.
- **Cold Storage (Infrequent Access):** S3 Standard-IA, S3 One Zone-IA, Azure Cool Storage, high-capacity HDDs. Millisecond to second access latency with per-request retrieval charges. $0.01-$0.02 per GB/month. Used for backups, compliance archives, historical analytics, and disaster recovery copies. Data retrieval is not free -- retrieval charges and minimum storage duration requirements apply.
- **Archive Storage (Deep Archive):** S3 Glacier Flexible Retrieval, S3 Glacier Deep Archive, Azure Archive, Google Coldline/Archive. Minutes to hours of retrieval latency. $0.001-$0.004 per GB/month. Used for regulatory compliance, legal hold, long-term backups, and data that must be retained but is almost never accessed. Restoration requests are submitted and completed asynchronously; expedited retrieval options exist at higher cost.
- **Nearline / Intelligent Tiering:** Automated tiering services (S3 Intelligent-Tiering, Google Nearline) that monitor access patterns and move objects between hot and cold tiers without manual intervention. Charges a small monitoring fee per object but eliminates the operational overhead of managing lifecycle policies. Ideal for datasets with unpredictable access patterns.

## Key Concepts

- **Storage tiers and their characteristics:** Each tier is defined by four primary dimensions: access latency (how fast data can be read), throughput (how much data can be read per second), durability (probability of data loss, typically 99.999999999% or "11 nines" for cloud object storage), and cost per gigabyte per month. Hot storage optimizes latency and throughput at the expense of cost; archive storage optimizes cost at the expense of latency. Understanding these trade-offs and being able to calculate cost savings is essential for justifying a tiered architecture.
- **Tiering criteria and policies:** The decision of when to move data between tiers is governed by policies based on observable attributes. Time-based policies (e.g., "move to cold after 90 days") are the most common because they are simple to implement and easy to reason about. Access-pattern-based policies (e.g., "move to cold if not accessed in 30 days") are more efficient but require tracking per-object access metrics. Size-based policies (e.g., "move objects larger than 1 GB to cold after 7 days") optimize for the highest cost savings. Production systems often combine multiple criteria in a priority-ordered rule set.
- **Migration strategies:** Batch migration runs periodically and moves qualifying data in bulk, which is simple but creates bursty I/O and potential latency spikes during migration windows. Continuous migration uses CDC or event-driven triggers to move individual records as they qualify, spreading the I/O evenly but adding operational complexity. Transparent migration (built into the storage engine or handled by object storage lifecycle policies) is the most seamless approach, where the application is unaware of the tier a particular piece of data resides in. Hybrid approaches use background migration with a read-through cache that promotes cold data to hot on access.
- **Cost savings analysis:** The financial impact of tiered storage is substantial and quantifiable. Consider a system storing 100 TB of data, of which 10 TB is actively accessed, 30 TB is warm, and 60 TB is cold. Without tiering (all hot): 100 TB x $0.10/GB/month = $10,000/month. With tiering: (10 TB x $0.10) + (30 TB x $0.03) + (60 TB x $0.01) = $1,000 + $900 + $600 = $2,500/month -- a 75% reduction. At petabyte scale, the savings can reach millions of dollars annually, making tiered storage one of the highest-ROI infrastructure optimizations.
- **Compliance and retention requirements:** Regulatory frameworks impose specific data lifecycle requirements. GDPR requires the ability to delete personal data on request (right to erasure) while also retaining certain records for legitimate business purposes. HIPAA mandates 6-year retention for health records. SOX requires 7-year retention for financial audit trails. A tiered storage architecture maps these requirements to lifecycle policies: data is created in hot storage, transitions through tiers as it ages, is moved to WORM-compliant archive storage for the retention period, and is automatically deleted when the retention period expires. Object lock and legal hold features prevent premature deletion.
- **Access patterns for cold data:** When cold data is accessed (for compliance audits, customer support escalation, or historical analytics), the retrieval pattern differs from hot data access. Applications must handle asynchronous retrieval (e.g., S3 Glacier requires a restore request that takes minutes to hours), implement retry logic for retrieval timeouts, and potentially cache restored data temporarily in a warmer tier to handle follow-up queries. Some systems maintain a metadata index in hot storage that describes what cold data exists and where it is stored, enabling fast discovery without accessing the cold storage itself.

## Diagram

Data ages through storage tiers as access frequency drops, trading retrieval latency for lower cost until it is finally deleted.

```mermaid
stateDiagram-v2
    [*] --> Hot: written
    state "Hot - SSD, ms latency, highest cost" as Hot
    state "Warm - HDD or infrequent access" as Warm
    state "Cold - archive, minutes to hours" as Cold
    Hot --> Warm: no access for 30 days
    Warm --> Cold: no access for 90 days
    Warm --> Hot: accessed again
    Cold --> Warm: restore request
    Cold --> [*]: retention expired, delete
```

## Sample Code

This S3 lifecycle configuration in JSON moves objects through tiers and expires them after the retention period.

```json
{
  "Rules": [
    {
      "ID": "logs-tiering",
      "Status": "Enabled",
      "Filter": { "Prefix": "logs/" },
      "Transitions": [
        { "Days": 30,  "StorageClass": "STANDARD_IA" },
        { "Days": 90,  "StorageClass": "GLACIER" },
        { "Days": 365, "StorageClass": "DEEP_ARCHIVE" }
      ],
      "Expiration": { "Days": 2555 },
      "NoncurrentVersionExpiration": { "NoncurrentDays": 30 },
      "AbortIncompleteMultipartUpload": { "DaysAfterInitiation": 7 }
    }
  ]
}
```

## Find the retrieval break-even point

Assume a hot tier costs 20 units per month and a cold tier costs four plus two per full restore. Include retrieval frequency before placing a frequently audited dataset in cold storage.

```python
for restores in (1, 8, 12):
    print(restores, 20, 4 + 2 * restores)
```

```text
1 20 6
8 20 20
12 20 28
```

## Common Interview Questions

- **"Design a storage architecture for a social media platform with 10 PB of user content and a $50,000/month storage budget."** This tests your ability to match data to tiers based on access patterns. Profile photos and recent posts (accessed frequently) go to hot/warm storage; posts older than 1 year go to cold; posts older than 3 years go to archive. Calculate the cost: if 2% is hot ($0.10/GB), 8% is warm ($0.03/GB), 30% is cold ($0.01/GB), and 60% is archive ($0.004/GB), total is approximately $47,600/month on 10 PB. Key details: CDN caching for hot content, async retrieval for archived content, and lifecycle policies managed via S3 or equivalent.
- **"How would you handle a compliance requirement to retain all user data for 7 years while also supporting GDPR deletion requests?"** This tests understanding of the tension between retention and deletion requirements. The solution involves separating personally identifiable information (PII) from non-PII data. PII is encrypted with per-user keys; deletion is accomplished by destroying the encryption key ("crypto-shredding"), which renders the retained data unreadable without actually deleting it from archive storage. Non-PII aggregate data can be retained in archive storage for the full 7 years for analytics and compliance.
- **"Your database has 5 TB of data but queries only touch 200 GB regularly. How do you reduce costs?"** Identify the hot 200 GB and keep it on fast storage; move the remaining 4.8 TB to cold or archive storage. Implementation options: table partitioning by time range with older partitions on cheaper tablespaces, a caching layer that serves hot data from Redis/Memcached, or moving historical data to an object store with a query engine (Athena, Trino) for occasional access. Calculate the savings to demonstrate impact.
- **"Explain the trade-offs between S3 Standard, S3 Standard-IA, S3 Glacier, and S3 Glacier Deep Archive."** S3 Standard: ~$0.023/GB, instant access, no retrieval fee. Standard-IA: ~$0.0125/GB, instant access, $0.01/GB retrieval fee, 30-day minimum. Glacier Flexible: ~$0.004/GB, 1-5 minute (expedited) to 3-5 hour (standard) retrieval, $0.03/GB expedited retrieval. Glacier Deep Archive: ~$0.00099/GB, 12-48 hour retrieval, $0.02/GB retrieval. The key insight is that cheaper storage has hidden costs: retrieval fees, minimum storage duration charges, and retrieval latency. Frequent access to "infrequent access" tiers can cost more than keeping data in Standard.

## Real-World Examples

- **AWS S3 Intelligent-Tiering:** Amazon's S3 Intelligent-Tiering monitors access patterns at the object level and automatically moves objects between four access tiers (Frequent, Infrequent, Archive Instant, and Archive) based on observed access. Objects not accessed for 30 days move to Infrequent (40% savings), 90 days to Archive Instant (68% savings), and 180 days to Archive (95% savings). If an archived object is accessed, it is automatically promoted back to Frequent. This eliminates the need for manual lifecycle policies at the cost of a $0.0025 per 1,000 objects monitoring fee. For datasets with unpredictable access patterns, this is often the most cost-effective approach.
- **Netflix's Content Delivery and Storage Tiering:** Netflix stores its massive content library across multiple storage tiers. Newly released and trending content is cached on SSDs in Netflix's Open Connect CDN appliances deployed in ISP networks worldwide (hot tier). The full content library is stored in cloud object storage (warm/cold). Encoding assets, source masters, and archival copies of content are stored in deep archive. Netflix's tiering is driven by content popularity metrics -- a show that spikes in popularity due to a new season release is automatically promoted to hotter tiers, while content that declines in viewership is gradually moved to colder tiers.
- **Uber's Schemaless Datastore:** Uber built Schemaless, a fault-tolerant datastore on top of MySQL, to handle billions of trip records. Active trip data (used for ongoing rides, recent receipts, and customer support) resides in sharded MySQL on fast storage. Historical trip data is periodically migrated to a Hadoop-based data lake in Parquet format for batch analytics and compliance. The migration process uses change data capture to identify completed, aged-out trips and writes them to HDFS in compressed columnar format, reducing storage costs by approximately 90% compared to keeping all data in MySQL. A routing layer ensures queries are directed to the correct storage tier transparently.

## Review questions

**1. What happens at eight restores?**

The cost advantage disappears. The hot tier may still deliver much faster recovery.

**2. Which constraint can override lower cost?**

A restore deadline shorter than the cold retrieval time requires a faster copy or a different recovery design.

## Useful Links

- [AWS S3 Storage Classes](https://aws.amazon.com/s3/storage-classes/)
- [Google Cloud Storage Classes](https://cloud.google.com/storage/docs/storage-classes)
- [Azure Blob Storage Access Tiers](https://learn.microsoft.com/en-us/azure/storage/blobs/access-tiers-overview)
- [Wikipedia: Hierarchical storage management](https://en.wikipedia.org/wiki/Hierarchical_storage_management)
- [Uber Engineering: Storing and Serving Billions of Rows](https://www.uber.com/blog/schemaless-part-one-mysql-datastore/)
