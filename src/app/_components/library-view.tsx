"use client";
import { moveInQueue } from "~/lib/reading-queue";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { buildArticlePath } from "~/lib/article-navigation";
import { api } from "~/trpc/react";
import { withViewTransition } from "~/lib/with-view-transition";
import { useDeleteArticle } from "../_hooks/use-delete-article";
import { ArticleList } from "./article-list";
import { Layout } from "./layout";
import { SearchBar } from "./search-bar";

const paths = {
  Queue: "/",
  Archive: "/archived",
  Favorites: "/favorites",
  Search: "/search",
};
export function LibraryView({
  place,
  initialQuery = "",
  initialTag = "",
}: {
  place: keyof typeof paths;
  initialQuery?: string;
  initialTag?: string;
}) {
  const router = useRouter();
  const utils = api.useUtils();
  const searching = place === "Search";
  const [query, setQuery] = useState(initialQuery);
  const [tag, setTag] = useState(initialTag);
  const active = api.article.getAll.useQuery(undefined, {
    enabled: place !== "Archive",
  });
  const archived = api.article.getArchived.useQuery(undefined, {
    enabled: place !== "Queue",
  });
  const notes = api.article.searchNotes.useQuery(undefined, {
    enabled: searching,
  });
  const refresh = () =>
    Promise.all([
      utils.article.getAll.invalidate(),
      utils.article.getArchived.invalidate(),
    ]);
  const archive = api.article.archive.useMutation({ onSuccess: refresh });
  const restore = api.article.unarchive.useMutation({
    onSuccess: (result, { id }) => {
      if (result.success) moveInQueue(id, "Bottom of Queue");
      return refresh();
    },
  });
  const remove = useDeleteArticle();
  const sources =
    place === "Queue"
      ? [active]
      : place === "Archive"
        ? [archived]
        : [active, archived];
  const error =
    sources.find((s) => s.error)?.error ??
    (searching ? notes.error : null) ??
    archive.error ??
    restore.error;
  let articles = sources.flatMap((s) => s.data ?? []);
  let from = paths[place];
  const tags = new Map<string, string>();
  if (place === "Favorites") articles = articles.filter((a) => a.isFavorite);
  if (searching) {
    const params = new URLSearchParams();
    if (query) params.set("q", query);
    if (tag) params.set("tag", tag);
    if (params.size) from += "?" + params.toString();
    for (const a of articles)
      for (const t of a.tags ?? [])
        if (!tags.has(t.toLowerCase())) tags.set(t.toLowerCase(), t);
    const term = query.trim().toLowerCase();
    const matches = new Set(
      notes.data
        ?.filter((n) => term && n.content.toLowerCase().includes(term))
        .map((n) => n.articleId),
    );
    articles = articles.filter(
      (a) =>
        (!tag || a.tags?.some((t) => t.toLowerCase() === tag)) &&
        (!term ||
          matches.has(a.id) ||
          [a.title, a.url, a.content, a.excerpt, ...(a.tags ?? [])].some(
            (text) => text?.toLowerCase().includes(term),
          )),
    );
  }
  return (
    <Layout pageTitle={place}>
      <div className="mx-auto w-full max-w-5xl flex-1 p-4 pb-8 sm:p-6">
        {searching && (
          <div className="mb-4 flex flex-wrap items-center gap-3">
            <div className="min-w-48 flex-1">
              <SearchBar
                autoFocus
                value={query}
                onChange={setQuery}
                placeholder="Search all articles, notes and tags"
              />
            </div>
            <select
              aria-label="Filter by tag"
              className="border-rule bg-surface max-w-full rounded-full border px-3 py-2 text-sm"
              value={tag}
              onChange={(e) => setTag(e.target.value)}
            >
              <option value="">All tags</option>
              {Array.from(tags)
                .sort((a, b) => a[0].localeCompare(b[0]))
                .map(([key, label]) => (
                  <option key={key} value={key}>
                    {label}
                  </option>
                ))}
            </select>
          </div>
        )}
        {error && <p role="alert">{error.message}</p>}
        <ArticleList
          articles={articles}
          isLoading={
            sources.some((s) => s.isLoading) || (searching && notes.isLoading)
          }
          onArticleClick={(a) =>
            withViewTransition(() => router.push(buildArticlePath(a.id, from)))
          }
          onArchive={(id) => archive.mutate({ id })}
          onUnarchive={(id) => restore.mutate({ id })}
          onDelete={(id) => remove.mutate({ id })}
          showSearch={!searching}
          showUnreadFilter={place === "Queue"}
          isArchive={place === "Archive"}
          place={place}
        />
      </div>
    </Layout>
  );
}
