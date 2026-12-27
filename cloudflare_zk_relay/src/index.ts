import { DurableObject } from "cloudflare:workers";

export interface Env {
  ZK_MAILBOX: DurableObjectNamespace<ZkMailboxDurableObject>;
}

export interface ZkPacketWire {
  msgId: string;
  mailbox: string;
  isDirect: boolean;
  packetB64: string;
  expiresAtMs: number;
}

const MAX_BODY_BYTES = 512 * 1024;
const MAX_PACKET_B64_LEN = 360 * 1024;
const MAX_TTL_MS = 24 * 60 * 60 * 1000;
const MAX_PACKETS_PER_MAILBOX = 120;
const HEX_16 = /^[0-9a-f]{16}$/;
const HEX_64 = /^[0-9a-f]{64}$/;

/**
 * Per-mailbox Zero-Knowledge SQLite Durable Object (`env.ZK_MAILBOX.getByName(mailbox)`).
 *
 * Stores ONLY blinded SHA-256 mailbox tags and opaque E2EE ChaCha20-Poly1305 `MeshPacket`
 * ciphertexts. Immediately deletes 1-to-1 ciphertexts on `/v1/ack` and auto-purges expired
 * rows via Durable Object `alarm()`.
 */
export class ZkMailboxDurableObject extends DurableObject<Env> {
  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    ctx.blockConcurrencyWhile(async () => {
      this.ctx.storage.sql.exec(`
        CREATE TABLE IF NOT EXISTS zk_packets (
          msg_id TEXT PRIMARY KEY,
          mailbox TEXT NOT NULL,
          is_direct INTEGER NOT NULL DEFAULT 1,
          packet_b64 TEXT NOT NULL,
          expires_at_ms INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_zk_expires
        ON zk_packets (expires_at_ms ASC);
      `);
    });
  }

  async depositPackets(items: ZkPacketWire[]): Promise<number> {
    const now = Date.now();
    this.pruneExpiredSync(now);

    let stored = 0;
    for (const item of items) {
      if (
        !HEX_16.test(item.msgId) ||
        !HEX_64.test(item.mailbox) ||
        !item.packetB64 ||
        item.packetB64.length > MAX_PACKET_B64_LEN
      ) {
        continue;
      }
      const clampedExpiry = Math.min(
        Math.max(now + 10_000, item.expiresAtMs),
        now + MAX_TTL_MS
      );
      this.ctx.storage.sql.exec(
        `INSERT OR REPLACE INTO zk_packets (msg_id, mailbox, is_direct, packet_b64, expires_at_ms)
         VALUES (?, ?, ?, ?, ?)`,
        item.msgId,
        item.mailbox,
        item.isDirect ? 1 : 0,
        item.packetB64,
        clampedExpiry
      );
      stored++;
    }

    // Enforce bounded per-mailbox capacity (evict oldest expiring rows if over cap)
    this.ctx.storage.sql.exec(
      `DELETE FROM zk_packets
       WHERE msg_id NOT IN (
         SELECT msg_id FROM zk_packets
         ORDER BY expires_at_ms DESC
         LIMIT ?
       )`,
      MAX_PACKETS_PER_MAILBOX
    );

    await this.rescheduleNextExpiryAlarm();
    return stored;
  }

  async pullPackets(mailbox: string): Promise<ZkPacketWire[]> {
    const now = Date.now();
    this.pruneExpiredSync(now);

    const rows = this.ctx.storage.sql
      .exec<{
        msg_id: string;
        mailbox: string;
        is_direct: number;
        packet_b64: string;
        expires_at_ms: number;
      }>(
        `SELECT msg_id, mailbox, is_direct, packet_b64, expires_at_ms
         FROM zk_packets
         WHERE mailbox = ? AND expires_at_ms > ?
         ORDER BY expires_at_ms ASC`,
        mailbox,
        now
      )
      .toArray();

    return rows.map((r) => ({
      msgId: r.msg_id,
      mailbox: r.mailbox,
      isDirect: r.is_direct === 1,
      packetB64: r.packet_b64,
      expiresAtMs: r.expires_at_ms,
    }));
  }

  async deletePackets(msgIds: string[]): Promise<number> {
    let deleted = 0;
    for (const rawId of msgIds) {
      const id = rawId.trim().toLowerCase();
      if (!HEX_16.test(id)) continue;
      const cursor = this.ctx.storage.sql.exec(
        "DELETE FROM zk_packets WHERE msg_id = ?",
        id
      );
      deleted += cursor.rowsWritten;
    }
    await this.rescheduleNextExpiryAlarm();
    return deleted;
  }

  override async alarm(): Promise<void> {
    this.pruneExpiredSync(Date.now());
    await this.rescheduleNextExpiryAlarm();
  }

  private pruneExpiredSync(now: number): void {
    this.ctx.storage.sql.exec(
      "DELETE FROM zk_packets WHERE expires_at_ms <= ?",
      now
    );
  }

  private async rescheduleNextExpiryAlarm(): Promise<void> {
    const rows = this.ctx.storage.sql
      .exec<{ next_exp: number | null }>(
        "SELECT MIN(expires_at_ms) AS next_exp FROM zk_packets"
      )
      .toArray();
    const nextExp = rows[0]?.next_exp ?? null;
    if (nextExp !== null && nextExp > 0) {
      await this.ctx.storage.setAlarm(Math.max(Date.now() + 5_000, nextExp));
    } else {
      await this.ctx.storage.deleteAlarm();
    }
  }
}

