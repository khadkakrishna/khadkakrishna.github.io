# TCP vs UDP

> **TLDR:** TCP provides reliable, ordered delivery with connection management for applications that need correctness, while UDP offers low-overhead, best-effort delivery for applications that need speed and can tolerate some data loss.

## Description

- TCP (Transmission Control Protocol) and UDP (User Datagram Protocol) are the two primary transport-layer protocols of the internet, sitting between the application layer and the network layer.
- Nearly every networked application uses one or both, and the choice has profound implications for latency, reliability, throughput, and resource usage.
- TCP provides a reliable, ordered byte stream between two endpoints, established through the three-way handshake (SYN, SYN-ACK, ACK).
- TCP guarantees all bytes arrive in order, detects and retransmits lost packets, and adjusts its sending rate to avoid overwhelming the network or receiver.
- These guarantees make TCP the right choice for applications where every byte matters: HTTP, database connections, file transfers, and email.
- UDP makes no such guarantees -- it sends individual datagrams without establishing a connection, with no handshake, acknowledgment, retransmission, ordering guarantee, or congestion control.
- A UDP datagram lost in transit is simply gone, but this simplicity gives UDP lower overhead and lower latency than TCP.
- UDP is ideal for applications where occasional data loss is acceptable but latency is critical: real-time voice and video, online gaming, DNS queries, and live streaming.
- QUIC (Quick UDP Internet Connections) has blurred the traditional TCP/UDP boundary by building TCP-like reliability on top of UDP with significant improvements.
- QUIC provides zero round-trip connection establishment, independent stream multiplexing, built-in TLS 1.3 encryption, and connection migration.
- QUIC powers HTTP/3 and is deployed at massive scale by Google, Cloudflare, and Meta, demonstrating that reliability features can be implemented at the application layer on top of UDP.
- Understanding the TCP/UDP distinction matters for system design because anything built on TCP inherits its latency characteristics and reliability guarantees, while anything built on UDP must implement whatever reliability it needs in the application layer.

## Types / Categories

- **TCP** provides reliable, ordered, connection-oriented byte streams; used by HTTP/1.1, HTTP/2, gRPC, database protocols (PostgreSQL, MySQL), and SSH.
- **UDP** provides unreliable, unordered, connectionless datagrams; used by DNS, DHCP, SNMP, and real-time media (VoIP, video streaming, gaming).
- **QUIC** is a modern transport protocol built on UDP that provides TCP-like reliability with lower latency, independent stream multiplexing, and built-in encryption; powers HTTP/3.
- **SCTP (Stream Control Transmission Protocol)** provides message-oriented reliable delivery with multi-homing and multi-streaming; used in telecommunications signaling.
- **DTLS (Datagram Transport Layer Security)** adds TLS-like encryption to UDP datagrams; used for securing real-time communications like WebRTC.

## Key Concepts

- **TCP** guarantees in-order, reliable delivery through sequence numbers, acknowledgments, and retransmissions, at the cost of higher latency. Every TCP segment is numbered, and the receiver acknowledges received segments. Lost segments are retransmitted after a timeout or upon receiving duplicate acknowledgments (fast retransmit). This machinery ensures no data loss but adds round-trips for recovery.

- **UDP** sends datagrams without establishing a connection, offering lower latency and overhead but no delivery guarantees. A single UDP send becomes a single IP packet (up to the MTU size). There is no connection state to maintain, no handshake latency, and no head-of-line blocking. The application layer must handle any reliability requirements.

- **Three-way handshake** (SYN, SYN-ACK, ACK) establishes a TCP connection, adding one round-trip of latency before data transfer begins. With TLS, the handshake adds another 1-2 round-trips. For a cross-continent connection (~150ms round-trip), this means 300-600ms before the first byte of application data. QUIC reduces this to 0-1 round-trips.

- **Flow control and congestion control** (TCP) dynamically adjust send rates to prevent overwhelming receivers and the network. Flow control uses a receiver-advertised window to limit how much data the sender can have in flight. Congestion control algorithms (Reno, CUBIC, BBR) probe for available bandwidth and back off when packet loss indicates congestion. These mechanisms prevent network collapse but limit burst throughput.

- **Use cases for UDP** include real-time applications (video streaming, gaming, DNS, VoIP) where occasional packet loss is preferable to retransmission delays. In a video call, a lost frame is better dropped than resent 100ms later, because the conversation has moved on. DNS queries use UDP because they are small (fitting in a single datagram) and can be retried at the application layer if lost.

