import { pdfDocumentOptions, pdfWorkerSrc } from "./pdf-document-options";

export async function importReading(file: File) {
  if (file.size > 20 * 1024 * 1024)
    throw new Error("Choose a file smaller than 20 MB.");
  if (/\.(txt|md|markdown)$/i.test(file.name)) return file.text();
  if (/\.pdf$/i.test(file.name)) {
    const { pdfjs } = await import("react-pdf");
    pdfjs.GlobalWorkerOptions.workerSrc = pdfWorkerSrc;
    const doc = await pdfjs.getDocument({
      ...pdfDocumentOptions,
      data: await file.arrayBuffer(),
    }).promise;
    try {
      const pages: string[] = [];
      for (let i = 1; i <= doc.numPages; i++) {
        const page = await doc.getPage(i);
        const text = await page.getTextContent();
        pages.push(
          text.items.map((item) => ("str" in item ? item.str : "")).join(" "),
        );
        page.cleanup();
      }
      return pages.join("\n\n");
    } finally {
      await doc.destroy();
    }
  }
  if (!/\.epub$/i.test(file.name))
    throw new Error("Choose a TXT, Markdown, EPUB or PDF file.");
  const { unzipSync, strFromU8 } = await import("fflate");
  let total = 0;
  const files = unzipSync(new Uint8Array(await file.arrayBuffer()), {
    filter: (entry) => {
      if (!/\.(xml|opf|x?html?)$/i.test(entry.name)) return false;
      total += entry.originalSize;
      if (total > 16 * 1024 * 1024)
        throw new Error("This EPUB is too large to import.");
      return true;
    },
  });
  function xml(path: string) {
    const bytes = files[path];
    if (!bytes) throw new Error("Missing EPUB chapter.");
    return new DOMParser().parseFromString(strFromU8(bytes), "application/xml");
  }
  const root = xml("META-INF/container.xml")
    .querySelector("rootfile")
    ?.getAttribute("full-path");
  if (!root) throw new Error("Could not find the EPUB contents.");
  const book = xml(root);
  return Array.from(book.querySelectorAll("spine itemref"))
    .map((ref) => {
      const path = book
        .getElementById(ref.getAttribute("idref") ?? "")
        ?.getAttribute("href");
      if (!path) return "";
      const chapter = xml(
        decodeURIComponent(
          new URL(path, "https://local.invalid/" + root).pathname.slice(1),
        ),
      );
      chapter
        .querySelectorAll("script,style,iframe,svg")
        .forEach((e) => e.remove());
      return Array.from(chapter.querySelectorAll("h1,h2,h3,h4,p,li"))
        .map((e) => e.textContent)
        .join("\n\n");
    })
    .join("\n\n");
}
