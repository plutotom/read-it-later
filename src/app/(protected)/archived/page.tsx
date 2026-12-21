"use client";

import { api } from "~/trpc/react";
import { LibraryView } from "../../_components/library-view";

export default function ArchivedPage() {
  const { data, isLoading, error } = api.article.getArchived.useQuery();
  return (
    <LibraryView
      title="Archive"
      articles={data}
      isLoading={isLoading}
      error={error}
    />
  );
}
