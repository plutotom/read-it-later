import type { Article } from "~/types/article";
export const sortNames = [
  "Queue order",
  "Newest first",
  "Oldest first",
  "Title A–Z",
  "Shortest first",
  "Longest first",
] as const;
export type RoomSort = (typeof sortNames)[number];
export function orderLibrary<
  T extends Pick<Article, "title" | "createdAt" | "readingTime">,
>(items: T[], sort: RoomSort) {
  const rows = [...items];
  switch (sort) {
    case "Newest first":
      return rows.sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
    case "Oldest first":
      return rows.sort((a, b) => a.createdAt.getTime() - b.createdAt.getTime());
    case "Title A–Z":
      return rows.sort((a, b) => a.title.localeCompare(b.title));
    case "Shortest first":
      return rows.sort(
        (a, b) => (a.readingTime ?? Infinity) - (b.readingTime ?? Infinity),
      );
    case "Longest first":
      return rows.sort((a, b) => (b.readingTime ?? 0) - (a.readingTime ?? 0));
    default:
      return rows;
  }
}
export function inspectDraft(input: string) {
  const text = input.trim();
  const words = text.match(/\S+/g)?.length ?? 0;
  if (
    !/\s/.test(text) &&
    /^(?:https?:|www\.|[\w-]+(?:\.[\w-]+)*\.[a-z]{2,}(?:[/?#]|$))/i.test(text)
  ) {
    try {
      const url = new URL(/^https?:/i.test(text) ? text : "https://" + text);
      if (url.hostname && !url.username && !url.password)
        return { url: url.href, words, large: false };
    } catch {}
    return {
      error: "Check the web address before saving.",
      words,
      large: false,
    };
  }
  return {
    words,
    large:
      words >= 150 || input.length >= 1100 || input.split("\n").length >= 9,
  };
}
