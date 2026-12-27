# DrimLink Zero-Knowledge Cloud Fallback Relay (Cloudflare Worker + Durable Object)

Lightweight, 100% Zero-Knowledge store-and-delete ciphertext relay for **DrimLink Phase 3.1b Hybrid Mesh-to-Cloud Fallback**.

## Security Guarantees
- **Zero Plaintext / Zero Keys:** Accepts and returns only raw `MeshPacket` wire bytes (X25519 + HKDF-SHA256 + ChaCha20-Poly1305 AEAD).
- **Blinded Mailboxes:** Indexed exclusively by `SHA-256("drimlink-zk-v1:" + recipientOrGroupIdHex)` (64-char hex), sharded 1-Durable-Object-per-mailbox (`env.ZK_MAILBOX.getByName(mailbox)`).
- **Immediate Wipe on Delivery:** Calling `POST /v1/ack` deletes 1-to-1 ciphertexts from SQLite Durable Object storage immediately upon recipient pull; unpulled ciphertexts auto-expire via Durable Object `alarm()`.

## Deploy in 1 Minute
```bash
cd cloudflare_zk_relay
npx wrangler deploy
```
Then paste the deployed `https://drimlink-zk-relay.<your-subdomain>.workers.dev` URL into **DrimLink -> Profile -> Settings -> Cloud relay fallback**.
