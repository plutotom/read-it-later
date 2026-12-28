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

it.skipIf(!url)(
  "rotates only the owner's active device password and never lists secrets",
  async () => {
    if (
      !url ||
      !["127.0.0.1", "localhost", "[::1]"].includes(new URL(url).hostname)
    )
      throw new Error("Use isolated local Postgres");
    const client = postgres(url, { max: 1 });
    try {
      mocks.db = drizzle(client);
      const { changeDevice, listDevices } = await import("./xteinkDevices");
      await client`create temporary table "read-it-later_api_key" (id uuid primary key default gen_random_uuid(),"userId" text,label text,scopes text[],"keyHash" text,"keyPrefix" text,"createdAt" timestamptz default now(),"lastUsedAt" timestamptz,"revokedAt" timestamptz)`;
      const first = await changeDevice("demo", { action: "create" });
      if (!first?.password) throw new Error("Device not created");
      expect(await listDevices("demo")).toEqual([
        { id: first.id, label: "Xteink", lastUsedAt: null },
      ]);
      expect(await listDevices("other")).toEqual([]);
      expect(
        await changeDevice("other", { action: "replace", id: first.id }),
      ).toBeNull();
      const next = await changeDevice("demo", {
        action: "replace",
        id: first.id,
      });
      if (!next?.password) throw new Error("Device not replaced");
      expect(next.password !== first.password).toBe(true);
      expect(
        await changeDevice("demo", { action: "replace", id: first.id }),
      ).toBeNull();
      expect(await listDevices("demo")).toEqual([
        { id: next.id, label: "Xteink", lastUsedAt: null },
      ]);
      await changeDevice("demo", { action: "disconnect", id: next.id });
      expect(await listDevices("demo")).toEqual([]);
      const [regular] = await client<
        { id: string }[]
      >`insert into pg_temp."read-it-later_api_key" ("userId",scopes) values ('demo',array['ril:read']) returning id`;
      expect(
        await changeDevice("demo", { action: "disconnect", id: regular!.id }),
      ).toBeNull();
    } finally {
      await client.end();
    }
  },
);
