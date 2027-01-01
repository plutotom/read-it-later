/**
 * Article Reader Header Component
 * Matter-inspired header with compact reading controls
 */

"use client";

import { getDomainFromUrl } from "~/lib/article-url";
import { type MouseEvent } from "react";
import Link from "next/link";
import { type Article } from "~/types/article";
import { ReadingSettings } from "./reading-settings";
import { Button } from "~/components/ui/button";
import {
  Settings,
  Globe,
  Star,
  ArrowLeft,
  List,
  Archive,
  Undo2,
} from "lucide-react";
import { type ArticleViewMode } from "~/lib/article-web-view";
import { useRouter } from "next/navigation";
import { getReturnToLabel, sanitizeReturnTo } from "~/lib/article-navigation";
import { withViewTransition } from "~/lib/with-view-transition";
import { ParaToggle } from "./para-toggle";
import { useParaEnabled } from "~/hooks/use-para-enabled";
import { useLibraryActions } from "../_hooks/use-library-actions";
import { ArticleActionsMenu } from "./article-actions-menu";
import { useDeleteArticle } from "../_hooks/use-delete-article";
import { cn } from "~/lib/utils";
import {
  hasExtractedText,
  isPdfArticle,
  DOCUMENT_UNSUPPORTED_PARA_MESSAGE,
} from "~/lib/article-content-kind";

interface ArticleReaderHeaderProps {
  roomControls?: React.ReactNode;
  article: Article;
  showSettings: boolean;
  onToggleSettings: () => void;
  fontSize: number;
  onFontSizeChange: (size: number) => void;
  hasToc?: boolean;
  isTocOpen?: boolean;
  onOpenToc?: () => void;
  returnTo?: string;
  viewMode?: ArticleViewMode;
  onViewModeChange?: (mode: ArticleViewMode) => void;
}

