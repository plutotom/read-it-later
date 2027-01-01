"use client";
import { usePathname } from "next/navigation";
import Link from "next/link";
import {
  useState,
  useContext,
  useEffect,
  useRef,
  useMemo,
  type ReactNode,
} from "react";
import {
  Archive,
  Undo2,
  ArrowUpDown,
  BookOpen,
  Check,
  ChevronDown,
  ChevronUp,
  CircleHelp,
  NotebookPen,
  PanelLeft,
  Plus,
  Settings,
  Star,
  BookMarked,
  X,
} from "lucide-react";
import {
  GeneralContext,
  GeneralProvider,
} from "../(protected)/contexts/general-context";
import { getMainNavItems } from "~/config/nav-config";
import { useParaEnabled } from "~/hooks/use-para-enabled";
import { buildArticlePath } from "~/lib/article-navigation";
import { getDomainFromUrl } from "~/lib/article-url";
import { orderLibrary, sortNames, type RoomSort } from "~/lib/reading-room";
import { useMutationState } from "@tanstack/react-query";
import { getMutationKey } from "@trpc/react-query";
import { api } from "~/trpc/react";
import type { Article } from "~/types/article";

import { useLibraryActions } from "../_hooks/use-library-actions";
import { useSetArticleRead } from "../_hooks/use-set-article-read";
import { useDeleteArticle } from "../_hooks/use-delete-article";
import { ArticleActionsMenu } from "./article-actions-menu";
import { ArticleReader } from "./article-reader";
import { AddArticleFormCard } from "./AddArticleFormCard";
import { Capture } from "./capture";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "~/components/ui/dropdown-menu";
import { Dialog, DialogContent, DialogTitle } from "~/components/ui/dialog";
import "./reading-room.css";

