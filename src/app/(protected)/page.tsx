import { LibraryView } from "../_components/library-view";
import { api, HydrateClient } from "~/trpc/server";

export default async function HomePage() {
  await api.article.getAll.prefetch();

  return (
    <HydrateClient>
      <LibraryView place="Queue" />
    </HydrateClient>
  );
}
