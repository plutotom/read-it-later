"use client";

import Link from "next/link";
import { Star } from "lucide-react";
import { Button } from "~/components/ui/button";
import { type LibraryActions } from "../_hooks/use-library-actions";
import { cn } from "~/lib/utils";
import { type Article } from "~/types/article";
import { ListenProgress } from "./listen-progress";
import { ArticleActionsMenu } from "./article-actions-menu";
import { ParaBadge } from "./para-badge";
import { XteinkBadge } from "./xteink-badge";
import { PdfBadge } from "./pdf-badge";
import { isPdfArticle } from "~/lib/article-content-kind";
import { useParaEnabled } from "~/hooks/use-para-enabled";

interface ArticleCardProps {
  article: Article;
  href?: string;
  libraryActions?: LibraryActions;
  onClick?: () => void;
  onPrefetch?: () => void;
  onArchive?: () => void;
  onUnarchive?: () => void;
  onDelete?: () => void;
  onMoveToFolder?: (folderId: string | null) => void;
  showActions?: boolean;
  isOnPara?: boolean;
  /** Listen progress as a fraction (0-1), undefined if no audio */
  listenProgress?: number;
}

export function ArticleCard({
  article,
  href,
  libraryActions,
  onClick,
  onPrefetch,
  onArchive,
  onUnarchive,
  onDelete,
  onMoveToFolder: _onMoveToFolder,
  showActions = true,
  isOnPara = false,
  listenProgress,
}: ArticleCardProps) {
  const formatReadingTime = (minutes: number) => {
    if (minutes < 1) return "< 1 min";
    return `${minutes} min`;
  };

  const getDomainFromUrl = (url: string) => {
    try {
      return new URL(url).hostname.replace("www.", "");
    } catch {
      return url;
    }
  };

  const { paraEnabled } = useParaEnabled();
  const domain = getDomainFromUrl(article.url);
  const initial = domain.charAt(0).toUpperCase();
  const isUnread = !article.isArchived && !article.isRead;
  const isPdf = isPdfArticle(article);
  const faviconPalette = [
    "var(--accent)",
    "oklch(0.68 0.12 150)",
    "oklch(0.7 0.09 240)",
    "oklch(0.79 0.11 80)",
    "oklch(0.63 0.1 330)",
  ];
  const faviconHue = faviconPalette[domain.length % faviconPalette.length];

  return (
    <div className="group relative">
      <div
        className={cn(
          "hover:bg-foreground/10 flex cursor-pointer items-start gap-4 px-4 py-4 transition-colors duration-200 sm:px-6 sm:py-5",
          libraryActions &&
            "items-center gap-2 px-2 py-3 sm:gap-3 sm:px-4 sm:py-4",
        )}
        onClick={onClick}
        onPointerEnter={onPrefetch}
        onFocus={onPrefetch}
      >
        <div className="mt-0.5 flex items-center gap-3">
          <span
            className="inline-flex h-4 w-4 shrink-0 items-center justify-center rounded-[4px] text-[9px] font-bold text-white"
            style={{ background: faviconHue }}
          >
            {initial}
          </span>
        </div>

        <div className="min-w-0 flex-1">
          <div
            className={
              !isUnread
                ? "text-foreground-soft line-clamp-2 text-[17px] leading-snug font-medium tracking-tight"
                : "text-foreground line-clamp-2 text-[17px] leading-snug font-semibold tracking-tight"
            }
            style={{ fontFamily: "var(--font-app-display)" }}
            data-unread={isUnread ? "true" : undefined}
          >
            {href ? (
              <Link
                href={href}
                onClick={(event) => event.stopPropagation()}
                className="break-words hover:underline focus-visible:underline"
              >
                {article.title}
              </Link>
            ) : (
              article.title
            )}
          </div>

          {!libraryActions && article.excerpt && (
            <p className="text-foreground-soft mt-1 line-clamp-2 text-sm leading-relaxed">
              {article.excerpt}
            </p>
          )}

          <div className="text-muted-foreground mt-2 flex flex-wrap items-center gap-2 text-xs">
            <span className="max-w-full truncate">{domain}</span>
            {libraryActions &&
              Array.from(new Set(article.tags))
                .filter((tag) => tag !== "xteink")
                .map((tag) => (
                  <span
                    key={tag}
                    className="bg-background-deep max-w-full rounded-full px-2 py-1 break-all"
                  >
                    {tag}
                  </span>
                ))}
            {article.readingTime && (
              <>
                <span>·</span>
                <span>{formatReadingTime(article.readingTime)}</span>
              </>
            )}
            {article.tags?.includes("xteink") && <XteinkBadge />}
            {isPdf && <PdfBadge />}
            {paraEnabled && isOnPara && <ParaBadge />}
            {listenProgress !== undefined && (
              <>
                <span>·</span>
                <ListenProgress progress={listenProgress} size={16} />
              </>
            )}
          </div>
        </div>

        <div
          className="flex shrink-0 items-start"
          onClick={(e) => e.stopPropagation()}
          onPointerDown={(e) => e.stopPropagation()}
        >
          {showActions && libraryActions && (
            <Button
              variant="ghost"
              size="icon"
              className="h-10 w-10 rounded-full sm:h-8 sm:w-8"
              aria-label={`Favorite ${article.title}`}
              aria-pressed={article.isFavorite}
              disabled={libraryActions.isPending}
              onClick={(event) => {
                event.stopPropagation();
                libraryActions.setFavorite(article.id, !article.isFavorite);
              }}
            >
              <Star
                className={cn(
                  "h-4 w-4",
                  article.isFavorite && "text-accent fill-current",
                )}
              />
            </Button>
          )}
          {showActions && (
            <ArticleActionsMenu
              article={article}
              libraryActions={libraryActions}
              isOnPara={isOnPara}
              onArchive={onArchive}
              onUnarchive={onUnarchive}
              onDelete={onDelete}
              alwaysVisible
            />
          )}
        </div>
      </div>
    </div>
  );
}
