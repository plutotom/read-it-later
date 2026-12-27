import { and, desc, eq, isNull, sql } from "drizzle-orm";
import { z } from "zod";
import { db } from "~/server/db";
import { apiKeys as keys } from "~/server/db/schema";
import {
  generateDevicePassword,
  hashApiKey,
  getApiKeyPrefix,
} from "~/server/lib/apiKey";
import {
  nativeLibraryRoute,
  readNativeLibraryBody,
} from "~/server/services/native-library/http";
import { NativeLibraryError } from "~/server/services/native-library/errors";
import { setArticleTag } from "~/server/services/articleService";
import { readerList } from "~/server/services/opdsService";

export const dynamic = "force-dynamic";
const deviceKeys = (owner: string) =>
  and(
    eq(keys.userId, owner),
    isNull(keys.revokedAt),
    sql`${keys.scopes} = ARRAY['opds:read']::text[]`,
  );
async function state(owner: string) {
  const devices = await db
    .select({ id: keys.id, label: keys.label, lastUsedAt: keys.lastUsedAt })
    .from(keys)
    .where(deviceKeys(owner))
    .orderBy(desc(keys.createdAt));
  return { devices, ...(await readerList(owner)) };
}
export function GET(request: Request) {
  return nativeLibraryRoute(request, state);
}
const command = z.discriminatedUnion("action", [
  z.object({ action: z.literal("add"), id: z.string().uuid() }).strict(),
  z.object({ action: z.literal("remove"), id: z.string().uuid() }).strict(),
  z.object({ action: z.literal("create") }).strict(),
  z.object({ action: z.literal("replace"), id: z.string().uuid() }).strict(),
  z.object({ action: z.literal("disconnect"), id: z.string().uuid() }).strict(),
]);
export function POST(request: Request) {
  return nativeLibraryRoute(request, async (owner) => {
    const parsed = command.safeParse(await readNativeLibraryBody(request));
    if (!parsed.success) throw new NativeLibraryError("invalid_action", 400);
    const input = parsed.data;
    if (input.action === "add" || input.action === "remove") {
      const result = await setArticleTag(
        db,
        owner,
        input.id,
        "xteink",
        input.action === "add",
      );
      if (!result) throw new NativeLibraryError("missing_article", 404);
      if (result === "full") throw new NativeLibraryError("tag_limit", 409);
      return state(owner);
    }
    return db.transaction(async (tx) => {
      let label = "Xteink";
      if (input.action !== "create") {
        const [removed] = await tx
          .update(keys)
          .set({ revokedAt: new Date() })
          .where(and(deviceKeys(owner), eq(keys.id, input.id)))
          .returning({ label: keys.label });
        if (!removed) throw new NativeLibraryError("missing_device", 404);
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
  });
}
