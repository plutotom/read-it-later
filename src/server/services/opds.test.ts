import { it, expect } from "vitest";
import { JSDOM } from "jsdom";
import { unzipSync, strFromU8 } from "fflate";
import { makeEpub } from "./epubService";
import { catalog } from "./opdsService";
import { deviceToken, withDevice } from "~/server/lib/opdsAuth";
import {
  generateApiKey,
  generateDevicePassword,
  getApiKeyPrefix,
} from "~/server/lib/apiKey";
import { scopesSatisfy } from "~/server/lib/apiAuth";

const item = {
  id: "812664d1-4d2e-4192-b91a-0ed2397a1958",
  title: "One & <two>",
  author: "A & B",
  excerpt: null,
  publishedAt: null,
  updatedAt: new Date(),
  url: "https://example.org/?x=1&y=2",
  content:
    '<p onclick="bad()">Résumé <strong>text</strong></p><script>bad()</script><img alt="chart" src="evil"><ul><li>Third</li></ul>',
};
const parse = (s: string) =>
  new JSDOM(s, { contentType: "application/xml" }).window.document;
it("returns a private Basic challenge and isolates OPDS credentials", async () => {
  const key = generateApiKey();
  expect(
    deviceToken("Basic " + Buffer.from("xteink:" + key).toString("base64")),
  ).toBe(key);
  expect(deviceToken("Bearer " + key)).toBeNull();
  expect(deviceToken("Basic !!!")).toBeNull();
  const response = await withDevice(
    new Request("https://example.org"),
    async () => new Response(),
  );
  expect(response.status).toBe(401);
  expect(response.headers.get("www-authenticate")).toMatch(/^Basic/);
  expect(scopesSatisfy(["opds:read"], "ril:read")).toBe(false);
  expect(scopesSatisfy(["ril:write"], "opds:read")).toBe(false);
});
it("lists the digest once, escapes Atom text and links subsequent pages", () => {
  const doc = parse(catalog([item], null, "next"));
  expect(doc.querySelectorAll("entry")).toHaveLength(2);
  expect(doc.querySelector("entry:last-child title")?.textContent).toBe(
    item.title,
  );
  expect(doc.querySelector('link[rel="next"]')?.getAttribute("href")).toBe(
    "/api/opds?cursor=next",
  );
  expect(
    parse(catalog([item], "next", null)).querySelectorAll("entry"),
  ).toHaveLength(1);
  expect(parse(catalog([], null, null)).querySelectorAll("entry")).toHaveLength(
    0,
  );
});
it("packages clean, navigable single and digest EPUBs", () => {
  for (const items of [[item], [item, { ...item, title: "Other" }]]) {
    const data = makeEpub(items, items.length > 1)!;
    expect(data[8]).toBe(0);
    const files = unzipSync(data);
    expect(Object.keys(files)[0]).toBe("mimetype");
    expect(strFromU8(files.mimetype!)).toBe("application/epub+zip");
    for (const [name, bytes] of Object.entries(files))
      if (name !== "mimetype" && !name.endsWith(".css"))
        parse(strFromU8(bytes));
    expect(
      parse(strFromU8(files["OEBPS/toc.ncx"]!)).querySelectorAll("navPoint"),
    ).toHaveLength(items.length);
    const chapter = strFromU8(files["OEBPS/ch1.xhtml"]!);
    expect(chapter).toContain("Résumé <strong>text</strong>");
    expect(chapter).toContain("chart");
    expect(chapter).not.toMatch(/evil|bad\(\)|script|onclick/);
  }
});
it("rejects unusable chapters without quietly dropping them", () => {
  for (const content of [
    "<p></p>",
    "Content extraction failed for https://example.org",
  ])
    expect(makeEpub([item, { ...item, content }], true)).toBeNull();
});

it("omits credentials, query parameters and fragments from source credits", () => {
  const privateItem = {
    ...item,
    url: "https://login:secret@example.org/read?a=secret#private",
  };
  for (const digest of [true, false]) {
    const files = unzipSync(makeEpub([privateItem], digest)!);
    const chapter = strFromU8(files["OEBPS/ch1.xhtml"]!);
    expect(chapter).toContain("Source: https://example.org/read");
    expect(chapter).not.toMatch(/login|secret|private/);
  }
});
it("preserves literal PDF text and paragraph boundaries in a mixed digest", () => {
  const pdf = {
    ...item,
    metadata: { contentKind: "pdf" },
    content: "<tag> &amp;\r\nline two\r\n\r\nnext paragraph",
  };
  const files = unzipSync(makeEpub([item, pdf], true)!);
  const chapter = strFromU8(files["OEBPS/ch2.xhtml"]!);
  expect(chapter).toContain(
    "<p>&lt;tag&gt; &amp;amp;<br/>line two</p><p>next paragraph</p>",
  );
  expect(makeEpub([{ ...pdf, content: " " }], false)).toBeNull();
});
it("bounds summaries even when the first paragraph is enormous", () => {
  const doc = parse(
    catalog([{ ...item, excerpt: "&".repeat(100000) }], null, null),
  );
  expect(doc.querySelector("entry:last-child summary")?.textContent).toBe(
    "&".repeat(280),
  );
});

it("issues single-layout reader passwords without exposing a password prefix", () => {
  const password = generateDevicePassword();
  expect(password).toMatch(/^[a-hj-km-np-z]{16}$/);
  expect(getApiKeyPrefix(password)).toBe("device");
  const basic = (value: string) =>
    deviceToken("Basic " + Buffer.from("xteink:" + value).toString("base64"));
  expect(basic(password)).toBe(password);
  for (const invalid of [
    password.slice(1),
    password + "a",
    "i".repeat(16),
    password.toUpperCase(),
  ])
    expect(basic(invalid)).toBeNull();
  const existing = generateApiKey();
  expect(existing).toMatch(/^ril_[a-f0-9]{48}$/);
  expect(basic(existing)).toBe(existing);
  expect(getApiKeyPrefix(existing)).toBe(existing.slice(4, 12));
});
