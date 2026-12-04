import { QueueView } from "../_components/queue-view";
import { api, HydrateClient } from "~/trpc/server";

export default async function HomePage() {
  await api.article.getAll.prefetch();

  return (
    <HydrateClient>
      <QueueView />
    </HydrateClient>
  );
}
