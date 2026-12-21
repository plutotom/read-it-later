"use client";

import Link from "next/link";
import { SidebarTrigger } from "~/components/ui/sidebar";
import { Separator } from "~/components/ui/separator";
import { useSession } from "~/lib/auth-client";
import { UserMenu } from "./user-menu";
import { NavLink } from "./navigation/NavLink";
import { getMainNavItems } from "~/config/nav-config";
import { useParaEnabled } from "~/hooks/use-para-enabled";

interface DesktopNavProps {
  pageTitle: string;
}

/**
 * Desktop navigation header with modern glass design
 * Shows hamburger menu on mobile, nav links on desktop
 */
export function DesktopNav({ pageTitle }: DesktopNavProps) {
  const { data: session } = useSession();
  const { paraEnabled } = useParaEnabled();
  const navItems = getMainNavItems({ paraEnabled });

  return (
    <header className="bg-background/90 border-rule sticky top-0 z-40 border-b pt-[env(safe-area-inset-top,0px)] backdrop-blur-xl">
      <div className="flex h-14 items-center justify-between px-4 md:px-6">
        <div className="flex min-w-0 items-center gap-2">
          <div className="md:hidden">
            <SidebarTrigger className="text-muted-foreground hover:bg-foreground/10 hover:text-foreground h-10 w-10 rounded-full" />
          </div>

          <div className="flex min-w-0 items-center gap-2">
            <Link
              href="/"
              aria-label="Go to Queue"
              className="bg-accent focus-visible:ring-ring hidden h-7 w-7 items-center justify-center rounded-[8px] text-white shadow-[var(--shadow-soft)] outline-none focus-visible:ring-2 focus-visible:ring-offset-2 md:flex"
            >
              <span
                className="text-[15px] leading-none font-bold"
                style={{
                  fontFamily: "var(--font-app-display)",
                  letterSpacing: "-0.03em",
                }}
              >
                M
              </span>
            </Link>
            <h1
              className="text-foreground truncate text-lg font-medium tracking-tight"
              style={{ fontFamily: "var(--font-app-display)" }}
            >
              <span className="hidden lg:inline">Read It Later</span>
              <span className="text-foreground-soft hidden lg:inline"> / </span>
              {pageTitle}
            </h1>
          </div>
        </div>

        <nav className="hidden items-center gap-1 md:flex">
          {navItems.map((item) => (
            <NavLink key={item.title} item={item} variant="desktop" />
          ))}

          {session?.user && (
            <>
              <Separator orientation="vertical" className="bg-rule mx-2 h-5" />
              <UserMenu showName={false} />
            </>
          )}
        </nav>
      </div>
    </header>
  );
}
