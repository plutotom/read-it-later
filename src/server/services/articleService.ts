/**
 * Article service — single source of truth for article reads/writes.
 *
 * Both the tRPC router (`src/server/api/routers/article.ts`) and the public
 * REST API (`/api/v1/articles`) call these functions so the two surfaces never
 * drift. Every function scopes its queries to `userId`.
 */
import {
  and,
  arrayContains,
  eq,
  ilike,
  isNull,
  lt,
  or,
  sql,
} from "drizzle-orm";
import { JSDOM } from "jsdom";
import { nanoid } from "nanoid";
import type { db as Db } from "~/server/db";
import {
  articles,
  nextArticleQueuePosition,
  paraExports,
} from "~/server/db/schema";
import { normalizeManualArticleContent } from "~/server/services/articleContentNormalizer";
import { ArticleExtractor } from "~/server/services/articleExtractor";
import { refreshExportFromArticle } from "~/server/services/paraExportService";
import { normalizeArticleUrl } from "~/lib/article-url";
import { isPdfArticle } from "~/lib/article-content-kind";
import type { ArticleMetadata } from "~/types/article";
import {
  countArticleWords,
  readingTimeFromWordCount,
} from "~/server/lib/articleWordCount";
import type {
  ArticleCreateFromTextInput,
  ArticleCreateInput,
} from "~/schemas/article";

type Database = typeof Db;
type Article = typeof articles.$inferSelect;

export type ListArticlesOptions = {
  isArchived?: boolean;
  queueOrder?: boolean;
  searchLibrary?: boolean;
  isRead?: boolean;
  isFavorite?: boolean;
  folderId?: string;
  tag?: string;
  /** Case-insensitive substring match across title, excerpt and content. */
  q?: string;
  /** When set, results are paginated and a `nextCursor` is returned. */
  limit?: number;
  cursor?: string;
};

export type ListArticlesResult = {
  data: Article[];
  nextCursor: string | null;
};

// Opaque cursor encodes (createdAt, id) of the last returned row.
export function encodeCursor(
  article: Pick<Article, "createdAt" | "id">,
): string {
  return Buffer.from(
    `${article.createdAt.toISOString()}|${article.id}`,
    "utf8",
  ).toString("base64url");
}

export function decodeCursor(
  cursor: string,
): { createdAt: Date; id: string } | null {
  try {
    const decoded = Buffer.from(cursor, "base64url").toString("utf8");
    const sep = decoded.lastIndexOf("|");
    if (sep === -1) return null;
    const createdAt = new Date(decoded.slice(0, sep));
    const id = decoded.slice(sep + 1);
    if (Number.isNaN(createdAt.getTime()) || !id) return null;
    return { createdAt, id };
  } catch {
    return null;
  }
}

