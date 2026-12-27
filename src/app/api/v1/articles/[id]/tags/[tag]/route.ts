import { z } from "zod";
import { db } from "~/server/db";
import { RIL_WRITE_SCOPE } from "~/lib/paraConstants";
import { ApiError, defineRoute } from "~/server/lib/apiHandler";
import { setArticleTag } from "~/server/services/articleService";
const membership = (enabled: boolean) =>
  defineRoute(RIL_WRITE_SCOPE, async (ctx) => {
    const result = await setArticleTag(
      db,
      ctx.userId,
      z.string().uuid().parse(ctx.param("id")),
      z.string().trim().min(1).max(50).parse(ctx.param("tag")),
      enabled,
    );
    if (!result) throw new ApiError(404, "not_found", "Article not found");
    if (result === "full")
      throw new ApiError(409, "tag_limit", "Remove a tag first (maximum 20).");
    return result;
  });
export const PUT = membership(true);
export const DELETE = membership(false);
