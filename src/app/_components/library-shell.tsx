"use client";
import {
  createContext,
  useContext,
  useState,
  useEffect,
  type ReactNode,
} from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { BookOpen, BookMarked, CircleHelp, Plus, Settings } from "lucide-react";
import {
  GeneralProvider,
  GeneralContext,
} from "../(protected)/contexts/general-context";
import { getMainNavItems } from "~/config/nav-config";
import { useParaEnabled } from "~/hooks/use-para-enabled";
import { Dialog, DialogContent, DialogTitle } from "~/components/ui/dialog";
import { Capture } from "./capture";
import "./reading-room.css";

export const DeviceFilter = createContext(false);

export function LibraryShell({ children }: { children: ReactNode }) {
  const path = usePathname();
  if (
    !["/", "/archived", "/favorites", "/search", "/preferences"].includes(path)
  )
    return children;
  return (
    <GeneralProvider>
      <Shell path={path}>{children}</Shell>
    </GeneralProvider>
  );
}

function Shell({ children, path }: { children: ReactNode; path: string }) {
  const { paraEnabled } = useParaEnabled();
  const { isAddFormOpen, setIsAddFormOpen, metadataEditArticle } =
    useContext(GeneralContext);
  const [help, setHelp] = useState(false);
  const [deviceOnly, setDeviceOnly] = useState(false);
  useEffect(() => {
    if (path !== "/") setDeviceOnly(false);
  }, [path]);
  useEffect(() => {
    function key(e: KeyboardEvent) {
      if (
        e.defaultPrevented ||
        e.isComposing ||
        e.metaKey ||
        e.ctrlKey ||
        e.altKey ||
        isAddFormOpen ||
        metadataEditArticle ||
        help ||
        document.querySelector(
          '[role="menu"],[role="dialog"]:not([aria-modal="false"])',
        ) ||
        (e.target instanceof Element &&
          e.target.closest("input,textarea,select,[contenteditable=true]"))
      )
        return;
      if (e.key === "s") {
        e.preventDefault();
        setIsAddFormOpen(true);
      }
      if (e.key === "?") setHelp(true);
    }
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [help, isAddFormOpen, metadataEditArticle, setIsAddFormOpen]);
  return (
    <div className="room">
      <nav className="rail" aria-label="Library">
        <Link className="room-logo" href="/" aria-label="Paper Drive">
          <BookOpen />
        </Link>
        <button
          title="Save for later (S)"
          aria-label="Save for later"
          onClick={() => setIsAddFormOpen(true)}
        >
          <Plus />
        </button>
        {getMainNavItems({ paraEnabled }).map(
          ({ title: name, url, icon: Icon }) => (
            <Link
              key={url}
              title={name}
              aria-label={name}
              aria-current={path === url && !deviceOnly ? "page" : undefined}
              href={url}
            >
              {Icon && <Icon />}
            </Link>
          ),
        )}
        {path === "/" && (
          <button
            title="Filter Queue by Xteink"
            aria-label="Filter Queue by Xteink"
            aria-pressed={deviceOnly}
            onClick={() => setDeviceOnly(!deviceOnly)}
          >
            <BookMarked />
          </button>
        )}
        <div className="flex-1" />
        <button
          aria-label="Keyboard shortcuts"
          title="Keyboard shortcuts"
          onClick={() => setHelp(true)}
        >
          <CircleHelp />
        </button>
        <Link
          title="Profile & settings"
          aria-label="Profile & settings"
          href="/preferences"
          aria-current={path === "/preferences" ? "page" : undefined}
        >
          <Settings />
        </Link>
      </nav>
      <DeviceFilter.Provider value={path === "/" && deviceOnly}>
        {children}
      </DeviceFilter.Provider>
      <Dialog open={help} onOpenChange={setHelp}>
        <DialogContent>
          <DialogTitle>Keyboard shortcuts</DialogTitle>
          <p>S · Save for later</p>
          {path !== "/preferences" && (
            <div className="hidden space-y-3 min-[800px]:block">
              <p>J / K · Next / previous</p>
              <p>L · Toggle list</p>
              <p>N · Notebook</p>
              <p>F · Favorite</p>
              <p>A · Archive or restore</p>
            </div>
          )}
        </DialogContent>
      </Dialog>
      <Capture />
    </div>
  );
}
