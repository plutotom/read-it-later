"use client";

import { api } from "~/trpc/react";
import { toast } from "~/hooks/use-toast";
import { type Article } from "~/types/article";
import { useContext, useState, type FormEvent, type PointerEvent } from "react";
import { GeneralContext } from "../(protected)/contexts/general-context";
import { Button } from "~/components/ui/button";
import { ConfirmDialog } from "~/components/ui/confirm-dialog";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "~/components/ui/dropdown-menu";
import {
  MoreVertical,
  Undo2,
  ExternalLink,
  Pencil,
  Archive,
  Share2,
  Trash2,
  BookOpen,
  Globe,
  CheckCircle,
  Circle,
  ArrowUpToLine,
  ArrowDownToLine,
  Star,
  Tag,
} from "lucide-react";
import { getArticleWebUrl, type ArticleViewMode } from "~/lib/article-web-view";
import { ParaToggle } from "./para-toggle";
import { useParaEnabled } from "~/hooks/use-para-enabled";
import { useSetArticleRead } from "../_hooks/use-set-article-read";
import { ShareDialog } from "./share-dialog";
import { cn } from "~/lib/utils";
import {
  hasExtractedText,
  isPdfArticle,
  DOCUMENT_UNSUPPORTED_PARA_MESSAGE,
} from "~/lib/article-content-kind";

import { type LibraryActions } from "../_hooks/use-library-actions";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "~/components/ui/dialog";
import { Input } from "~/components/ui/input";
import { Label } from "~/components/ui/label";

interface ArticleActionsMenuProps {
  article: Article;
  isOnPara?: boolean;
  onArchive?: () => void;
  onUnarchive?: () => void;
  onDelete?: () => void;
  libraryActions?: LibraryActions;
  /** Always visible (e.g. hero card) vs show on group-hover */
  alwaysVisible?: boolean;
  /** Include Share in the menu (reader header) */
  showShare?: boolean;
  align?: "start" | "center" | "end";
  className?: string;
  viewMode?: ArticleViewMode;
  onViewModeChange?: (mode: ArticleViewMode) => void;
}

