import { and, desc, eq, isNull, sql } from "drizzle-orm";

import { db } from "~/server/db";
import { apiKeys as keys } from "~/server/db/schema";
import {
  generateDevicePassword,
  hashApiKey,
  getApiKeyPrefix,
} from "~/server/lib/apiKey";
const deviceKeys = (owner: string) =>
  and(
    eq(keys.userId, owner),
    isNull(keys.revokedAt),
    sql`${keys.scopes} = ARRAY['opds:read']::text[]`,
  );
export async function listDevices(owner: string) {
  return db
    .select({ id: keys.id, label: keys.label, lastUsedAt: keys.lastUsedAt })
    .from(keys)
    .where(deviceKeys(owner))
    .orderBy(desc(keys.createdAt));
}
export async function changeDevice(
  owner: string,
  input:
    | { action: "create" }
    | { action: "replace" | "disconnect"; id: string },
) {
  return db.transaction(async (tx) => {
    let label = "Xteink";
    if (input.action !== "create") {
      const [removed] = await tx
        .update(keys)
        .set({ revokedAt: new Date() })
        .where(and(deviceKeys(owner), eq(keys.id, input.id)))
        .returning({ label: keys.label });
      if (!removed) return null;
      if (input.action === "disconnect") return { disconnected: true };
      label = removed.label;
    }
    const password = generateDevicePassword();
    const [device] = await tx
      .insert(keys)
      .values({
        label,
        userId: owner,
        scopes: ["opds:read"],
        keyHash: hashApiKey(password),
        keyPrefix: getApiKeyPrefix(password),
      })
      .returning({ id: keys.id });
    return { password, id: device!.id };
  });
}