export async function listArticles(
  db: Database,
  userId: string,
  opts: ListArticlesOptions = {},
): Promise<ListArticlesResult> {
  const conditions = [eq(articles.userId, userId)];

  if (opts.isArchived !== undefined) {
    conditions.push(eq(articles.isArchived, opts.isArchived));
  }
  if (opts.isRead !== undefined) {
    conditions.push(eq(articles.isRead, opts.isRead));
  }
  if (opts.isFavorite !== undefined) {
    conditions.push(eq(articles.isFavorite, opts.isFavorite));
  }
  if (opts.folderId !== undefined) {
    conditions.push(eq(articles.folderId, opts.folderId));
  }
  if (opts.tag !== undefined) {
    conditions.push(arrayContains(articles.tags, [opts.tag]));
  }
  if (opts.q && opts.q.trim().length > 0) {
    const query = opts.q.trim();
    const pattern = `%${opts.searchLibrary ? query.replace(/[\\%_]/g, "\\$&") : query}%`;
    const textMatch = or(
      ilike(articles.title, pattern),
      ilike(articles.excerpt, pattern),
      ilike(articles.content, pattern),
      opts.searchLibrary
        ? or(
            ilike(articles.url, pattern),
            ilike(articles.author, pattern),
            sql`${articles.metadata}->>'siteName' ilike ${pattern}`,
            sql`exists (select 1 from unnest(${articles.tags}) as tag where tag ilike ${pattern})`,
          )
        : undefined,
    );
    if (textMatch) conditions.push(textMatch);
  }

  if (opts.cursor) {
    const decoded = decodeCursor(opts.cursor);
    if (!decoded) {
      return { data: [], nextCursor: null };
    }
    // (createdAt, id) descending keyset pagination
    const keyset = or(
      lt(articles.createdAt, decoded.createdAt),
      and(
        eq(articles.createdAt, decoded.createdAt),
        lt(articles.id, decoded.id),
      ),
    );
    if (keyset) conditions.push(keyset);
  }

  const limit = opts.limit;
  const rows = await db.query.articles.findMany({
    where: and(...conditions),
    orderBy: (t, { desc }) => [
      ...(opts.queueOrder ? [sql`coalesce(${t.queuePosition}, 0)`] : []),
      desc(t.createdAt),
      desc(t.id),
    ],
    // fetch one extra to know whether another page exists
    limit: limit === undefined ? undefined : limit + 1,
  });

  if (limit === undefined) {
    return { data: rows, nextCursor: null };
  }

  const hasMore = rows.length > limit;
  const data = hasMore ? rows.slice(0, limit) : rows;
  const last = data[data.length - 1];
  return {
    data,
    nextCursor: hasMore && last ? encodeCursor(last) : null,
  };
}

export async function getArticle(
  db: Database,
  userId: string,
  id: string,
): Promise<Article | undefined> {
  return db.query.articles.findFirst({
    where: and(eq(articles.id, id), eq(articles.userId, userId)),
  });
}

export async function createArticleFromUrl(
  db: Database,
  userId: string,
  input: ArticleCreateInput,
): Promise<Article> {
  const url = normalizeArticleUrl(input.url);
  const extracted = await ArticleExtractor.extractFromUrl(url);

  const [created] = await db
    .insert(articles)
    .values({
      userId,
      url,
      title: extracted.title,
      content: extracted.content,
      excerpt: extracted.excerpt ?? null,
      author: input.author ?? extracted.author ?? null,
      publishedAt: extracted.publishedAt ?? null,
      wordCount: extracted.wordCount ?? null,
      readingTime: extracted.readingTime ?? null,
      isArchived: input.destination === "archive",
      queuePosition:
        input.destination === "top"
          ? sql`-${nextArticleQueuePosition}`
          : undefined,
      folderId: input.folderId ?? null,
      tags: input.tags ?? null,
      metadata: extracted.metadata ?? null,
    })
    .returning();

  if (!created) throw new Error("Failed to create article");
  return created;
}

export async function createArticleFromText(
  db: Database,
  userId: string,
  input: ArticleCreateFromTextInput,
): Promise<Article> {
  const placeholderUrl = `text://manual-${Date.now()}-${Math.random()
    .toString(36)
    .slice(2, 11)}`;
  const articleUrl = input.url
    ? normalizeArticleUrl(input.url)
    : placeholderUrl;
  const htmlContent = normalizeManualArticleContent(input.content);

  const dom = new JSDOM(htmlContent);
  const document = dom.window.document;
  const plainText = document.textContent ?? "";
  const wordCount = countArticleWords(plainText);
  const readingTime = readingTimeFromWordCount(wordCount);

  const firstParagraph = document.querySelector("p");
  const excerpt =
    firstParagraph?.textContent?.trim() ?? plainText.substring(0, 200).trim();

  const [created] = await db
    .insert(articles)
    .values({
      userId,
      url: articleUrl,
      title: input.title,
      content: htmlContent,
      excerpt: excerpt.length > 0 ? excerpt : null,
      author: input.author ?? null,
      publishedAt: input.publishedAt ?? null,
      wordCount,
      readingTime,
      isArchived: input.destination === "archive",
      queuePosition:
        input.destination === "top"
          ? sql`-${nextArticleQueuePosition}`
          : undefined,
      folderId: input.folderId ?? null,
      tags: input.tags ?? null,
      metadata: {
        siteName: "Manual Entry",
        siteUrl: articleUrl,
        description: excerpt,
        language: "en",
        category: "Manual Entry",
      },
    })
    .returning();

  if (!created) throw new Error("Failed to create article");
  return created;
}

