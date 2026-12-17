import { useSession } from "~/lib/auth-client";
import {
  useDestination,
  moveInQueue,
  type Destination,
} from "~/lib/reading-queue";
import { DestinationSelect } from "./destination-select";
import { useState } from "react";
import { GeneralContext } from "../(protected)/contexts/general-context";
import { useContext, useEffect, useMemo } from "react";
import { cn } from "~/lib/utils";
import { AddArticleForm } from "./add-article-form";
import { api } from "~/trpc/react";
import { X } from "lucide-react";
import { Button } from "~/components/ui/button";

export function AddArticleFormCard() {
  const {
    isAddFormOpen,
    setIsAddFormOpen,
    metadataEditArticle,
    setMetadataEditArticle,
  } = useContext(GeneralContext);
  const utils = api.useUtils();
  const isMetadataMode = !!metadataEditArticle;
  const isOpen = isAddFormOpen || isMetadataMode;

  useEffect(() => {
    document.body.style.overflow = isOpen ? "hidden" : "";
    return () => {
      document.body.style.overflow = "";
    };
  }, [isOpen]);

  const handleOverlayClick = (e: React.MouseEvent) => {
    if (e.target === e.currentTarget) {
      setIsAddFormOpen(false);
      setMetadataEditArticle(null);
    }
  };

  const handleClose = () => {
    setIsAddFormOpen(false);
    setMetadataEditArticle(null);
  };

  const { data: folders } = api.folder.getAll.useQuery(undefined, {
    staleTime: 60_000,
  });

  const { data: session } = useSession();
  const { destination } = useDestination(session?.user.id);
  const [override, setOverride] = useState<Destination>();
  const place = override ?? destination;
  useEffect(() => {
    if (!isOpen) setOverride(undefined);
  }, [isOpen]);
  const refresh = async () => {
    await Promise.all([
      utils.article.getAll.invalidate(),
      utils.article.getArchived.invalidate(),
    ]);
    handleClose();
  };
  const saved = async (article: { id: string }) => {
    moveInQueue(article.id, place);
    await refresh();
  };
  const createArticle = api.article.create.useMutation({ onSuccess: saved });
  const createArticleFromText = api.article.createFromText.useMutation({
    onSuccess: saved,
  });
  const updateArticleMetadata = api.article.updateMetadata.useMutation({
    onSuccess: async (result) => {
      if (result.article)
        await utils.article.get.invalidate({ id: result.article.id });
      await refresh();
    },
  });
  const handleArticleSubmit = async (data: {
    url?: string;
    content?: string;
    title?: string;
    author?: string;
    publishedAt?: Date;
    folderId?: string;
    tags?: string[];
  }) => {
    const tags = Array.from(
      new Map(data.tags?.map((tag) => [tag.toLowerCase(), tag])).values(),
    );
    if (tags.length > 20 || tags.some((tag) => tag.length > 50))
      throw new Error("Use up to 20 tags of 50 characters each.");
    if (metadataEditArticle) {
      await updateArticleMetadata.mutateAsync({
        id: metadataEditArticle.id,
        tags,
        title: data.title ?? metadataEditArticle.title,
        url: data.url ?? metadataEditArticle.url,
      });
    } else if (data.content && data.title) {
      // Text mode — optional source URL is stored as-is, not auto-fetched
      await createArticleFromText.mutateAsync({
        content: data.content,
        title: data.title,
        author: data.author,
        publishedAt: data.publishedAt,
        folderId: data.folderId,
        tags,
        isArchived: place === "Archive",
        url: data.url,
      });
    } else if (data.url) {
      // URL mode
      await createArticle.mutateAsync({
        url: data.url,
        folderId: data.folderId,
        tags,
        isArchived: place === "Archive",
      });
    }
  };

  const headerTitle = isMetadataMode
    ? "Edit Article Metadata"
    : "Add New Article";
  const headerDescription = isMetadataMode
    ? "Update the title and URL for this article"
    : "Paste a URL to save an article for later reading";

  const formInitialValues = useMemo(
    () =>
      metadataEditArticle
        ? {
            title: metadataEditArticle.title,
            url: metadataEditArticle.url,
            tags: metadataEditArticle.tags,
          }
        : undefined,
    [metadataEditArticle],
  );

  return (
    <div
      className={cn(
        "fixed inset-0 z-50 bg-black/50 backdrop-blur-sm",
        isOpen ? "block" : "hidden",
      )}
    >
      <div
        className="flex h-full items-end justify-center p-0 sm:items-center sm:p-4"
        onClick={handleOverlayClick}
      >
        <div
          className="border-rule bg-surface shadow-strong m-fade-up relative z-10 flex max-h-[92svh] w-full flex-col overflow-hidden rounded-t-[1.75rem] border sm:max-h-[90vh] sm:max-w-md sm:rounded-[1.75rem]"
          onClick={(e) => e.stopPropagation()}
        >
          <div className="border-rule bg-surface/95 shrink-0 border-b px-4 pt-3 pb-4 backdrop-blur-xl sm:px-5 sm:pt-4">
            <div className="mb-3 flex justify-center sm:hidden">
              <div className="bg-rule h-1.5 w-12 rounded-full" />
            </div>
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0">
                <h2
                  className="text-foreground text-[1.65rem] leading-[1.05] font-medium tracking-tight"
                  style={{ fontFamily: "var(--font-app-display)" }}
                >
                  {headerTitle}
                </h2>
                <p className="text-foreground-soft mt-1 text-sm leading-relaxed">
                  {headerDescription}
                </p>
              </div>
              <Button
                type="button"
                variant="ghost"
                size="icon"
                onClick={handleClose}
                className="text-muted-foreground hover:bg-background-deep hover:text-foreground h-9 w-9 shrink-0 rounded-full"
                aria-label="Close add article composer"
              >
                <X className="h-4 w-4" />
              </Button>
            </div>
          </div>

          <div
            className="flex-1 overflow-y-auto px-4 py-4 sm:px-5"
            style={{ paddingBottom: "max(1rem, env(safe-area-inset-bottom))" }}
          >
            {!isMetadataMode && (
              <div className="mb-5">
                <DestinationSelect
                  label="Save to"
                  value={place}
                  onChange={setOverride}
                />
              </div>
            )}
            {isOpen && (
              <AddArticleForm
                onSubmit={handleArticleSubmit}
                folders={folders}
                isLoading={
                  createArticle.isPending ||
                  createArticleFromText.isPending ||
                  updateArticleMetadata.isPending
                }
                variant={isMetadataMode ? "metadata" : "add"}
                initialValues={formInitialValues}
                submitLabel={isMetadataMode ? "Save changes" : undefined}
                onCancel={handleClose}
              />
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