export function ArticleReaderHeader({
  article,
  roomControls,
  showSettings,
  onToggleSettings,
  fontSize,
  onFontSizeChange,
  hasToc = false,
  isTocOpen = false,
  onOpenToc,
  returnTo: returnToProp,
  viewMode = "reader",
  onViewModeChange,
}: ArticleReaderHeaderProps) {
  const returnTo = sanitizeReturnTo(returnToProp ?? null);
  const { paraEnabled } = useParaEnabled();
  const router = useRouter();
  const libraryActions = useLibraryActions();
  const { mutate: deleteArticle } = useDeleteArticle({
    // Navigate the instant the article is removed from the cache, rather than
    // waiting for the server round-trip to finish.
    onOptimisticDelete: () => {
      if (roomControls) return;
      withViewTransition(() => {
        router.push(returnTo);
      });
    },
  });

  const handleBackClick = (e: MouseEvent<HTMLAnchorElement>) => {
    if (e.metaKey || e.ctrlKey || e.shiftKey) return;

    e.preventDefault();
    withViewTransition(() => {
      router.push(returnTo);
    });
  };

  const domain = getDomainFromUrl(article.url);

  const isPdfWithoutText = isPdfArticle(article) && !hasExtractedText(article);

  const readingTime = isPdfWithoutText
    ? "PDF"
    : article.readingTime
      ? `${article.readingTime} min`
      : "Saved";

  return (
    <div className="bg-background/90 border-rule sticky top-0 z-20 border-b backdrop-blur-xl">
      <div className="flex items-center justify-between gap-1 px-3 py-2 sm:px-8 sm:py-3">
        {roomControls ? (
          <div className="room-tools">{roomControls}</div>
        ) : (
          <>
            <Button
              variant="ghost"
              size="sm"
              asChild
              className="text-foreground-soft hover:bg-foreground/10 hover:text-foreground h-10 shrink-0 rounded-full px-2.5 text-sm sm:h-9"
            >
              <Link
                href={returnTo}
                onClick={handleBackClick}
                aria-label={getReturnToLabel(returnTo)}
              >
                <ArrowLeft className="h-4 w-4 sm:mr-1.5" aria-hidden />
                <span className="hidden sm:inline">Close</span>
              </Link>
            </Button>
            <div className="text-muted-foreground min-w-0 flex-1 px-1 text-center text-xs sm:px-3">
              <div className="flex min-w-0 items-center justify-center gap-1.5 truncate sm:gap-2">
                <span
                  className="bg-accent text-accent-foreground inline-flex h-4 w-4 shrink-0 items-center justify-center rounded-[4px] text-[9px] font-bold"
                  aria-hidden
                >
                  {domain.charAt(0).toUpperCase()}
                </span>
                <span className="truncate">{domain}</span>
                <span aria-hidden>·</span>
                <span className="shrink-0">{readingTime}</span>
              </div>
            </div>
          </>
        )}
        <div className="flex shrink-0 items-center gap-0.5 sm:gap-1">
          {roomControls && (
            <>
              {onViewModeChange && (
                <Button
                  variant="ghost"
                  size="icon"
                  aria-label="Web view"
                  aria-pressed={viewMode === "web"}
                  onClick={() =>
                    onViewModeChange(viewMode === "web" ? "reader" : "web")
                  }
                >
                  <Globe />
                </Button>
              )}
              <Button
                variant="ghost"
                size="icon"
                aria-label="Favorite article"
                aria-pressed={article.isFavorite}
                onClick={() =>
                  libraryActions.setFavorite(article.id, !article.isFavorite)
                }
              >
                <Star fill={article.isFavorite ? "currentColor" : "none"} />
              </Button>
            </>
          )}
          {viewMode === "reader" && hasToc && !isTocOpen && onOpenToc && (
            <Button
              variant="ghost"
              size="icon"
              onClick={onOpenToc}
              className="text-foreground-soft hover:bg-foreground/10 hover:text-foreground hidden h-10 w-10 rounded-full lg:inline-flex"
              aria-label="Show table of contents"
            >
              <List className="h-4 w-4" />
            </Button>
          )}

          <Button
            variant="ghost"
            size="icon"
            onClick={onToggleSettings}
            className={cn(
              "h-10 w-10 rounded-full sm:h-8 sm:w-8",
              showSettings
                ? "bg-background-deep text-foreground"
                : "text-foreground-soft hover:bg-foreground/10 hover:text-foreground",
            )}
            aria-label="Reading settings"
            disabled={viewMode === "web"}
          >
            <Settings className="h-4 w-4" />
          </Button>

          <Button
            type="button"
            variant="ghost"
            size="icon"
            className="text-foreground-soft h-10 w-10 rounded-full sm:h-8 sm:w-8"
            title={article.isArchived ? "Return to Queue" : "Archive article"}
            aria-label={
              article.isArchived ? "Back to Queue" : "Archive article"
            }
            disabled={libraryActions.isPending}
            onClick={() =>
              libraryActions.changeQueue({
                id: article.id,
                action: article.isArchived ? "restore" : "archive",
              })
            }
          >
            {article.isArchived ? (
              <Undo2 className="h-4 w-4" />
            ) : (
              <Archive className="h-4 w-4" />
            )}
          </Button>

          <ArticleActionsMenu
            article={article}
            alwaysVisible
            showShare
            viewMode={viewMode}
            onViewModeChange={onViewModeChange}
            libraryActions={libraryActions}
            onDelete={() => deleteArticle({ id: article.id })}
            className="text-foreground-soft hover:bg-foreground/10 hover:text-foreground"
          />
        </div>
      </div>

      {viewMode === "reader" && showSettings && (
        <div className="border-rule border-t px-4 py-3 sm:px-8">
          <div className="border-rule bg-surface flex flex-col gap-3 rounded-2xl border p-3 shadow-[var(--shadow-soft)]">
            <ReadingSettings
              fontSize={fontSize}
              onFontSizeChange={onFontSizeChange}
            />

            {paraEnabled && (
              <div className="border-rule border-t pt-3">
                <ParaToggle
                  articleId={article.id}
                  articleTitle={article.title}
                  className="px-1 py-2"
                  disabled={isPdfWithoutText}
                  disabledReason={DOCUMENT_UNSUPPORTED_PARA_MESSAGE}
                />
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