export type UpdateArticlePatch = {
  title?: string;
  url?: string;
  folderId?: string | null;
  tags?: string[] | null;
  isFavorite?: boolean;
  isRead?: boolean;
  isArchived?: boolean;
};

export async function updateArticle(
  db: Database,
  userId: string,
  id: string,
  patch: UpdateArticlePatch,
): Promise<Article | undefined> {
  const updateData: Partial<typeof articles.$inferInsert> = {};
  if (patch.title !== undefined) updateData.title = patch.title;
  if (patch.url !== undefined) updateData.url = normalizeArticleUrl(patch.url);
  if (patch.folderId !== undefined) updateData.folderId = patch.folderId;
  if (patch.tags !== undefined) updateData.tags = patch.tags;
  if (patch.isFavorite !== undefined) updateData.isFavorite = patch.isFavorite;
  if (patch.isArchived !== undefined) updateData.isArchived = patch.isArchived;
  if (patch.isRead !== undefined) {
    updateData.isRead = patch.isRead;
    updateData.readAt = patch.isRead ? new Date() : null;
  }

  if (Object.keys(updateData).length === 0) {
    return getArticle(db, userId, id);
  }

  const [updated] = await db
    .update(articles)
    .set(updateData)
    .where(and(eq(articles.id, id), eq(articles.userId, userId)))
    .returning();

  // Keep the e-reader export's title/content in sync when the title changes.
  if (updated && patch.title !== undefined) {
    const exportRow = await db.query.paraExports.findFirst({
      where: and(
        eq(paraExports.articleId, updated.id),
        eq(paraExports.userId, userId),
      ),
    });
    if (exportRow) {
      await refreshExportFromArticle(db, exportRow, updated);
    }
  }

  return updated;
}

type QueueState = Pick<Article, "isArchived" | "queuePosition">;

export async function changeArticleQueue(
  db: Database,
  userId: string,
  id: string,
  action: "top" | "bottom" | "archive" | "restore",
): Promise<{ before: QueueState; after: QueueState } | undefined> {
  return db.transaction(async (tx) => {
    const [before] = await tx
      .select({
        isArchived: articles.isArchived,
        queuePosition: articles.queuePosition,
      })
      .from(articles)
      .where(and(eq(articles.userId, userId), eq(articles.id, id)))
      .for("update");
    if (before?.isArchived !== (action === "restore")) return undefined;

    const [after] = await tx
      .update(articles)
      .set({
        isArchived: action === "archive",
        queuePosition:
          action === "top"
            ? sql`-${nextArticleQueuePosition}`
            : nextArticleQueuePosition,
      })
      .where(and(eq(articles.userId, userId), eq(articles.id, id)))
      .returning({
        isArchived: articles.isArchived,
        queuePosition: articles.queuePosition,
      });
    return after ? { before, after } : undefined;
  });
}

export async function undoArticleQueueChange(
  db: Database,
  userId: string,
  id: string,
  before: QueueState,
  after: QueueState,
): Promise<boolean> {
  const result = await db
    .update(articles)
    .set(before)
    .where(
      and(
        eq(articles.id, id),
        eq(articles.userId, userId),
        eq(articles.isArchived, after.isArchived),
        after.queuePosition === null
          ? isNull(articles.queuePosition)
          : eq(articles.queuePosition, after.queuePosition),
      ),
    )
    .returning({ id: articles.id });
  return result.length > 0;
}

