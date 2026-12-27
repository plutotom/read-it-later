import { isPdfArticle } from "~/lib/article-content-kind";
import { strToU8, zipSync, type Zippable } from "fflate";
import { JSDOM } from "jsdom";
import { createHash } from "node:crypto";

export type Chapter = {
  id: string;
  title: string;
  author: string | null;
  url: string;
  publishedAt: Date | null;
  metadata?: unknown;
  content: string;
};
export const xml = (s: string) =>
  s
    .replace(
      /[^\u0009\u000a\u000d\u0020-\ud7ff\ue000-\ufffd\u{10000}-\u{10ffff}]/gu,
      "",
    )
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
export const digestTitle = "Read It Later — All queued articles";
const declaration = '<?xml version="1.0" encoding="UTF-8"?>';
const blocks = new Set(
  "p h1 h2 h3 h4 h5 h6 li pre blockquote div section article figure figcaption tr".split(
    " ",
  ),
);
// Flatten publisher layouts into valid XHTML blocks. Never copy attributes or load resources.
function chapterBody(content: string) {
  const root = JSDOM.fragment(content);
  root
    .querySelectorAll(
      "script,style,iframe,object,form,svg,noscript,template,video,audio",
    )
    .forEach((n) => n.remove());
  let out = "",
    line = "";
  function flush(tag = "p") {
    if (line.trim()) out += "<" + tag + ">" + line + "</" + tag + ">";
    line = "";
  }
  function visit(n: Node, depth: number) {
    if (depth > 100) {
      line += xml(n.textContent ?? "");
      return;
    }
    if (n.nodeType === 3) {
      line += xml(n.textContent ?? "");
      return;
    }
    const tag = n.nodeName.toLowerCase();
    if (tag === "img") {
      line += xml((n as Element).getAttribute("alt") ?? "");
      return;
    }
    if (tag === "br") {
      line += "<br/>";
      return;
    }
    const block = blocks.has(tag);
    if (block) flush();
    if (tag === "li") line += "• ";
    const inline =
      ["strong", "b", "em", "i", "code"].includes(tag) &&
      !(n as Element).querySelector?.(
        "p,div,li,pre,section,article,blockquote,figure,figcaption,tr,h1,h2,h3,h4,h5,h6",
      );
    if (inline) line += "<" + tag + ">";
    n.childNodes.forEach((child) => visit(child, depth + 1));
    if (inline) line += "</" + tag + ">";
    if (block) flush(/^(h[1-6]|pre)$/.test(tag) ? tag : "p");
  }
  root.childNodes.forEach((n) => visit(n, 0));
  flush();
  const text = root.textContent?.trim();
  if (!text || text.startsWith("Content extraction failed for ") || !out)
    return null;
  return out;
}
function sourceCredit(raw: string) {
  const url = URL.parse(raw);
  if (!url || !["http:", "https:"].includes(url.protocol)) return "";
  return "<p>Source: " + xml(url.origin + url.pathname) + "</p>";
}

function pdfBody(content: string) {
  const text = content.trim().replace(/\r\n?/g, "\n");
  if (!text || text.startsWith("Content extraction failed for ")) return null;
  return text
    .split(/\n{2,}/)
    .map((p) => "<p>" + xml(p).replaceAll("\n", "<br/>") + "</p>")
    .join("");
}
export function makeEpub(items: Chapter[], digest: boolean) {
  const first = items[0];
  if (!first) return null;
  const title = xml(digest ? digestTitle : first.title);
  const uid = digest
    ? "urn:sha256:" +
      createHash("sha256").update(JSON.stringify(items)).digest("hex")
    : "urn:uuid:" + first.id;
  const files: Zippable = {
    mimetype: [strToU8("application/epub+zip"), { level: 0 }],
  };
  function add(name: string, data: string) {
    files[name] = strToU8(declaration + data);
  }
  add(
    "META-INF/container.xml",
    '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
  );
  files["OEBPS/styles.css"] = strToU8(
    "body{margin:0}h1{font-size:1.35em}pre{white-space:pre-wrap}p{margin:0.65em 0}",
  );
  let manifest = "",
    spine = "",
    nav = "";
  for (const [i, item] of items.entries()) {
    const body = isPdfArticle(item)
      ? pdfBody(item.content)
      : chapterBody(item.content);
    if (!body) return null;
    const id = "ch" + (i + 1),
      name = xml(item.title);
    manifest += `<item id="${id}" href="${id}.xhtml" media-type="application/xhtml+xml"/>`;
    spine += `<itemref idref="${id}"/>`;
    nav += `<navPoint id="${id}" playOrder="${i + 1}"><navLabel><text>${name}</text></navLabel><content src="${id}.xhtml"/></navPoint>`;
    const byline = [item.author, item.publishedAt?.toISOString().slice(0, 10)]
      .filter(Boolean)
      .join(" · ");
    add(
      "OEBPS/" + id + ".xhtml",
      `<html xmlns="http://www.w3.org/1999/xhtml"><head><title>${name}</title><link rel="stylesheet" type="text/css" href="styles.css"/></head><body><h1>${name}</h1><p>${xml(byline)}</p>${body}${sourceCredit(item.url)}</body></html>`,
    );
  }
  add(
    "OEBPS/content.opf",
    `<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="uid"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="uid">${uid}</dc:identifier><dc:title>${title}</dc:title><dc:creator>${xml(digest ? "Read It Later" : (first.author ?? "Unknown"))}</dc:creator><dc:language>en</dc:language></metadata><manifest><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/><item id="css" href="styles.css" media-type="text/css"/>${manifest}</manifest><spine toc="ncx">${spine}</spine></package>`,
  );
  add(
    "OEBPS/toc.ncx",
    `<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><head><meta name="dtb:uid" content="${uid}"/><meta name="dtb:depth" content="1"/><meta name="dtb:totalPageCount" content="0"/><meta name="dtb:maxPageNumber" content="0"/></head><docTitle><text>${title}</text></docTitle><navMap>${nav}</navMap></ncx>`,
  );
  return zipSync(files);
}
