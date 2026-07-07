# DNS setup

LiveKit and Caddy both need `LIVEKIT_DOMAIN` to already resolve to your
server's public IP **before** you run `docker compose up -d` for the first
time. Two independent things depend on this:

1. **Caddy's automatic TLS.** Caddy requests a certificate from Let's
   Encrypt using the HTTP-01 or TLS-ALPN-01 challenge. Both require Let's
   Encrypt's servers to reach your domain over the internet — if the A
   record isn't live yet, or still points at your old host, the challenge
   fails and Caddy retries with exponential backoff (see
   [`docs/troubleshooting.md`](./troubleshooting.md)).
2. **LiveKit's TURN listener.** `livekit.yaml` sets `turn.domain` to the
   same value, since TURN over TLS also needs a matching, resolvable
   hostname to hand out to clients as an ICE candidate.

## Steps

1. In your DNS provider, create an **A record**:
   | Type | Name                      | Value            |
   | ---- | ------------------------- | ---------------- |
   | A    | `media` (or `@` for root) | your server's IPv4 |

   If your provider supports IPv6, add an **AAAA record** too.

2. Wait for propagation. Check with:

   ```bash
   dig +short media.example.com
   ```

   You should see your server's IP back. This is usually seconds to a few
   minutes, but can take longer depending on your provider's TTL.

3. Only once that resolves correctly, run `./setup.sh` and
   `docker compose up -d`.

## Common mistakes

- Pointing the record at a CDN/proxy (e.g. an orange-clouded record in some
  DNS dashboards) that isn't configured to pass through raw TCP/UDP — this
  breaks WebRTC media entirely. Point it directly at the VPS IP.
- Reusing a domain that still has an old A record cached with a long TTL
  from a previous host.
- Forgetting that `turn.domain` in `livekit.yaml` must match
  `LIVEKIT_DOMAIN` in `.env` — they're wired together via environment
  variable substitution, so this only breaks if you edit one file by hand
  without the other.
