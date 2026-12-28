"use client";
import { getMainNavItems } from "~/config/nav-config";
import { NavLink } from "./NavLink";

export function LibraryNav() {
  return (
    <nav
      className="grid grid-cols-5 gap-1 md:hidden [&_button]:h-14 [&_button]:flex-col [&_button]:gap-1 [&_button]:px-0 [&_button]:text-xs"
      aria-label="Library"
    >
      {getMainNavItems({ paraEnabled: false }).map((item) => (
        <NavLink key={item.url} item={item} variant="desktop" />
      ))}
    </nav>
  );
}
