import { z } from "zod";
import { db } from "~/server/db";
import { changeDevice, listDevices } from "~/server/services/xteinkDevices";
import {
  nativeLibraryRoute,
  readNativeLibraryBody,
} from "~/server/services/native-library/http";
import { NativeLibraryError } from "~/server/services/native-library/errors";
import { setArticleTag } from "~/server/services/articleService";
import { readerList } from "~/server/services/opdsService";

export const dynamic = "force-dynamic";
async function state(owner: string) {
  const devices = await listDevices(owner);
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
    const result = await changeDevice(owner, input);
    if (!result) throw new NativeLibraryError("missing_device", 404);
    return result;
  });
}
