import { expect, it } from "vitest";
import { getMainNavItems, getNavGroups, mainNavItems } from "./nav-config";

const libraryPaths = ["/", "/favorites", "/archived", "/search", "/xteink"];

it("lists Queue, Favorites, Archive, and Search in reading workflow order", () => {
  expect(mainNavItems.slice(0, 4).map((item) => item.title)).toEqual([
    "Queue",
    "Favorites",
    "Archive",
    "Search",
  ]);
});

it("keeps the Para nav item when PARA is enabled or unspecified", () => {
  expect(getMainNavItems().map((item) => item.url)).toEqual([
    ...libraryPaths,
    "/para",
  ]);
  expect(
    getMainNavItems({ paraEnabled: true }).map((item) => item.url),
  ).toEqual([...libraryPaths, "/para"]);
});

it("hides the Para nav item when PARA is disabled", () => {
  expect(
    getMainNavItems({ paraEnabled: false }).map((item) => item.url),
  ).toEqual(libraryPaths);
  expect(
    getNavGroups({ paraEnabled: false })[0]?.items.map((item) => item.url),
  ).toEqual(libraryPaths);
});