export async function reExtractArticle(
  db: Database,
  userId: string,
  articleId: string,
): Promise<Article> {
  const article = await getArticle(db, userId, articleId);
  if (!article) {
    throw new Error("Article not found");
  }
  if (!isPdfArticle(article)) {
    throw new Error("Re-extraction is only supported for PDF articles");
  }

  const url = normalizeArticleUrl(article.url);
  const response = await fetch(url, {
    headers: {
      "User-Agent":
        "Mozilla/5.0 (compatible; ReadItLater/1.0; +https://github.com/mozilla/readability)",
    },
  });

  if (!response.ok) {
    throw new Error(
      `Failed to fetch PDF: ${response.status} ${response.statusText}`,
    );
  }

  const body = await response.arrayBuffer();
  const contentType = response.headers.get("content-type");
  const extracted = await ArticleExtractor.extractPdfFromBuffer(
    url,
    body,
    contentType,
  );

  const existingMeta =
    article.metadata && typeof article.metadata === "object"
      ? (article.metadata as ArticleMetadata)
      : {};

  const [updated] = await db
    .update(articles)
    .set({
      title: extracted.title,
      url,
      content: extracted.content,
      excerpt: extracted.excerpt ?? null,
      author: extracted.author ?? null,
      wordCount: extracted.wordCount ?? null,
      readingTime: extracted.readingTime ?? null,
      metadata: {
        ...existingMeta,
        ...extracted.metadata,
      },
    })
    .where(and(eq(articles.id, articleId), eq(articles.userId, userId)))
    .returning();

  if (!updated) {
    throw new Error("Failed to update article");
  }

  const exportRow = await db.query.paraExports.findFirst({
    where: and(
      eq(paraExports.articleId, updated.id),
      eq(paraExports.userId, userId),
    ),
  });
  if (exportRow) {
    await refreshExportFromArticle(db, exportRow, updated);
  }

  return updated;
}

export async function deleteArticle(
  db: Database,
  userId: string,
  id: string,
): Promise<boolean> {
  const result = await db
    .delete(articles)
    .where(and(eq(articles.id, id), eq(articles.userId, userId)))
    .returning({ id: articles.id });
  return result.length > 0;
}

/** Returns the article's share token, creating one if it doesn't exist. */
export async function generateShareLink(
  db: Database,
  userId: string,
  id: string,
): Promise<string> {
  const article = await db.query.articles.findFirst({
    where: and(eq(articles.id, id), eq(articles.userId, userId)),
    columns: { id: true, shareToken: true },
  });

  if (!article) throw new Error("Article not found");
  if (article.shareToken) return article.shareToken;

  const token = nanoid();
  await db
    .update(articles)
    .set({ shareToken: token })
    .where(and(eq(articles.id, id), eq(articles.userId, userId)));

  return token;
}

export type TagCount = { tag: string; count: number };

/** Distinct tags across the user's articles, with article counts. */
export async function listTags(
  db: Database,
  userId: string,
): Promise<TagCount[]> {
  const rows = await db.execute<{ tag: string; count: number }>(sql`
    SELECT tag, count(*)::int AS count
    FROM (
      SELECT unnest(${articles.tags}) AS tag
      FROM ${articles}
      WHERE ${articles.userId} = ${userId}
    ) AS t
    GROUP BY tag
    ORDER BY count DESC, tag ASC
  `);

  return Array.from(rows).map((r) => ({ tag: r.tag, count: Number(r.count) }));
}

// Serialize membership changes so two devices adding different tags cannot lose an edit.
export async function setArticleTag(
  db: Database,
  userId: string,
  articleId: string,
  tag: string,
  enabled: boolean,
) {
  return db.transaction(async (tx) => {
    const where = and(eq(articles.userId, userId), eq(articles.id, articleId));
    const [row] = await tx
      .select({ tags: articles.tags })
      .from(articles)
      .where(where)
      .for("update");
    if (!row) return null;
    const tags = row.tags ?? [];
    if (tags.includes(tag) === enabled)
      return { articleId, tags, changed: false };
    if (enabled && tags.length >= 20) return "full" as const;
    const next = enabled ? [...tags, tag] : tags.filter((t) => t !== tag);
    await tx.update(articles).set({ tags: next }).where(where);
    return { articleId, tags: next, changed: true };
  });
}
