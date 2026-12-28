import { z } from "zod";
import { eq } from "drizzle-orm";
import { TRPCError } from "@trpc/server";
import {
  createTRPCRouter,
  protectedProcedure,
  publicProcedure,
} from "~/server/api/trpc";
import { articles } from "~/server/db/schema";
import {
  articleCreateFromTextSchema,
  articleSaveDestinationSchema,
  articleReExtractSchema,
} from "~/schemas/article";
import {
  setArticleTag,
  changeArticleQueue,
  undoArticleQueueChange,
  listTags,
  createArticleFromText,
  createArticleFromUrl,
  deleteArticle,
  generateShareLink,
  getArticle,
  listArticles,
  reExtractArticle,
  updateArticle,
} from "~/server/services/articleService";

import { readerList } from "~/server/services/opdsService";
const articleId = z.string().uuid();
const queueState = z.object({
  isArchived: z.boolean(),
  queuePosition: z.number().int().safe().nullable(),
});

export const articleRouter = createTRPCRouter({
  xteink: protectedProcedure.query(({ ctx }) =>
    readerList(ctx.session.user.id),
  ),
  setXteink: protectedProcedure
    .input(z.object({ articleId, queued: z.boolean() }))
    .mutation(async ({ ctx, input }) => {
      const result = await setArticleTag(
        ctx.db,
        ctx.session.user.id,
        input.articleId,
        "xteink",
        input.queued,
      );
      if (!result) throw new TRPCError({ code: "NOT_FOUND" });
      if (result === "full")
        throw new TRPCError({
          code: "CONFLICT",
          message: "Remove a tag first (maximum 20).",
        });
      return result;
    }),
  getAll: protectedProcedure.query(async ({ ctx }) => {
    const { data } = await listArticles(ctx.db, ctx.session.user.id, {
      isArchived: false,
      queueOrder: true,
    });
    return data;
  }),

  getArchived: protectedProcedure.query(async ({ ctx }) => {
    const { data } = await listArticles(ctx.db, ctx.session.user.id, {
      isArchived: true,
    });
    return data;
  }),

  getFavorites: protectedProcedure.query(async ({ ctx }) => {
    const { data } = await listArticles(ctx.db, ctx.session.user.id, {
      isFavorite: true,
    });
    return data;
  }),

  search: protectedProcedure
    .input(
      z.object({
        q: z.string().trim().max(200).optional(),
        tag: z.string().optional(),
      }),
    )
    .query(async ({ ctx, input }) => {
      const { data } = await listArticles(ctx.db, ctx.session.user.id, {
        ...input,
        searchLibrary: true,
      });
      return data;
    }),

  getTags: protectedProcedure.query(({ ctx }) =>
    listTags(ctx.db, ctx.session.user.id),
  ),

  changeQueue: protectedProcedure
    .input(
      z.object({
        id: articleId,
        action: z.enum(["top", "bottom", "archive", "restore"]),
      }),
    )
    .mutation(async ({ ctx, input }) => {
      const change = await changeArticleQueue(
        ctx.db,
        ctx.session.user.id,
        input.id,
        input.action,
      );
      if (!change)
        throw new TRPCError({
          code: "CONFLICT",
          message: "Article is no longer in that list.",
        });
      return change;
    }),

  undoQueueChange: protectedProcedure
    .input(z.object({ id: articleId, before: queueState, after: queueState }))
    .mutation(async ({ ctx, input }) => {
      const undone = await undoArticleQueueChange(
        ctx.db,
        ctx.session.user.id,
        input.id,
        input.before,
        input.after,
      );
      if (!undone)
        throw new TRPCError({
          code: "CONFLICT",
          message: "The article changed after that action.",
        });
    }),

  organize: protectedProcedure
    .input(
      z.object({
        id: articleId,
        patch: z.union([
          z.object({ isFavorite: z.boolean() }),
          z.object({ tags: z.array(z.string().trim().min(1).max(50)).max(20) }),
        ]),
      }),
    )
    .mutation(async ({ ctx, input }) => {
      const updated = await updateArticle(
        ctx.db,
        ctx.session.user.id,
        input.id,
        input.patch,
      );
      if (!updated)
        throw new TRPCError({
          code: "NOT_FOUND",
          message: "Article not found.",
        });
    }),

  get: protectedProcedure
    .input(z.object({ id: z.string() }))
    .query(async ({ ctx, input }) => {
      return getArticle(ctx.db, ctx.session.user.id, input.id);
    }),

  create: protectedProcedure
    .input(
      z.object({
        url: z.string().url(),
        destination: articleSaveDestinationSchema.optional(),
        folderId: z.string().optional(),
        tags: z.array(z.string()).optional(),
      }),
    )
    .mutation(async ({ ctx, input }) => {
      return createArticleFromUrl(ctx.db, ctx.session.user.id, input);
    }),

  createFromText: protectedProcedure
    .input(articleCreateFromTextSchema)
    .mutation(async ({ ctx, input }) => {
      return createArticleFromText(ctx.db, ctx.session.user.id, input);
    }),

  reExtract: protectedProcedure
    .input(articleReExtractSchema)
    .mutation(async ({ ctx, input }) => {
      try {
        return await reExtractArticle(
          ctx.db,
          ctx.session.user.id,
          input.articleId,
        );
      } catch (error) {
        const message =
          error instanceof Error ? error.message : "Re-extraction failed";
        throw new TRPCError({
          code: "BAD_REQUEST",
          message,
        });
      }
    }),

  updateMetadata: protectedProcedure
    .input(
      z
        .object({
          id: z.string(),
          title: z.string().min(1).optional(),
          url: z.string().url().optional(),
        })
        .refine((data) => Boolean(data.title ?? data.url), {
          message: "At least one field (title or url) must be provided",
        }),
    )
    .mutation(async ({ ctx, input }) => {
      const updated = await updateArticle(
        ctx.db,
        ctx.session.user.id,
        input.id,
        {
          title: input.title,
          url: input.url,
        },
      );

      return {
        success: !!updated,
        article: updated,
      };
    }),

  archive: protectedProcedure
    .input(z.object({ id: z.string() }))
    .mutation(async ({ ctx, input }) => {
      const updated = await updateArticle(
        ctx.db,
        ctx.session.user.id,
        input.id,
        {
          isArchived: true,
        },
      );
      return { success: !!updated };
    }),

  unarchive: protectedProcedure
    .input(z.object({ id: z.string() }))
    .mutation(async ({ ctx, input }) => {
      const updated = await updateArticle(
        ctx.db,
        ctx.session.user.id,
        input.id,
        {
          isArchived: false,
        },
      );
      return { success: !!updated };
    }),

  delete: protectedProcedure
    .input(z.object({ id: z.string() }))
    .mutation(async ({ ctx, input }) => {
      const success = await deleteArticle(
        ctx.db,
        ctx.session.user.id,
        input.id,
      );
      return { success };
    }),

  markAsRead: protectedProcedure
    .input(z.object({ id: z.string() }))
    .mutation(async ({ ctx, input }) => {
      const updated = await updateArticle(
        ctx.db,
        ctx.session.user.id,
        input.id,
        {
          isRead: true,
        },
      );
      return { success: !!updated };
    }),

  markAsUnread: protectedProcedure
    .input(z.object({ id: z.string() }))
    .mutation(async ({ ctx, input }) => {
      const updated = await updateArticle(
        ctx.db,
        ctx.session.user.id,
        input.id,
        {
          isRead: false,
        },
      );
      return { success: !!updated };
    }),

  /**
   * Generate or get existing share link for an article
   */
  generateShareLink: protectedProcedure
    .input(z.object({ id: z.string() }))
    .mutation(async ({ ctx, input }) => {
      const shareToken = await generateShareLink(
        ctx.db,
        ctx.session.user.id,
        input.id,
      );
      return { shareToken };
    }),

  /**
   * Get article by share token (public, no auth required)
   */
  getByShareToken: publicProcedure
    .input(z.object({ token: z.string() }))
    .query(async ({ ctx, input }) => {
      const row = await ctx.db.query.articles.findFirst({
        where: eq(articles.shareToken, input.token),
        columns: {
          id: true,
          url: true,
          title: true,
          content: true,
          excerpt: true,
          author: true,
          publishedAt: true,
          readingTime: true,
          wordCount: true,
          metadata: true,
          shareToken: true,
          createdAt: true,
          updatedAt: true,
        },
      });

      if (!row) return undefined;

      return {
        ...row,
        isFavorite: false,
        readAt: null,
        isRead: false,
        isArchived: false,
        folderId: null,
        tags: null,
      };
    }),
});
