# Project: MusicMatch Security Audit & Hardening

## Architecture
- Backend: Go 1.27 HTTP/WebSocket server (`backend_go`) with SQLite (`musicmatch.db`), JWT authentication (HS256), and in-band WebSocket protocol.
- Frontend: Flutter Web (`lib/features/chat/`, `web/`) deployed to Cloudflare Workers (`musicmatch.gribocekgrib810.workers.dev`).
- Infrastructure: Cloudflare Tunnel (`trucks-notification-mason-measuring.trycloudflare.com`) proxying to `localhost:8000`.

## Feature Inventory
| # | Feature | Description | Milestone | Source |
|---|---|---|---|---|
| 1 | R1.1: WS CheckOrigin Whitelist | Validate Origin in websocket.Upgrader against strict allowed origins (prevent CSWSH) | M1 | Survey 1 & 2 |
| 2 | R1.2: WS Stored Message Integrity | Replace INSERT OR REPLACE with INSERT INTO ... ON CONFLICT DO NOTHING (prevent message overwrite) | M1 | Survey 1 & 2 |
| 3 | R1.3: WS Hub Concurrency & Reconnect | Register/Unregister by Client pointer with SafeSend to prevent panic and reconnect drop | M1 | Survey 1 |
| 4 | R1.4: WS Offline Goroutine Leak | Remove 24h sleeping goroutines; use DB / bounded cleanup queue | M1 | Survey 1 |
| 5 | R1.5: WS Frame Rate Limiting | Enforce per-connection token bucket rate limiter in WebSocket read loop | M1 | Survey 1 & 3 |
| 6 | R2.1: /chat/sync Auth & IDOR Fix | Require valid JWT Bearer/token; enforce callerID == me to prevent IDOR message exfiltration | M1 | Survey 2 & 3 |
| 7 | R2.2: /chat/users Auth & IDOR Fix | Remove unauthenticated ?me= fallback; require valid JWT to query dialog partners | M1 | Survey 2 & 3 |
| 8 | R2.3: /chat/status Auth Enforcement | Require valid JWT to query user online status | M1 | Survey 2 |
| 9 | R2.4: JWT HMAC Algorithm Verification | Explicitly verify SigningMethodHMAC in VerifyToken and handle DB error masking | M1 | Survey 2 |
| 10 | R3.1: SQL Parameterization Audit | Verify strictly parameterized queries across all SQL queries (already parameterized; add LIKE escaping) | M1 | Survey 2 |
| 11 | R3.2: Client & Server Message Sanitization | Implement sanitizeMessageContent in chat_provider.dart and server length/control char limits in chat.go | M1 | Survey 3 |
| 12 | R4.1: Rate Limiter IP Spoofing Fix | Trust X-Forwarded-For only from trusted loopback proxies; bound map memory | M1 | Survey 2 & 3 |
| 13 | R4.2: Heavy Endpoints Rate Limiting | Wrap /music/stream/, /matching/*, /auth/me with rate limiters | M1 | Survey 2 |
| 14 | R4.3: Strict CORS Whitelist | Remove wildcard regexes for multi-tenant domains; allow only explicit frontend origins | M1 | Survey 2 & 3 |
| 15 | R4.4: Security Headers (CSP, HSTS, DENY) | Add CSP to backend HTTP headers; update web/_headers to X-Frame-Options: DENY, HSTS, CSP | M1 | Survey 2 & 3 |
| 16 | R5.1: Automated Unit & Security Tests | Create Go unit & security tests verifying auth, IDOR rejection, rate limiting, and sanitization | M1 | Survey 1, 2, 3 |
| 17 | R5.2: Dynamic Verification & Security Audit Report | Run dynamic tests against tunnel/frontend and generate comprehensive SECURITY_AUDIT_REPORT.md | M1 | Survey 3 |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|---|---|---|---|
| 1 | Comprehensive Security Audit, Hardening & Report | Fix all R1-R4 vulnerabilities in Go backend, Flutter client, and web headers; add Go security tests; dynamically verify; generate SECURITY_AUDIT_REPORT.md | Survey complete | IN_PROGRESS |

## Code Layout
- `backend_go/handlers/chat.go`: WebSocket handler, upgrader, hub, /chat/sync, /chat/users, /chat/status
- `backend_go/handlers/auth.go`: VerifyToken HMAC check
- `backend_go/handlers/chat_security_test.go`: Comprehensive security unit tests for all R1-R4 fixes
- `backend_go/middleware/ratelimit.go`: Safe IP extraction and bounded rate limiter
- `backend_go/main.go`: Strict CORS whitelist, CSP header, endpoint rate limit wrapping
- `lib/features/chat/providers/chat_provider.dart`: Client-side input sanitization and XSS prevention
- `web/_headers`: Frontend HTTP security headers (DENY, HSTS, CSP)
- `SECURITY_AUDIT_REPORT.md`: Comprehensive security audit report at project root
