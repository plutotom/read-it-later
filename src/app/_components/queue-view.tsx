"use client";

import { api } from "~/trpc/react";
import { LibraryView } from "./library-view";

export function QueueView() {
  const { data, isLoading, error } = api.article.getAll.useQuery();
  return (
    <LibraryView
      title="Queue"
      articles={data}
      isLoading={isLoading}
      error={error}
    />
  );
}
