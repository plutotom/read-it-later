"use client";

import Link from "next/link";
import { BookOpen, Minus, Library } from "lucide-react";
import { LibraryNav } from "~/app/_components/navigation/LibraryNav";
import { Layout } from "~/app/_components/layout";
import { XteinkSetup } from "~/app/_components/xteink-setup";
import { useXteink } from "~/app/_hooks/use-xteink";
import { Button } from "~/components/ui/button";
import { buildArticlePath } from "~/lib/article-navigation";
import { api } from "~/trpc/react";

export default function XteinkPage() {
  const list = api.article.xteink.useQuery();
  const membership = useXteink();
  const items = list.data?.items ?? [];
  const minutes = items.reduce((sum, item) => sum + (item.minutes ?? 0), 0);
  return (
    <Layout pageTitle="Xteink">
      <div className="mx-auto max-w-3xl px-4 pt-4 pb-28 sm:px-6 sm:pt-6">
        <LibraryNav />
        <header className="border-rule mt-6 flex flex-wrap items-center justify-between gap-4 border-b pb-6 md:mt-3">
          <div>
            <h2 className="font-[family-name:var(--font-app-display)] text-3xl font-semibold tracking-tight">
              Xteink reading list
            </h2>
            {list.data && (
              <p className="text-muted-foreground mt-1 text-sm tabular-nums">
                {items.length} {items.length === 1 ? "article" : "articles"}
                {minutes > 0 && " · " + minutes + " min"}
              </p>
            )}
          </div>
          <XteinkSetup />
        </header>
        {list.isError ? (
          <div role="alert" className="py-6">
            Couldn’t load your reading list.{" "}
            <Button variant="outline" onClick={() => void list.refetch()}>
              Try again
            </Button>
          </div>
        ) : list.isLoading ? (
          <p role="status" className="py-6">
            Loading articles…
          </p>
        ) : !items.length ? (
          <section className="mx-auto flex max-w-sm flex-col items-center gap-3 py-14 text-center">
            <BookOpen
              aria-hidden
              className="text-accent mb-2 size-10"
              strokeWidth={1.4}
            />
            <h3 className="text-xl font-semibold tracking-tight">
              Your Xteink list is empty
            </h3>
            <p className="text-muted-foreground text-sm leading-relaxed">
              Open an article’s menu in your library and choose{" "}
              <strong className="text-foreground">Add to Xteink</strong>. Then
              open Paper Drive on your reader to download it over Wi-Fi.
            </p>
            <Button asChild variant="outline" className="mt-2">
              <Link href="/">
                <Library />
                Browse Queue
              </Link>
            </Button>
          </section>
        ) : (
          <>
            <div className="bg-surface border-rule text-foreground-soft my-5 space-y-2 rounded-xl border p-4 text-sm leading-relaxed">
              <p>
                On your reader, open Paper Drive over Wi-Fi and choose an
                article to download. Removing it here keeps your library and
                downloaded copies intact.
              </p>
              <p>
                {list.data?.problem ??
                  "You can also download the collection as one text-only EPUB with a chapter per article. PDFs use extracted text."}
              </p>
            </div>
            <ol className="divide-rule divide-y">
              {items.map((item, index) => (
                <li
                  key={item.id}
                  className="group flex items-center gap-3 py-4"
                >
                  <span
                    aria-hidden
                    className="text-muted-foreground min-w-6 font-mono text-xs"
                  >
                    {String(index + 1).padStart(2, "0")}
                  </span>
                  <div className="min-w-0 flex-1">
                    <Link
                      className="font-medium break-words underline-offset-4 hover:underline focus-visible:underline"
                      href={buildArticlePath(item.id, "/xteink")}
                    >
                      {item.title || "Untitled article"}
                    </Link>
                    {item.missing ? (
                      <p className="text-destructive mt-1 text-sm">
                        No readable text. Re-extract the article or remove it
                        from this list.
                      </p>
                    ) : (
                      !!item.minutes && (
                        <p className="text-muted-foreground mt-1 text-xs">
                          {item.minutes} min
                        </p>
                      )
                    )}
                  </div>
                  <Button
                    variant="ghost"
                    className="size-10 shrink-0 rounded-full sm:w-auto"
                    disabled={membership.isPending}
                    aria-label={`Remove ${item.title} from Xteink`}
                    onClick={() =>
                      membership.mutate({ articleId: item.id, queued: false })
                    }
                  >
                    <Minus />
                    <span className="hidden sm:inline">Remove</span>
                  </Button>
                </li>
              ))}
            </ol>
          </>
        )}
      </div>
    </Layout>
  );
}
