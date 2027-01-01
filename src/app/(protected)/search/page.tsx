"use client";

import { Suspense, type FormEvent } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { Search, ArrowRight } from "lucide-react";

import { currentPathFrom } from "~/lib/article-navigation";
import { api } from "~/trpc/react";
import { LibraryView } from "../../_components/library-view";

function SearchContent() {
  const router = useRouter();
  const params = useSearchParams();
  const q = params.get("q")?.trim().slice(0, 200) ?? "";
  const tag = params.get("tag") ?? "";
  const { data, isLoading, error } = api.article.search.useQuery({
    q,
    tag: tag || undefined,
  });
  const { data: tags } = api.article.getTags.useQuery();

  function search(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    const next = new URLSearchParams();
    const searchTerm = fields.get("q");
    const selectedTag = fields.get("tag");
    const query = typeof searchTerm === "string" ? searchTerm.trim() : "";
    if (query) next.set("q", query);
    if (typeof selectedTag === "string" && selectedTag)
      next.set("tag", selectedTag);
    router.push(currentPathFrom("/search", next));
  }

  return (
    <LibraryView
      title="Search"
      articles={data}
      isLoading={isLoading}
      error={error}
      returnTo={currentPathFrom("/search", params)}
    >
      <form
        key={params.toString()}
        className="library-search"
        onSubmit={search}
      >
        <div className="search-box">
          <Search aria-hidden />
          <input
            type="search"
            name="q"
            aria-label="Search your library"
            placeholder="Search library"
            defaultValue={q}
            maxLength={200}
          />
          <button type="submit" aria-label="Search" title="Search">
            <ArrowRight />
          </button>
        </div>
        {(!!tags?.length || tag) && (
          <select
            name="tag"
            aria-label="Filter by tag"
            defaultValue={tag}
            onChange={(e) => e.currentTarget.form?.requestSubmit()}
          >
            <option value="">All tags</option>
            {tag && !tags?.some((item) => item.tag === tag) && (
              <option value={tag}>{tag}</option>
            )}
            {tags?.map((item) => (
              <option key={item.tag} value={item.tag}>
                {item.tag}
              </option>
            ))}
          </select>
        )}
        {(q || tag) && (
          <button
            type="button"
            className="clear-search"
            onClick={() => router.push("/search")}
          >
            Clear filters
          </button>
        )}
      </form>
    </LibraryView>
  );
}

export default function SearchPage() {
  return (
    <Suspense fallback={<p className="p-4">Loading search…</p>}>
      <SearchContent />
    </Suspense>
  );
}
