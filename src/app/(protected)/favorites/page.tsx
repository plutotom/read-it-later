"use client";

import { api } from "~/trpc/react";
import { LibraryView } from "../../_components/library-view";

export default function FavoritesPage() {
  const { data, isLoading, error } = api.article.getFavorites.useQuery();
  return (
    <LibraryView
      title="Favorites"
      articles={data}
      isLoading={isLoading}
      error={error}
    />
  );
}
