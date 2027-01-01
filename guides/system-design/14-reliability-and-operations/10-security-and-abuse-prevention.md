# Security and Abuse Prevention

> **TLDR:** Security and abuse prevention in system design covers the architectural patterns -- defense in depth, authentication, authorization, encryption, and abuse detection -- that protect services from unauthorized access, data breaches, and malicious usage.

## Description

- Security is not a feature that can be bolted on after the system is built; it must be woven into the architecture from the ground up.
- In system design, security encompasses protecting data at rest and in transit, verifying the identity of every actor in the system, enforcing fine-grained access controls, and detecting and mitigating abuse patterns.
- The goal is to make the system resilient to both external attackers and internal mistakes.
- The principle of defense in depth -- layering multiple security controls so that no single failure leads to a full compromise -- is the most important architectural pattern.
- A system protected only by a firewall is one misconfiguration away from a breach. A system that also validates inputs, encrypts data, segments its network, limits permissions, and monitors access patterns can survive multiple individual control failures.
- Each layer independently reduces the attack surface.
- Authentication (verifying identity) and authorization (enforcing permissions) are the gatekeepers of every system.
- Modern distributed architectures use token-based authentication (JWT, OAuth 2.0) at the API gateway, with claims propagated to downstream services for fine-grained authorization decisions.
- Role-Based Access Control (RBAC) and Attribute-Based Access Control (ABAC) provide different flexibility-complexity tradeoffs for permission models. The principle of least privilege ensures that every service, user, and process has only the minimum permissions needed.
- Abuse prevention goes beyond traditional security to address misuse of legitimate features.
- Credential stuffing attacks use stolen password lists to log into accounts, scraping bots extract proprietary data at scale, and spam bots flood comment systems.
- Rate limiting, CAPTCHAs, behavioral analysis, and anomaly detection form the toolbox for identifying and blocking these patterns. The challenge is distinguishing malicious automated traffic from legitimate human usage without degrading the experience for real users.
- Encryption protects data both in transit (TLS for all network communication) and at rest (AES-256 or similar for stored data).
- Key management -- how encryption keys are generated, rotated, and protected -- is often the weakest link.
- Managed key services (AWS KMS, GCP KMS, HashiCorp Vault) provide hardware-backed key storage and audit trails, eliminating the risk of keys hardcoded in source code or configuration files.

## Types / Categories

- **Network Security**: Firewalls, VPNs, network segmentation, DDoS protection, and Web Application Firewalls (WAFs) that filter malicious traffic at the network layer.
- **Application Security**: Input validation, output encoding, secure coding practices, and vulnerability scanning that protect against injection attacks and logic bugs.
- **Data Security**: Encryption at rest and in transit, tokenization, data masking, and access controls that protect sensitive data from unauthorized access.
- **Identity and Access Management**: Authentication, authorization, SSO, MFA, and least-privilege enforcement that control who can access what resources.
- **Abuse Prevention**: Rate limiting, bot detection, anomaly detection, and behavioral analysis that protect against misuse of legitimate features.
- **Operational Security**: Secret management, audit logging, security monitoring, and incident response that maintain security posture over time.

## Key Concepts

- **Authentication and authorization**: Verifying identity (authn) and enforcing permissions (authz) at every service boundary, typically using tokens (JWT, OAuth 2.0) and role-based or attribute-based access control. Authentication should happen once at the edge (API gateway) and be propagated via signed tokens to internal services. Authorization decisions should be made as close to the resource as possible, using a centralized policy engine for consistency.

- **Defense in depth**: Layering multiple security controls (network segmentation, WAFs, input validation, encryption) so that a failure in one layer does not expose the system. This principle applies at every level -- network, application, data, and operational. Each layer should be designed independently, so that a compromise of the WAF does not imply compromise of the database encryption, and vice versa.

- **Input validation and injection prevention**: Sanitizing and validating all user inputs to prevent SQL injection, XSS, SSRF, and other injection attacks. Input validation should be applied at every trust boundary, not just at the external API. Parameterized queries (prepared statements) eliminate SQL injection entirely. Content Security Policy headers mitigate XSS. Allow-list validation of URLs prevents SSRF.

- **Encryption in transit and at rest**: Using TLS for all network communication and encrypting sensitive data in storage with managed keys (e.g., AWS KMS, GCP KMS). TLS should be enforced for all traffic, including internal service-to-service communication, to protect against network-level attackers and insider threats. Key rotation should be automated and transparent to the application.

- **Abuse detection**: Using rate limiting, anomaly detection, CAPTCHAs, and behavioral analysis to identify and block automated abuse such as credential stuffing, scraping, and spam. Abuse detection must balance security with user experience -- overly aggressive rate limiting or CAPTCHA challenges frustrate legitimate users. Machine learning models that analyze behavioral signals (typing patterns, mouse movements, request timing) can distinguish bots from humans more accurately than simple thresholds.

- **Least privilege**: Granting each service, user, and process only the minimum permissions needed to perform its function, limiting the blast radius of a compromise. Least privilege applies to database credentials (read-only where writes are not needed), cloud IAM roles (scoped to specific resources), and network access (service-to-service communication limited by network policies). Regular permission audits help prevent privilege creep over time.

