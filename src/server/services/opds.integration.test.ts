import { drizzle } from "drizzle-orm/postgres-js";
import postgres from "postgres";
import { it, expect, vi } from "vitest";
import { JSDOM } from "jsdom";
import { feed, readerList } from "./opdsService";

const url = process.env.OPDS_TEST_DATABASE_URL;
const mocks = vi.hoisted(() => ({ db: {} }));
vi.mock("~/server/db", () => mocks);

it.skipIf(!url)(
  "returns every UUID once across a sub-millisecond page boundary",
  async () => {
    if (
      !url ||
      !["127.0.0.1", "localhost", "[::1]"].includes(new URL(url).hostname)
    )
      throw new Error("Use isolated local Postgres");
    const client = postgres(url, { max: 1 });
    try {
      mocks.db = drizzle(client);
      await client`create temporary table "read-it-later_article" (id uuid, "userId" text, title text, "readingTime" integer, content text default 'hello', author text, excerpt text, "createdAt" timestamptz, "updatedAt" timestamptz, "publishedAt" timestamptz, tags text[])`;
      await client`insert into pg_temp."read-it-later_article" (id,"userId",title,"createdAt","updatedAt",tags) select gen_random_uuid(),'demo','Example',timestamptz '2026-01-01 00:00:00+00' + i * interval '1 microsecond',now(),array['xteink'] from generate_series(1,27) i`;
      const page = async (cursor: string | null) =>
        new JSDOM(await (await feed("demo", cursor)).text(), {
          contentType: "application/xml",
        }).window.document;
      const first = await page(null);
      const next = first
        .querySelector('link[rel="next"]')!
        .getAttribute("href")!;
      const second = await page(
        new URL(next, "https://example.org").searchParams.get("cursor"),
      );
      const ids = [first, second].flatMap((doc) =>
        Array.from(doc.querySelectorAll("entry id"), (n) => n.textContent),
      );
      expect(ids).toHaveLength(28);
      expect(new Set(ids).size).toBe(28);
      expect(second.querySelector('link[rel="next"]')).toBeNull();
      await client`update pg_temp."read-it-later_article" set content = '' where id = (select id from pg_temp."read-it-later_article" limit 1)`;
      const list = await readerList("demo");
      expect(list.items.filter((i) => i.missing)).toHaveLength(1);
      expect(list.problem).toContain("readable text");
      expect(
        (await page(null)).querySelector('link[href*="digest.epub"]'),
      ).toBeNull();
      expect((await readerList("other")).items).toHaveLength(0);
    } finally {
      await client.end();
    }
  },
);
