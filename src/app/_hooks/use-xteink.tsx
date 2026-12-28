"use client";
import { ToastAction } from "~/components/ui/toast";
import { toast } from "~/hooks/use-toast";
import { api } from "~/trpc/react";

export function useXteink() {
  const utils = api.useUtils();
  const onError = (error: { message: string }) =>
    toast({ title: error.message, variant: "destructive" });
  const undo = api.article.setXteink.useMutation({
    onSuccess: async () => {
      await utils.article.invalidate();
      toast({ title: "Change undone" });
    },
    onError,
  });
  return api.article.setXteink.useMutation({
    onSuccess: async ({ changed }, { articleId, queued }) => {
      await utils.article.invalidate();
      if (!changed) return;
      toast({
        title: queued ? "Added to Xteink" : "Removed from Xteink",
        description: queued
          ? "Open Paper Drive on your reader to download."
          : "Downloaded copies stay on your reader.",
        duration: 8000,
        action: (
          <ToastAction
            altText="Undo Xteink list change"
            onClick={() => undo.mutate({ articleId, queued: !queued })}
          >
            Undo
          </ToastAction>
        ),
      });
    },
    onError,
  });
}