## Diagram

Defense in depth layers independent controls so that a request must pass edge filtering, authentication, authorization, abuse checks, and input validation before touching data.

```mermaid
flowchart TD
    I["Internet request"] --> E["Edge: DDoS protection and WAF"]
    E --> RL{"Rate limit and bot score OK?"}
    RL -->|"no"| B1["429 or CAPTCHA"]
    RL -->|"yes"| GW["API gateway: TLS termination"]
    GW --> AN{"Valid token (JWT)?"}
    AN -->|"no"| B2["401 Unauthorized"]
    AN -->|"yes"| AZ{"Role or scope allows action?"}
    AZ -->|"no"| B3["403 Forbidden"]
    AZ -->|"yes"| V["Service: validate input"]
    V --> DB[("Data store: encrypted, least-privilege credentials")]
    V --> AUD["Audit log"]
```

## Sample Code

This Python snippet verifies a JWT, enforces a role-to-permission mapping (least privilege), and writes an audit record for each decision.

```python
import functools, logging
import jwt  # PyJWT

audit = logging.getLogger("audit")
PUBLIC_KEY = open("/etc/keys/auth-public.pem").read()

# RBAC: each role gets only the permissions it needs
ROLE_PERMS = {
    "viewer": {"orders:read"},
    "support": {"orders:read", "orders:refund"},
    "admin": {"orders:read", "orders:refund", "users:delete"},
}

class Forbidden(Exception): ...
class Unauthorized(Exception): ...

def require(permission: str):
    def deco(fn):
        @functools.wraps(fn)
        def wrapper(token: str, *args, **kwargs):
            try:
                claims = jwt.decode(
                    token, PUBLIC_KEY,
                    algorithms=["RS256"],          # pin the algorithm; never accept "none"
                    audience="orders-api",
                    options={"require": ["exp", "sub"]},
                )
            except jwt.PyJWTError as e:
                audit.warning("authn_failed reason=%s", type(e).__name__)
                raise Unauthorized() from e
            perms = set().union(*(ROLE_PERMS.get(r, set()) for r in claims.get("roles", [])))
            allowed = permission in perms
            audit.info("authz sub=%s perm=%s allowed=%s", claims["sub"], permission, allowed)
            if not allowed:
                raise Forbidden(permission)
            return fn(claims["sub"], *args, **kwargs)
        return wrapper
    return deco

@require("orders:refund")
def refund_order(actor: str, order_id: int, amount_cents: int):
    if not (0 < amount_cents <= 500_000):          # input validation at the service boundary
        raise ValueError("invalid amount")
    ...
```

## Test a default-deny decision table

An approved reader may access only their own tenant’s record. Exercise both the action and resource boundaries with synthetic identities. Use the [OWASP authorization guidance](https://cheatsheetseries.owasp.org/cheatsheets/Authorization_Cheat_Sheet.html) when translating this test into server-side checks.

```python
def allowed(tenant, action, resource):
    return tenant is not None and tenant == resource and action == "read"
for tenant, action in [("a", "read"), ("b", "read"), ("a", "edit"), (None, "read")]:
    print(allowed(tenant, action, "a"))
```

```text
True
False
False
False
```

## Common Interview Questions

- How would you design an authentication and authorization system for a microservices architecture with hundreds of services?
- What is the OWASP Top 10, and how would you mitigate the top three risks in a web application?
- How do you protect an API against credential stuffing attacks without degrading the experience for legitimate users?
- Describe how you would implement secret management in a system deployed across multiple cloud regions.
- How would you design a system that detects and blocks scraping bots while allowing legitimate API consumers?

## Real-World Examples

- **Cloudflare**: Operates a global WAF and DDoS protection service that handles billions of requests per day, using machine learning and threat intelligence to distinguish malicious traffic from legitimate users in real time.
- **Stripe**: Implements defense in depth for payment security, including PCI-DSS compliance, tokenization of card data, and idempotency keys that prevent duplicate charges even under adversarial conditions.
- **Google**: Developed BeyondCorp, a zero-trust security framework that eliminates the traditional network perimeter, requiring authentication and authorization for every request regardless of network location.

## Review questions

**1. Why check the resource as well as the action?**

A reader entitlement alone says nothing about which tenant owns the requested data.

**2. Where should the tenant identity come from?**

Use verified server-side identity context and compare it to trusted resource metadata for each operation.

## Useful Links

- [OWASP Top Ten](https://owasp.org/www-project-top-ten/)
- [Google SRE Book -- Chapter 9: Simplicity (on reducing attack surface)](https://sre.google/sre-book/simplicity/)
- [AWS Well-Architected Framework -- Security Pillar](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/welcome.html)
- [Wikipedia -- Defense in depth (computing)](https://en.wikipedia.org/wiki/Defense_in_depth_(computing))
- [Cloudflare -- What is a WAF?](https://www.cloudflare.com/learning/ddos/glossary/web-application-firewall-waf/)
