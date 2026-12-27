import { and, arrayContains, desc, eq, lt, or, sql } from "drizzle-orm";
import { z } from "zod";
import { db } from "~/server/db";
import { articles as a } from "~/server/db/schema";
import { decodeCursor, encodeCursor } from "./articleService";
import { digestTitle, makeEpub, xml } from "./epubService";
import { deviceResponse } from "~/server/lib/opdsAuth";

const queue = (user: string) =>
  and(eq(a.userId, user), arrayContains(a.tags, ["xteink"]));
// The shared cursor serializes dates at millisecond precision. Use that same
// precision for both sort and seek, with the UUID breaking ties.
const savedAt = sql<Date>`date_trunc('milliseconds', ${a.createdAt})`.mapWith(
  a.createdAt,
);
const order = [desc(savedAt), desc(a.id)];
const summaryLimit = 280;
const fields = {
  id: a.id,
  title: a.title,
  author: a.author,
  publishedAt: a.publishedAt,
};
const mime = "application/atom+xml;profile=opds-catalog;kind=acquisition";
type Entry = {
  id: string;
  title: string;
  author: string | null;
  excerpt: string | null;
  updatedAt: Date;
  publishedAt: Date | null;
};
const bytes = sql<number>`octet_length(${a.content})`.mapWith(Number);
const missing = sql<boolean>`(btrim(${a.content}) = '' or ${a.content} like 'Content extraction failed for %')`;
const maxBytes = 4000000;
const maxChapters = 100;
function digestProblem(count: number, size: number, invalid: boolean) {
  if (count > maxChapters || size > maxBytes)
    return "This collection is too large for one book. Download individually or shorten the list.";
  if (invalid)
    return "Remove articles without readable text to download the collection.";
  return null;
}
export async function readerList(user: string) {
  const items = await db
    .select({
      id: a.id,
      title: sql<string>`left(${a.title},200)`,
      minutes: a.readingTime,
      missing,
      bytes,
    })
    .from(a)
    .where(queue(user))
    .orderBy(...order);
  return {
    items: items.map(({ id, title, minutes, missing }) => ({
      id,
      title,
      minutes,
      missing,
    })),
    problem: digestProblem(
      items.length,
      items.reduce((sum, i) => sum + i.bytes, 0),
      items.some((i) => i.missing),
    ),
  };
}
export function catalog(
  rows: Entry[],
  cursor: string | null,
  next: string | null,
  includeDigest = true,
) {
  const updated = new Date(
    Math.max(0, ...rows.map((r) => r.updatedAt.getTime())),
  );
  const href = (c: string | null) =>
    "/api/opds" + (c ? "?cursor=" + encodeURIComponent(c) : "");
  const entries =
    !includeDigest || cursor || !rows.length
      ? rows
      : [
          {
            id: "digest",
            title: digestTitle,
            author: "Read It Later",
            excerpt: "One EPUB with a chapter per queued article.",
            updatedAt: updated,
            publishedAt: null,
          },
          ...rows,
        ];
  return `<?xml version="1.0" encoding="UTF-8"?><feed xmlns="http://www.w3.org/2005/Atom"><id>urn:ril:xteink</id><title>Read It Later — Xteink</title><updated>${updated.toISOString()}</updated><link rel="self" type="${mime}" href="${href(cursor)}"/><link rel="start" type="${mime}" href="/api/opds"/>${next ? `<link rel="next" type="${mime}" href="${href(next)}"/>` : ""}${entries.map((r) => `<entry><id>urn:ril:${r.id}</id><title>${xml(r.title)}</title><author><name>${xml(r.author ?? "Unknown")}</name></author><updated>${r.updatedAt.toISOString()}</updated>${r.publishedAt ? "<published>" + r.publishedAt.toISOString() + "</published>" : ""}<summary>${xml((r.excerpt ?? "").slice(0, summaryLimit))}</summary><link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="/api/opds/articles/${r.id}.epub"/></entry>`).join("")}</feed>`;
}
export async function feed(user: string, cursor: string | null) {
  const c = cursor ? decodeCursor(cursor) : null;
  if (cursor && (!c || !z.string().uuid().safeParse(c.id).success))
    return deviceResponse(400);
  const rows = await db
    .select({
      ...fields,
      createdAt: savedAt,
      updatedAt: a.updatedAt,
      excerpt: sql<string | null>`left(${a.excerpt}, ${summaryLimit})`,
    })
    .from(a)
    .where(
      and(
        queue(user),
        c
          ? or(
              lt(savedAt, c.createdAt.toISOString()),
              and(eq(savedAt, c.createdAt.toISOString()), lt(a.id, c.id)),
            )
          : undefined,
      ),
    )
    .orderBy(...order)
    .limit(26);
  const last = rows[24];
  let includeDigest = false;
  if (!cursor && rows.length) {
    const [summary] = await db
      .select({
        count: sql<number>`count(*)`.mapWith(Number),
        size: sql<number>`sum(${bytes})`.mapWith(Number),
        invalid: sql<boolean>`bool_or(${missing})`,
      })
      .from(a)
      .where(queue(user));
    includeDigest =
      !!summary && !digestProblem(summary.count, summary.size, summary.invalid);
  }
  return deviceResponse(
    200,
    catalog(
      rows.slice(0, 25),
      cursor,
      last && rows.length > 25 ? encodeCursor(last) : null,
      includeDigest,
    ),
    { "Content-Type": mime + ";charset=utf-8" },
  );
}
export async function download(user: string, file: string) {
  const digest = file === "digest.epub";
  const id = file.slice(0, -5);
  if (
    !digest &&
    (!file.endsWith(".epub") || !z.string().uuid().safeParse(id).success)
  )
    return deviceResponse(404);
  const where = and(queue(user), digest ? undefined : eq(a.id, id));
  // Bound total HTML before fetching bodies, using the same database snapshot.
  const items = await db.transaction(
    async (tx) => {
      const [size] = await tx
        .select({
          bytes: sql<number>`sum(octet_length(${a.content}))`.mapWith(Number),
          count: sql<number>`count(*)`.mapWith(Number),
        })
        .from(a)
        .where(where);
      if (size && (size.bytes > maxBytes || size.count > maxChapters))
        return null;
      return tx
        .select({
          ...fields,
          url: a.url,
          content: a.content,
          metadata: sql<unknown>`json_build_object('contentKind', ${a.metadata}->>'contentKind')`,
        })
        .from(a)
        .where(where)
        .orderBy(...order);
    },
    { isolationLevel: "repeatable read", accessMode: "read only" },
  );
  if (!items)
    return deviceResponse(
      413,
      "Queue too large. Download individual articles.",
    );
  const first = items[0];
  if (!first) return deviceResponse(404);
  const data = makeEpub(items, digest);
  if (!data)
    return deviceResponse(
      422,
      "An article has no readable content. Re-extract or remove it.",
    );
  if (data.length > maxBytes) return deviceResponse(413);
  const name = digest
    ? "read-it-later-digest"
    : first.title.replace(/[^a-z0-9]+/gi, "-").slice(0, 60) +
      "-" +
      id.slice(0, 8);
  return deviceResponse(200, new Uint8Array(data), {
    "Content-Type": "application/epub+zip",
    "Content-Length": String(data.length),
    "Content-Disposition": `attachment; filename="${name}.epub"`,
  });
}
