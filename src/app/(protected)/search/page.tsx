import { LibraryView } from "../../_components/library-view";
export default async function SearchPage({
  searchParams,
}: {
  searchParams: Promise<{ q?: string; tag?: string }>;
}) {
  const { q, tag } = await searchParams;
  return <LibraryView place="Search" initialQuery={q} initialTag={tag} />;
}
