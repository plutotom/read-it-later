import { describe, expect, it } from "vitest";
import { inspectDraft, orderLibrary, sortNames } from "./reading-room";

describe("library sorting", () => {
  it("restores the server's order after switching between sorts", () => {
    const rows = ["B", "A", "C"].map((title, i) => ({
      title,
      createdAt: new Date(i),
      readingTime: [4, null, 1][i] ?? null,
    }));
    for (const sort of sortNames) {
      const sorted = orderLibrary(rows, sort);
      expect(sorted).not.toBe(rows);
      expect(orderLibrary(rows, "Queue order").map((a) => a.title)).toEqual([
        "B",
        "A",
        "C",
      ]);
    }
    expect(orderLibrary(rows, "Shortest first").map((a) => a.title)).toEqual([
      "C",
      "B",
      "A",
    ]);
    expect(orderLibrary(rows, "Newest first")[0]?.title).toBe("C");
  });
});

describe("capture", () => {
  it("distinguishes a single link from prose and incomplete links", () => {
    expect(inspectDraft(" example.org/read ").url).toBe(
      "https://example.org/read",
    );
    expect(inspectDraft("https://example.org and more").url).toBeUndefined();
    expect(inspectDraft("https://").error).toBeTruthy();
    expect(inspectDraft("https://example.org/" + "a".repeat(1200)).large).toBe(
      false,
    );
  });
  it.each([
    ["a ".repeat(149), false],
    ["a ".repeat(150), true],
    ["a".repeat(1099), false],
    ["a".repeat(1100), true],
    ["a\n".repeat(7), false],
    ["a\n".repeat(8), true],
  ] as const)("checks the editor threshold for case %#", (text, large) => {
    expect(inspectDraft(text).large).toBe(large);
  });
});
