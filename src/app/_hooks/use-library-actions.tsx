"use client";

import { ToastAction } from "~/components/ui/toast";
import { toast } from "~/hooks/use-toast";
import { api } from "~/trpc/react";

const queueMessages = {
  top: "Sent to the top of Queue",
  bottom: "Sent to the bottom of Queue",
  archive: "Moved to Archive",
  restore: "Returned to Queue",
};

export function useLibraryActions() {
  const utils = api.useUtils();
  const refresh = () => utils.article.invalidate();
  const reportError = (error: { message: string }) =>
    toast({ title: error.message, variant: "destructive" });

  const undo = api.article.undoQueueChange.useMutation({
    onSuccess: async () => {
      await refresh();
      toast({ title: "Change undone" });
    },
    onError: reportError,
  });

  const queue = api.article.changeQueue.useMutation({
    onSuccess: async (change, { id, action }) => {
      await refresh();
      toast({
        title: queueMessages[action],
        action: (
          <ToastAction
            altText="Undo queue change"
            onClick={() => undo.mutate({ id, ...change })}
          >
            Undo
          </ToastAction>
        ),
      });
    },
    onError: reportError,
  });

  const organize = api.article.organize.useMutation({ onSuccess: refresh });

  return {
    changeQueue: queue.mutate,
    setFavorite: (id: string, isFavorite: boolean) =>
      organize.mutate({ id, patch: { isFavorite } }, { onError: reportError }),
    setTags: (id: string, tags: string[]) =>
      organize.mutateAsync({ id, patch: { tags } }),
    isPending: queue.isPending || organize.isPending || undo.isPending,
  };
}

export type LibraryActions = ReturnType<typeof useLibraryActions>;
