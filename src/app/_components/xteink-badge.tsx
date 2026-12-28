import { BookOpen } from "lucide-react";

export function XteinkBadge() {
  return (
    <span
      className="border-rule text-foreground-soft inline-flex items-center gap-1 rounded-md border px-1.5 py-0.5 text-xs font-medium"
      title="In your Xteink list"
    >
      <BookOpen aria-hidden className="text-accent size-3" />
      Xteink
    </span>
  );
}