function jsonResponse(body: unknown, status = 200): Response {
  return Response.json(body, {
    status,
    headers: {
      "Cache-Control": "no-store",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type",
    },
  });
}

async function readBoundedJson(request: Request): Promise<Record<string, unknown> | null> {
  const lenHeader = request.headers.get("content-length");
  if (lenHeader && Number(lenHeader) > MAX_BODY_BYTES) {
    return null;
  }
  const buf = await request.arrayBuffer();
  if (buf.byteLength === 0 || buf.byteLength > MAX_BODY_BYTES) {
    return null;
  }
  const parsed: unknown = JSON.parse(new TextDecoder().decode(buf));
  if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
    return null;
  }
  return parsed as Record<string, unknown>;
}

export default {
  async fetch(request: Request, env: Env, _ctx: ExecutionContext): Promise<Response> {
    if (request.method === "OPTIONS") {
      return jsonResponse({ ok: true });
    }

    const url = new URL(request.url);
    if (request.method === "GET" && (url.pathname === "/" || url.pathname === "/health")) {
      return jsonResponse({
        service: "drimlink-zk-relay",
        mode: "zero-knowledge-ciphertext-only",
        ok: true,
      });
    }

    if (request.method !== "POST") {
      return jsonResponse({ error: "Method not allowed" }, 405);
    }

    let body: Record<string, unknown> | null = null;
    try {
      body = await readBoundedJson(request);
    } catch {
      return jsonResponse({ error: "Invalid JSON payload" }, 400);
    }
    if (!body) {
      return jsonResponse({ error: "Empty or oversized payload" }, 413);
    }

    if (url.pathname === "/v1/deposit") {
      const rawPackets = Array.isArray(body.packets) ? body.packets : [];
      const byMailbox = new Map<string, ZkPacketWire[]>();
      for (const item of rawPackets.slice(0, 32)) {
        if (typeof item !== "object" || item === null) continue;
        const rec = item as Record<string, unknown>;
        const msgId = String(rec.msgId ?? "").trim().toLowerCase();
        const mailbox = String(rec.mailbox ?? "").trim().toLowerCase();
        const packetB64 = String(rec.packetB64 ?? "").trim();
        const expiresAtMs = Number(rec.expiresAtMs ?? 0);
        const isDirect = Boolean(rec.isDirect ?? true);
        if (!HEX_16.test(msgId) || !HEX_64.test(mailbox) || !packetB64) continue;

        const bucket = byMailbox.get(mailbox) ?? [];
        bucket.push({ msgId, mailbox, isDirect, packetB64, expiresAtMs });
        byMailbox.set(mailbox, bucket);
      }

      let stored = 0;
      for (const [mailbox, items] of byMailbox.entries()) {
        const stub = env.ZK_MAILBOX.getByName(mailbox);
        stored += await stub.depositPackets(items);
      }
      console.log(JSON.stringify({ event: "zk_deposit", mailboxes: byMailbox.size, stored }));
      return jsonResponse({ stored });
    }

    if (url.pathname === "/v1/pull") {
      const rawBoxes = Array.isArray(body.mailboxes) ? body.mailboxes : [];
      const uniqueBoxes = Array.from(
        new Set(
          rawBoxes
            .map((m) => String(m ?? "").trim().toLowerCase())
            .filter((m) => HEX_64.test(m))
        )
      ).slice(0, 24);

      const results = await Promise.all(
        uniqueBoxes.map(async (mb) => {
          const stub = env.ZK_MAILBOX.getByName(mb);
          return stub.pullPackets(mb);
        })
      );
      const packets = results.flat();
      return jsonResponse({ packets });
    }

    if (url.pathname === "/v1/ack") {
      const mailbox = String(body.mailbox ?? "").trim().toLowerCase();
      const rawIds = Array.isArray(body.msgIds) ? body.msgIds : [];
      if (!HEX_64.test(mailbox)) {
        return jsonResponse({ error: "Invalid blinded mailbox hash" }, 400);
      }
      const msgIds = rawIds
        .map((id) => String(id ?? "").trim().toLowerCase())
        .filter((id) => HEX_16.test(id))
        .slice(0, 64);

      const stub = env.ZK_MAILBOX.getByName(mailbox);
      const deleted = await stub.deletePackets(msgIds);
      console.log(JSON.stringify({ event: "zk_ack_purge", deleted }));
      return jsonResponse({ deleted });
    }

    return jsonResponse({ error: "Not found" }, 404);
  },
} satisfies ExportedHandler<Env>;