interface Props {
  title: "Queue" | "Favorites" | "Archive" | "Search";
  articles?: Article[];
  isLoading?: boolean;
  error?: { message: string } | null;
  returnTo?: string;
  children?: ReactNode;
}
export function LibraryView(props: Props) {
  return (
    <GeneralProvider>
      <Room {...props} />
    </GeneralProvider>
  );
}
function Room({
  title,
  articles,
  isLoading,
  error,
  returnTo,
  children,
}: Props) {
  const path = usePathname();
  const { paraEnabled } = useParaEnabled();
  const { isAddFormOpen, setIsAddFormOpen, metadataEditArticle } =
    useContext(GeneralContext);
  const [sort, setSort] = useState<RoomSort>("Queue order");
  const [unread, setUnread] = useState(false);
  const [selected, setSelected] = useState<string>();
  const [focus, setFocus] = useState(false);
  const [book, setBook] = useState(false);
  const [help, setHelp] = useState(false);
  const [desktop, setDesktop] = useState(false);
  const actions = useLibraryActions();
  const remove = useDeleteArticle();
  const read = useSetArticleRead();
  const activeLink = useRef<HTMLAnchorElement>(null);
  const [deviceOnly, setDeviceOnly] = useState(false);
  // Keep pending edits visible across the reader, menu and list. Failed
  // mutations drop out automatically, revealing the unchanged query data.
  const moves = useMutationState({
    filters: {
      mutationKey: getMutationKey(api.article.changeQueue),
      status: "pending",
    },
    select: (m) => m.state.variables as { id: string; action: string },
  });
  const edits = useMutationState({
    filters: {
      mutationKey: getMutationKey(api.article.organize),
      status: "pending",
    },
    select: (m) =>
      m.state.variables as { id: string; patch: { isFavorite?: boolean } },
  });
  const rows = useMemo(() => {
    const pendingMoves = new Map(moves.map((m) => [m.id, m.action]));
    const pendingFavorites = new Map(
      edits
        .filter((m) => m.patch.isFavorite !== undefined)
        .map((m) => [m.id, m.patch.isFavorite]),
    );
    return orderLibrary(
      (articles ?? [])
        .map((a) => {
          const move = pendingMoves.get(a.id);
          const favorite = pendingFavorites.get(a.id);
          if (!move && favorite === undefined) return a;
          return {
            ...a,
            isFavorite: favorite ?? a.isFavorite,
            isArchived:
              move === "archive"
                ? true
                : move === "restore"
                  ? false
                  : a.isArchived,
          };
        })
        .filter(
          (a) =>
            (title !== "Queue" || !a.isArchived) &&
            (title !== "Archive" || a.isArchived) &&
            (title !== "Favorites" || a.isFavorite) &&
            (!unread || !a.isRead) &&
            (!deviceOnly || a.tags?.includes("xteink")),
        ),
      sort,
    );
  }, [articles, sort, unread, deviceOnly, title, moves, edits]);
  const index = Math.max(
    0,
    rows.findIndex((a) => a.id === selected),
  );
  const current = rows[index];
  const articleId = current?.id ?? "";
  const notes = api.annotation.getNotesByArticleId.useQuery(
    { articleId },
    { enabled: desktop && !!articleId && book },
  );
  const highlights = api.annotation.getHighlightsByArticleId.useQuery(
    { articleId },
    { enabled: desktop && !!articleId && book },
  );
  const [drafts, setDrafts] = useState<Record<string, string>>({});
  const utils = api.useUtils();
  const note = api.annotation.createNote.useMutation({
    onSuccess: async (_, input) => {
      setDrafts((d) => ({ ...d, [input.articleId]: "" }));
      await utils.annotation.getNotesByArticleId.invalidate({
        articleId: input.articleId,
      });
    },
  });
  useEffect(() => {
    const media = window.matchMedia("(min-width: 800px)");
    const update = () => setDesktop(media.matches);
    update();
    media.addEventListener("change", update);
    return () => media.removeEventListener("change", update);
  }, []);
  useEffect(() => {
    if (articleId) setSelected(articleId);
  }, [articleId]);
  useEffect(() => {
    if (desktop && articleId)
      activeLink.current?.scrollIntoView({ block: "nearest" });
  }, [desktop, articleId, sort, focus, book]);
  function choose(a?: Article) {
    if (!a) return;
    setSelected(a.id);
    if (!unread && !a.isRead) read.setRead(a.id, true);
  }
  function archive(a: Article) {
    if (a === current && title !== "Search" && title !== "Favorites")
      setSelected((rows[index + 1] ?? rows[index - 1])?.id);
    actions.changeQueue({
      id: a.id,
      action: a.isArchived ? "restore" : "archive",
    });
  }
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
      if (!desktop || !current) return;
      switch (e.key) {
        case "j":
          choose(rows[index + 1]);
          break;
        case "k":
          choose(rows[index - 1]);
          break;
        case "l":
          setFocus((v) => !v);
          break;
        case "n":
          setBook((v) => !v);
          break;
        case "Escape":
          setBook(false);
          setFocus(false);
          break;
        case "f":
          if (!e.repeat) actions.setFavorite(current.id, !current.isFavorite);
          break;
        case "a":
          if (!e.repeat && !actions.isPending) archive(current);
          break;
      }
    }
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  });
  const showBook = book && desktop && !!current;
  const controls = (
    <>
      <button
        title="Toggle list (L)"
        aria-label="Toggle list"
        onClick={() => {
          setBook(false);
          setFocus(!focus && !book);
        }}
      >
        <PanelLeft />
      </button>
      <button
        title="Previous (K)"
        aria-label="Previous"
        disabled={!index}
        onClick={() => choose(rows[index - 1])}
      >
        <ChevronUp />
      </button>
      <button
        title="Next (J)"
        aria-label="Next"
        disabled={index >= rows.length - 1}
        onClick={() => choose(rows[index + 1])}
      >
        <ChevronDown />
      </button>
      <div className="flex-1" />
      <button
        title="Notebook (N)"
        aria-label="Notebook"
        aria-pressed={book}
        onClick={() => setBook(!book)}
      >
        <NotebookPen />
      </button>
    </>
  );
  return (
    <div className="room" data-focus={!!current && focus} data-book={showBook}>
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
              aria-current={path === url ? "page" : undefined}
              href={url}
            >
              {Icon && <Icon />}
            </Link>
          ),
        )}
        {title === "Queue" && (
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
        >
          <Settings />
        </Link>
      </nav>
      <section className="shelf" aria-label={title}>
        <div className="shelf-head">
          <h1>{deviceOnly ? "Xteink" : title}</h1>
          <small>{rows.length}</small>
          <div className="flex-1" />
          <DropdownMenu>
            <DropdownMenuTrigger className="sort-button">
              <ArrowUpDown /> Sort
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end">
              {sortNames.map((name) => (
                <DropdownMenuItem key={name} onSelect={() => setSort(name)}>
                  {name === "Queue order" && title !== "Queue"
                    ? "Default order"
                    : name}
                  {name === sort && <Check className="ml-auto size-4" />}
                </DropdownMenuItem>
              ))}
              {title === "Queue" && (
                <DropdownMenuItem
                  className="border-t"
                  onSelect={() => setUnread(!unread)}
                >
                  Unread only {unread && <Check className="ml-auto size-4" />}
                </DropdownMenuItem>
              )}
            </DropdownMenuContent>
          </DropdownMenu>
        </div>
        {unread && (
          <button onClick={() => setUnread(false)} className="p-2 text-xs">
            Unread only ×
          </button>
        )}
        {children && <div className="p-3">{children}</div>}
        <div className="room-list">
          {error ? (
            <p role="alert">{error.message}</p>
          ) : isLoading ? (
            <p>Loading…</p>
          ) : !rows.length ? (
            <p>
              {title === "Search"
                ? "No matches."
                : unread
                  ? "No unread articles."
                  : "No articles here yet."}
            </p>
          ) : (
            rows.map((a, i) => {
              const source = a.url.startsWith("text:")
                ? "Pasted text"
                : getDomainFromUrl(a.url);
              return (
                <div
                  className="room-row group"
                  key={a.id}
                  data-active={desktop && i === index}
                >
                  <a
                    href={buildArticlePath(a.id, returnTo ?? path)}
                    ref={i === index ? activeLink : null}
                    aria-current={desktop && i === index ? true : undefined}
                    onClick={(e) => {
                      if (
                        desktop &&
                        !e.metaKey &&
                        !e.ctrlKey &&
                        !e.shiftKey &&
                        !e.altKey
                      ) {
                        e.preventDefault();
                        choose(a);
                      }
                    }}
                  >
                    <span className="room-source">
                      <b>{source.slice(0, 1).toUpperCase()}</b>
                      <span className="truncate">{source}</span>
                      {a.isArchived && (
                        <span className="archived-label">Archived</span>
                      )}
                    </span>
                    <strong>{a.title}</strong>
                    <small>
                      {a.readingTime ? a.readingTime + " min · " : ""}
                      {a.createdAt.toLocaleDateString(undefined, {
                        month: "short",
                        day: "numeric",
                      })}
                      {a.isFavorite && <Star fill="currentColor" />}
                      {a.isRead && <Check />}
                    </small>
                  </a>
                  <div className="room-actions">
                    <button
                      aria-label="Favorite"
                      aria-pressed={a.isFavorite}
                      onClick={() => actions.setFavorite(a.id, !a.isFavorite)}
                    >
                      <Star />
                    </button>
                    <button
                      className="queue-action"
                      title={
                        a.isArchived ? "Return to Queue" : "Archive article"
                      }
                      onClick={() => archive(a)}
                    >
                      {a.isArchived ? <Undo2 /> : <Archive />}
                      {a.isArchived ? "To Queue" : "Archive"}
                    </button>
                    <ArticleActionsMenu
                      article={a}
                      alwaysVisible
                      libraryActions={actions}
                      onDelete={() => remove.mutate({ id: a.id })}
                    />
                  </div>
                </div>
              );
            })
          )}
        </div>
      </section>
      {desktop && (
        <main className="reading-pane">
          {current ? (
            <ArticleReader
              key={current.id}
              article={current}
              roomControls={controls}
              returnTo={returnTo ?? path}
            />
          ) : (
            <BookOpen className="m-auto size-16 opacity-15" />
          )}
        </main>
      )}
      {showBook && (
        <section className="room-notes">
          <div className="shelf-head">
            <h2>Notebook</h2>
            <div className="flex-1" />
            <button aria-label="Close notebook" onClick={() => setBook(false)}>
              <X />
            </button>
          </div>
          <div className="space-y-4 p-4">
            <textarea
              className="w-full rounded-lg border p-3"
              placeholder="Write a note…"
              aria-label="Note"
              disabled={note.isPending}
              value={drafts[articleId] ?? ""}
              onChange={(e) =>
                setDrafts({ ...drafts, [articleId]: e.target.value })
              }
            />
            <button
              className="room-primary"
              disabled={!drafts[articleId]?.trim() || note.isPending}
              onClick={() =>
                note.mutate({ articleId, content: drafts[articleId]!.trim() })
              }
            >
              Add note
            </button>
            {note.error && <p role="alert">{note.error.message}</p>}
            {notes.data?.map((n) => (
              <p key={n.id} className="border-t pt-3 whitespace-pre-wrap">
                {n.content}
              </p>
            ))}
            <h3>Highlights</h3>
            {highlights.data?.map((h) => (
              <blockquote
                key={h.id}
                className="border-l-2 border-amber-400 pl-3 font-serif"
              >
                {h.text}
              </blockquote>
            ))}
            {!highlights.data?.length && (
              <p>Select text in the article to highlight it.</p>
            )}
          </div>
        </section>
      )}
      <Dialog open={help} onOpenChange={setHelp}>
        <DialogContent>
          <DialogTitle>Keyboard shortcuts</DialogTitle>
          <p>S · Save for later</p>
          {desktop && (
            <>
              <p>J / K · Next / previous</p>
              <p>L · Toggle list</p>
              <p>N · Notebook</p>
              <p>F · Favorite</p>
              <p>A · Archive or restore</p>
            </>
          )}
        </DialogContent>
      </Dialog>
      <Capture />
      <AddArticleFormCard metadataOnly />
    </div>
  );
}
