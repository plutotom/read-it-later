import { randomUUID } from "node:crypto";
import { drizzle } from "drizzle-orm/postgres-js";
import postgres from "postgres";
import { expect, it } from "vitest";
import * as schema from "~/server/db/schema";
import {
  changeArticleQueue,
  createArticleFromText,
  listArticles,
  undoArticleQueueChange,
  updateArticle,
} from "./articleService";

const databaseUrl = process.env.ARTICLE_QUEUE_TEST_DATABASE_URL;

// Run against a dedicated local database after applying the repo migrations.
it.skipIf(!databaseUrl)(
  "preserves existing order, applies new queue positions and keeps favorites and tags through archive",
  async () => {
    const connection = postgres(databaseUrl!, { max: 4 });
    const db = drizzle(connection, { schema });
    const owner = randomUUID();
    const otherOwner = randomUUID();
    const legacy = randomUUID();
    const newerLegacy = randomUUID();
    const libraryQueue = async () =>
      (
        await listArticles(db, owner, { isArchived: false, queueOrder: true })
      ).data.map((article) => article.id);

    try {
      await connection`INSERT INTO "read-it-later_user" (id, name, email)
      VALUES (${owner}, 'Queue fixture', ${owner + "@example.invalid"}),
        (${otherOwner}, 'Other fixture', ${otherOwner + "@example.invalid"})`;
      await connection`INSERT INTO "read-it-later_article"
      (id, "userId", title, url, content, "createdAt", "queuePosition")
      VALUES (${legacy}, ${owner}, 'Legacy', 'https://example.invalid/a', 'Legacy', '2024-01-01', NULL),
        (${newerLegacy}, ${owner}, 'Newer legacy', 'https://example.invalid/b', 'Legacy', '2024-02-01', NULL)`;

      const saved = await createArticleFromText(db, owner, {
        title: "Saved to bottom",
        content: "<p>A test.</p>",
      });
      const pinned = await createArticleFromText(db, owner, {
        title: "Saved to top",
        content: "<p>A test.</p>",
        destination: "top",
      });
      const archived = await createArticleFromText(db, owner, {
        title: "Reference",
        content: "<p>A test.</p>",
        destination: "archive",
      });
      const nativeId = randomUUID();
      await connection`INSERT INTO "read-it-later_article" (id, "userId", title, url, content)
      VALUES (${nativeId}, ${owner}, 'Native-style save', 'https://example.invalid/native', 'Native')`;
      expect(await libraryQueue()).toEqual([
        pinned.id,
        newerLegacy,
        legacy,
        saved.id,
        nativeId,
      ]);

      const moved = await changeArticleQueue(db, owner, legacy, "top");
      expect(await libraryQueue()).toEqual([
        legacy,
        pinned.id,
        newerLegacy,
        saved.id,
        nativeId,
      ]);
      expect(
        await changeArticleQueue(db, otherOwner, legacy, "bottom"),
      ).toBeUndefined();
      if (!moved) throw new Error("Missing queue change");
      expect(
        await undoArticleQueueChange(
          db,
          owner,
          legacy,
          moved.before,
          moved.after,
        ),
      ).toBe(true);

      await updateArticle(db, owner, legacy, {
        isFavorite: true,
        tags: ["reference"],
      });
      const archivedChange = await changeArticleQueue(
        db,
        owner,
        legacy,
        "archive",
      );
      expect(await libraryQueue()).toEqual([
        pinned.id,
        newerLegacy,
        saved.id,
        nativeId,
      ]);
      expect(
        (
          await listArticles(db, owner, {
            isFavorite: true,
            q: "reference",
            searchLibrary: true,
            tag: "reference",
          })
        ).data.map((article) => article.id),
      ).toEqual([legacy]);
      expect(
        (
          await listArticles(db, otherOwner, {
            q: "reference",
            searchLibrary: true,
          })
        ).data,
      ).toEqual([]);
      await changeArticleQueue(db, owner, legacy, "restore");
      expect(await libraryQueue()).toEqual([
        pinned.id,
        newerLegacy,
        saved.id,
        nativeId,
        legacy,
      ]);
      if (!archivedChange) throw new Error("Missing archive change");
      expect(
        await undoArticleQueueChange(
          db,
          owner,
          legacy,
          archivedChange.before,
          archivedChange.after,
        ),
      ).toBe(false);
      expect(
        (await listArticles(db, owner, { isArchived: true })).data.map(
          (article) => article.id,
        ),
      ).toEqual([archived.id]);

      // An archive after Undo must get a new position so a stale Undo
      // cannot restore the article out of the second archive.
      const firstArchive = await changeArticleQueue(
        db,
        owner,
        legacy,
        "archive",
      );
      if (!firstArchive) throw new Error("Missing queue change");
      expect(
        await undoArticleQueueChange(
          db,
          owner,
          legacy,
          firstArchive.before,
          firstArchive.after,
        ),
      ).toBe(true);
      const secondArchive = await changeArticleQueue(
        db,
        owner,
        legacy,
        "archive",
      );
      if (!secondArchive) throw new Error("Missing queue change");
      expect(
        await undoArticleQueueChange(
          db,
          owner,
          legacy,
          firstArchive.before,
          firstArchive.after,
        ),
      ).toBe(false);
      await changeArticleQueue(db, owner, legacy, "restore");

      expect(
        (await listArticles(db, owner, { q: "%", searchLibrary: true })).data,
      ).toEqual([]);

      await Promise.all([
        changeArticleQueue(db, owner, newerLegacy, "bottom"),
        changeArticleQueue(db, owner, pinned.id, "top"),
      ]);
      expect(await libraryQueue()).toEqual([
        pinned.id,
        saved.id,
        nativeId,
        legacy,
        newerLegacy,
      ]);
    } finally {
      await connection`DELETE FROM "read-it-later_article" WHERE "userId" = ${owner}`;
      await connection`DELETE FROM "read-it-later_user" WHERE id IN (${owner}, ${otherOwner})`;
      await connection.end();
    }
  },
);