- **QUIC** is a modern transport protocol built on UDP that provides TCP-like reliability with lower connection setup latency, powering HTTP/3. QUIC implements its own reliability, congestion control, and encryption in user space rather than the kernel, allowing faster iteration on protocol improvements. Its independent stream multiplexing means a lost packet on one stream does not block other streams.

## Diagram

TCP spends a round trip on the three-way handshake and acknowledges data, while UDP sends datagrams immediately with no delivery guarantee.

```mermaid
sequenceDiagram
    participant C as Client
    participant S as Server
    Note over C,S: TCP
    C->>S: SYN
    S->>C: SYN-ACK
    C->>S: ACK
    C->>S: DATA seq=1
    S->>C: ACK 2
    C-xS: DATA seq=2 (lost)
    Note over C: No ACK before timeout
    C->>S: DATA seq=2 (retransmit)
    S->>C: ACK 3
    Note over C,S: UDP
    C->>S: Datagram 1
    C-xS: Datagram 2 (lost, never resent)
    C->>S: Datagram 3
```

## Sample Code

A small Python demo that sends the same messages over a UDP and a TCP loopback socket to show connectionless versus connection-oriented behavior.

```python
import socket
import threading

def udp_demo():
    srv = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    srv.bind(("127.0.0.1", 0))
    addr = srv.getsockname()
    cli = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    for i in range(3):
        cli.sendto(f"datagram {i}".encode(), addr)   # no handshake, no ACK
    for _ in range(3):
        data, _ = srv.recvfrom(1024)                 # one send == one message
        print("UDP got:", data.decode())

def tcp_demo():
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.bind(("127.0.0.1", 0))
    srv.listen()
    addr = srv.getsockname()

    def serve():
        conn, _ = srv.accept()                       # handshake already done by kernel
        with conn:
            buf = b""
            while chunk := conn.recv(1024):          # byte stream, not messages
                buf += chunk
            print("TCP got:", buf.decode())

    t = threading.Thread(target=serve)
    t.start()
    with socket.create_connection(addr) as cli:      # SYN, SYN-ACK, ACK happens here
        cli.sendall(b"hello ")
        cli.sendall(b"world")                        # may arrive coalesced
    t.join()

udp_demo()
tcp_demo()
```

## Choose a delivery rule for live positions

A late position can make a marker jump backward. With independent datagrams, use a sequence within a session to keep the freshest update. This discards obsolete state and assumes no counter wrap.

```python
latest = -1
for seq in [4, 6, 5, 6, 8]:
    if seq > latest:
        print(seq)
        latest = seq
```

```text
4
6
8
```

## Common Interview Questions

- When would you choose UDP over TCP for a new application protocol?
- Explain how TCP's congestion control works and why it matters for distributed systems.
- What is head-of-line blocking in TCP, and how does QUIC solve it?
- How does DNS use UDP effectively despite UDP's lack of reliability guarantees?
- Compare the connection setup latency of TCP+TLS, TCP+TLS with 0-RTT, and QUIC.

## Real-World Examples

- **Google's deployment of QUIC:** Google developed QUIC and deploys it across YouTube, Google Search, and Gmail. As of recent measurements, QUIC handles a significant portion of Google's internet traffic, providing measurable latency improvements, especially on lossy mobile networks.
- **Online gaming:** Games like Fortnite and Valorant use UDP for player state synchronization because the game loop runs at 60+ ticks per second and stale position data is worse than no data. They implement custom reliability on top of UDP for critical messages (like score updates).
- **Cloudflare's HTTP/3 adoption:** Cloudflare has rolled out HTTP/3 (QUIC) across their CDN edge, providing faster page loads for websites that enable it, particularly on high-latency or lossy connections common in mobile and emerging markets.

## Review questions

**1. Would this work for file transfer?**

Discarding missing or late pieces leaves holes. A reliable ordered transport provides different guarantees.

**2. What happens after sender restart?**

Use a fresh session identity so a reset counter can start a new sequence.

## Useful Links

- [Wikipedia — Transmission Control Protocol](https://en.wikipedia.org/wiki/Transmission_Control_Protocol)
- [Wikipedia — User Datagram Protocol](https://en.wikipedia.org/wiki/User_Datagram_Protocol)
- [Cloudflare — What is QUIC?](https://www.cloudflare.com/learning/performance/what-is-http3/)
- [Beej's Guide to Network Programming](https://beej.us/guide/bgnet/)
