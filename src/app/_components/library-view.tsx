"use client";

import { usePathname, useRouter } from "next/navigation";
import type { ReactNode } from "react";

import { getMainNavItems } from "~/config/nav-config";
import { buildArticlePath } from "~/lib/article-navigation";
import { withViewTransition } from "~/lib/with-view-transition";
import type { Article } from "~/types/article";
import { useDeleteArticle } from "../_hooks/use-delete-article";
import { useLibraryActions } from "../_hooks/use-library-actions";
import { ArticleList } from "./article-list";
import { Layout } from "./layout";
import { NavLink } from "./navigation/NavLink";

const emptyMessages = {
  Queue: ["Queue is empty", "Save an article to start your queue."],
  Favorites: ["No favorites yet", "Star an article to find it here."],
  Archive: ["Archive is empty", "Archived articles appear here."],
  Search: ["No matches", "Try a different search or tag."],
} as const;

interface LibraryViewProps {
  title: keyof typeof emptyMessages;
  articles?: Article[];
  isLoading?: boolean;
  error?: { message: string } | null;
  returnTo?: string;
  children?: ReactNode;
}

export function LibraryView({
  title,
  articles,
  isLoading,
  error,
  returnTo,
  children,
}: LibraryViewProps) {
  const pathname = usePathname();
  const router = useRouter();
  const libraryActions = useLibraryActions();
  const deleteArticle = useDeleteArticle();
  const articleHref = (article: Article) =>
    buildArticlePath(article.id, returnTo ?? pathname);

  return (
    <Layout pageTitle={title}>
      <div className="mx-auto w-full max-w-5xl space-y-4 p-4 pb-24 sm:p-6">
        <nav className="flex flex-wrap gap-1 md:hidden" aria-label="Library">
          {getMainNavItems({ paraEnabled: false }).map((item) => (
            <NavLink key={item.url} item={item} variant="desktop" />
          ))}
        </nav>
        {children}
        {error ? (
          <p className="text-destructive p-4 text-center" role="alert">
            {error.message}
          </p>
        ) : (
          <ArticleList
            articles={articles ?? []}
            isLoading={isLoading}
            onArticleClick={(article) =>
              withViewTransition(() => router.push(articleHref(article)))
            }
            articleHref={articleHref}
            onDelete={(id) => deleteArticle.mutate({ id })}
            libraryActions={libraryActions}
            emptyTitle={emptyMessages[title][0]}
            emptyDescription={emptyMessages[title][1]}
            showSearch={false}
            showUnreadFilter={title === "Queue"}
          />
        )}
      </div>
    </Layout>
  );
}
