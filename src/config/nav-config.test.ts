import { expect, it } from "vitest";
import { getMainNavItems, getNavGroups, mainNavItems } from "./nav-config";

it("names the library destinations in reading order", () => {
  expect(mainNavItems.slice(0, 4).map((item) => item.title)).toEqual([
    "Queue",
    "Favorites",
    "Archive",
    "Search",
  ]);
  expect(mainNavItems[0]?.description).toBe("Your reading order");
  expect(mainNavItems[2]?.description).toBe(
    "Out of the pile, still in your library",
  );
});

it("keeps the Para nav item when PARA is enabled or unspecified", () => {
  expect(getMainNavItems()).toEqual(mainNavItems);
  expect(
    getMainNavItems({ paraEnabled: true }).map((item) => item.url),
  ).toEqual(["/", "/favorites", "/archived", "/search", "/para"]);
});

it("hides the Para nav item when PARA is disabled", () => {
  expect(
    getMainNavItems({ paraEnabled: false }).map((item) => item.url),
  ).toEqual(["/", "/favorites", "/archived", "/search"]);
  expect(
    getNavGroups({ paraEnabled: false })[0]?.items.map((item) => item.url),
  ).toEqual(["/", "/favorites", "/archived", "/search"]);
});
