# Troubleshooting

## Clients connect but there's no audio/video (media doesn't flow)

This is almost always the UDP port range being blocked somewhere between
the client and the server.

1. Confirm ufw allows it: `ufw status` should list `50000:60000/udp`.
2. Confirm your cloud provider's firewall/security-group (separate from
   ufw, e.g. an AWS security group or a Hetzner/DigitalOcean cloud
   firewall) also allows that same UDP range — ufw only controls the OS
   firewall, not a provider-level one in front of it.
3. Ask the affected client to try from a different network. Some corporate
   and mobile-carrier networks block large UDP ranges outright; LiveKit
   should fall back to the TCP port (`7881`) or TURN/TLS (`5349`) in that
   case — if it doesn't, verify `turn.enabled: true` in `livekit.yaml`.
4. Check LiveKit's own logs for ICE candidate gathering:
   ```bash
   docker compose logs -f livekit | grep -i ice
   ```

## TLS certificate isn't issuing

Caddy logs the ACME failure reason directly:

```bash
docker compose logs caddy | grep -i acme
```

Common causes, in order of likelihood:

- **DNS not pointed at this server yet** — see
  [`docs/dns-setup.md`](./dns-setup.md). Verify with `dig +short $LIVEKIT_DOMAIN`.
- **Port 80 not reachable from the internet.** Let's Encrypt's HTTP-01
  challenge needs port 80 open, even though end users only ever hit 443.
  Check `ufw status` and any provider-level firewall.
- **Rate limited.** Let's Encrypt limits certificates per domain per week.
  If you've been experimenting with the same domain repeatedly, switch to
  the [staging CA](https://letsencrypt.org/docs/staging-environment/)
  temporarily by adding `acme_ca https://acme-staging-v02.api.letsencrypt.org/directory`
  to the global options block in the `Caddyfile`.

## TURN fallback isn't kicking in

If direct UDP is blocked and clients still fail to connect at all (rather
than just degrading), confirm:

- `turn.enabled: true` and `turn.domain` matches `LIVEKIT_DOMAIN` in
  `livekit.yaml`.
- `turn.tls_port` (`5349`) and `turn.udp_port` (`3478`) are reachable —
  these aren't in the default ufw rules above; add them if you need TURN
  reachable from networks that block the main media range entirely:
  ```bash
  ufw allow 5349/tcp
  ufw allow 3478/udp
  ```

## General log checking

```bash
docker compose ps                 # both containers should show "Up"
docker compose logs -f livekit
docker compose logs -f caddy
```

## Verifying with livekit-cli

Install [`livekit-cli`](https://github.com/livekit/livekit-cli) locally and
run a smoke test against your deployment without needing a browser:

```bash
livekit-cli create-token \
  --api-key "$LIVEKIT_API_KEY" \
  --api-secret "$LIVEKIT_API_SECRET" \
  --join --room smoke-test --identity cli-tester

livekit-cli room join \
  --url wss://media.example.com \
  --token <token-from-above>
```

If this connects without error, signaling, TLS, and auth are all working
end to end — any remaining issue is specific to a particular client
network (see the media troubleshooting above).