export function ArticleActionsMenu({
  article,
  isOnPara,
  onArchive,
  onUnarchive,
  onDelete,
  libraryActions,
  alwaysVisible = false,
  showShare = false,
  align = "end",
  className,
  viewMode = "reader",
  onViewModeChange,
}: ArticleActionsMenuProps) {
  const { setMetadataEditArticle } = useContext(GeneralContext);
  const { paraEnabled } = useParaEnabled();
  const { setRead, isPending: isReadPending } = useSetArticleRead();
  const utils = api.useUtils();
  const original = getArticleWebUrl(article.url);
  const queued = article.tags?.includes("xteink") ?? false;
  const device = api.article.setXteink.useMutation({
    onSuccess: async (_, input) => {
      toast({
        title: input.queued ? "Queued for Xteink" : "Removed from Xteink queue",
      });
      await utils.article.invalidate();
    },
    onError: (e) => toast({ title: e.message, variant: "destructive" }),
  });
  const [menuOpen, setMenuOpen] = useState(false);
  const [deleteConfirmOpen, setDeleteConfirmOpen] = useState(false);
  const [shareDialogOpen, setShareDialogOpen] = useState(false);

  const [tagsOpen, setTagsOpen] = useState(false);
  const [tags, setTags] = useState("");
  const [tagsError, setTagsError] = useState("");

  async function saveTags(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const values = [
      ...new Set(
        tags
          .split(",")
          .map((tag) => tag.trim())
          .filter(Boolean),
      ),
    ];
    if (values.length > 20 || values.some((tag) => tag.length > 50)) {
      setTagsError("Use up to 20 tags, with at most 50 characters each.");
      return;
    }

    try {
      await libraryActions?.setTags(article.id, values);
      setTagsOpen(false);
    } catch (error) {
      setTagsError(
        error instanceof Error ? error.message : "Could not save tags.",
      );
    }
  }

  // Radix closes the menu on pointer-up; without this, the click can fall through
  // to the article row underneath and navigate/open the article.
  const preventMenuClickThrough = (event: PointerEvent) => {
    event.preventDefault();
  };

  return (
    <>
      <DropdownMenu open={menuOpen} onOpenChange={setMenuOpen}>
        <DropdownMenuTrigger asChild>
          <Button
            variant="ghost"
            size="icon"
            className={cn(
              "text-muted-foreground hover:bg-foreground/10 hover:text-foreground h-10 w-10 rounded-full sm:h-8 sm:w-8",
              !alwaysVisible &&
                "opacity-0 transition group-hover:opacity-100 focus-visible:opacity-100",
              className,
            )}
            onClick={(e) => e.stopPropagation()}
            onPointerDown={(e) => e.stopPropagation()}
            aria-label="Article actions"
          >
            <MoreVertical className="h-4 w-4" />
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent
          align={align}
          className="article-options w-56"
          sideOffset={7}
        >
          {onViewModeChange && (
            <DropdownMenuItem
              onPointerDown={preventMenuClickThrough}
              onClick={(event) => {
                event.stopPropagation();
                onViewModeChange(viewMode === "web" ? "reader" : "web");
              }}
            >
              {viewMode === "web" ? (
                <BookOpen className="mr-2 h-4 w-4" aria-hidden />
              ) : (
                <Globe className="mr-2 h-4 w-4" aria-hidden />
              )}
              {viewMode === "web"
                ? "Switch to Reader view"
                : "Switch to Web view"}
            </DropdownMenuItem>
          )}

          {original && (
            <>
              {" "}
              <DropdownMenuItem
                onPointerDown={preventMenuClickThrough}
                onClick={(e) => {
                  e.stopPropagation();
                  window.open(original, "_blank", "noopener,noreferrer");
                }}
              >
                <ExternalLink className="mr-2 h-4 w-4" />
                Open Original
              </DropdownMenuItem>
              <DropdownMenuSeparator />
            </>
          )}

          <DropdownMenuItem
            onPointerDown={preventMenuClickThrough}
            onClick={(e) => {
              e.stopPropagation();
              setMetadataEditArticle({
                id: article.id,
                title: article.title,
                url: article.url,
              });
            }}
          >
            <Pencil className="mr-2 h-4 w-4" />
            Edit metadata
          </DropdownMenuItem>

          <DropdownMenuItem
            onPointerDown={preventMenuClickThrough}
            disabled={isReadPending}
            onClick={(e) => {
              e.stopPropagation();
              setRead(article.id, !article.isRead);
            }}
          >
            {article.isRead ? (
              <Circle className="mr-2 h-4 w-4" />
            ) : (
              <CheckCircle className="mr-2 h-4 w-4" />
            )}
            {article.isRead ? "Mark as unread" : "Mark as read"}
          </DropdownMenuItem>

          {paraEnabled && (
            <ParaToggle
              articleId={article.id}
              articleTitle={article.title}
              isOnPara={isOnPara}
              variant="menu"
              disabled={isPdfArticle(article) && !hasExtractedText(article)}
              disabledReason={DOCUMENT_UNSUPPORTED_PARA_MESSAGE}
            />
          )}

          {libraryActions && (
            <>
              {!article.isArchived && (
                <>
                  <DropdownMenuItem
                    onPointerDown={preventMenuClickThrough}
                    disabled={libraryActions.isPending}
                    onClick={(event) => {
                      event.stopPropagation();
                      libraryActions.changeQueue({
                        id: article.id,
                        action: "top",
                      });
                    }}
                  >
                    <ArrowUpToLine className="mr-2 h-4 w-4" />
                    Send to Top
                  </DropdownMenuItem>
                  <DropdownMenuItem
                    onPointerDown={preventMenuClickThrough}
                    disabled={libraryActions.isPending}
                    onClick={(event) => {
                      event.stopPropagation();
                      libraryActions.changeQueue({
                        id: article.id,
                        action: "bottom",
                      });
                    }}
                  >
                    <ArrowDownToLine className="mr-2 h-4 w-4" />
                    Send to Bottom
                  </DropdownMenuItem>
                </>
              )}
              <DropdownMenuItem
                onPointerDown={preventMenuClickThrough}
                disabled={libraryActions.isPending}
                onClick={(event) => {
                  event.stopPropagation();
                  libraryActions.setFavorite(article.id, !article.isFavorite);
                }}
              >
                <Star className="mr-2 h-4 w-4" />
                {article.isFavorite ? "Remove from Favorites" : "Favorite"}
              </DropdownMenuItem>
              <DropdownMenuItem
                onPointerDown={preventMenuClickThrough}
                onSelect={(event) => {
                  event.preventDefault();
                  setMenuOpen(false);
                  setTags((article.tags ?? []).join(", "));
                  setTagsError("");
                  setTagsOpen(true);
                }}
              >
                <Tag className="mr-2 h-4 w-4" />
                Edit tags
              </DropdownMenuItem>
            </>
          )}

          <DropdownMenuSeparator />
          <DropdownMenuItem
            disabled={device.isPending}
            onPointerDown={preventMenuClickThrough}
            onClick={(event) => {
              event.stopPropagation();
              device.mutate({ articleId: article.id, queued: !queued });
            }}
          >
            <BookOpen className="mr-2 h-4 w-4" />
            {queued ? "Remove from Xteink" : "Send to Xteink"}
          </DropdownMenuItem>
          <DropdownMenuItem
            onPointerDown={preventMenuClickThrough}
            disabled={libraryActions?.isPending}
            onClick={(event) => {
              event.stopPropagation();
              if (libraryActions) {
                libraryActions.changeQueue({
                  id: article.id,
                  action: article.isArchived ? "restore" : "archive",
                });
              } else {
                (article.isArchived ? onUnarchive : onArchive)?.();
              }
            }}
          >
            {article.isArchived ? (
              <Undo2 />
            ) : (
              <Archive className="mr-2 h-4 w-4" />
            )}
            {article.isArchived ? "Back to Queue" : "Archive"}
          </DropdownMenuItem>

          {showShare && (
            <DropdownMenuItem
              onPointerDown={preventMenuClickThrough}
              onSelect={(event) => {
                event.preventDefault();
                setMenuOpen(false);
                setShareDialogOpen(true);
              }}
            >
              <Share2 className="mr-2 h-4 w-4" />
              Share
            </DropdownMenuItem>
          )}

          <DropdownMenuSeparator />
          <DropdownMenuItem
            onPointerDown={preventMenuClickThrough}
            onSelect={(event) => {
              event.preventDefault();
              setMenuOpen(false);
              setDeleteConfirmOpen(true);
            }}
            className="delete-option text-red-400 focus:bg-red-900/30 focus:text-red-400"
          >
            <Trash2 className="mr-2 h-4 w-4" />
            Delete
          </DropdownMenuItem>
        </DropdownMenuContent>
      </DropdownMenu>

      {showShare && (
        <ShareDialog
          articleId={article.id}
          articleTitle={article.title}
          originalUrl={article.url}
          existingShareToken={article.shareToken}
          open={shareDialogOpen}
          onOpenChange={setShareDialogOpen}
        />
      )}

      {libraryActions && (
        <Dialog open={tagsOpen} onOpenChange={setTagsOpen}>
          <DialogContent onClick={(event) => event.stopPropagation()}>
            <DialogHeader>
              <DialogTitle>Edit tags</DialogTitle>
              <DialogDescription>{article.title}</DialogDescription>
            </DialogHeader>
            <form className="space-y-4" onSubmit={saveTags}>
              <div className="space-y-2">
                <Label htmlFor={`tags-${article.id}`}>
                  Tags, separated by commas
                </Label>
                <Input
                  id={`tags-${article.id}`}
                  value={tags}
                  onChange={(event) => {
                    setTags(event.target.value);
                    setTagsError("");
                  }}
                />
                {tagsError && (
                  <p role="alert" className="text-destructive text-sm">
                    {tagsError}
                  </p>
                )}
              </div>
              <DialogFooter>
                <Button disabled={libraryActions.isPending} type="submit">
                  Save tags
                </Button>
              </DialogFooter>
            </form>
          </DialogContent>
        </Dialog>
      )}

      <ConfirmDialog
        open={deleteConfirmOpen}
        onOpenChange={setDeleteConfirmOpen}
        title="Delete article?"
        description="This article will be permanently removed. This action cannot be undone."
        confirmLabel="Delete"
        destructive
        onConfirm={() => onDelete?.()}
      />
    </>
  );
}
