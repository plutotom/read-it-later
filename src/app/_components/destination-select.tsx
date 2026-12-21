import { Label } from "~/components/ui/label";
import { saveDestinationLabels } from "~/lib/save-destination";
import type { ArticleSaveDestination } from "~/schemas/article";

export function DestinationSelect({
  id,
  label,
  value,
  onChange,
  disabled,
  className,
}: {
  id: string;
  label: string;
  value: ArticleSaveDestination;
  onChange: (value: ArticleSaveDestination) => void;
  disabled?: boolean;
  className?: string;
}) {
  return (
    <div className="space-y-2">
      <Label htmlFor={id}>{label}</Label>
      <select
        id={id}
        value={value}
        onChange={(event) =>
          onChange(event.target.value as ArticleSaveDestination)
        }
        disabled={disabled}
        className={className}
      >
        {Object.entries(saveDestinationLabels).map(([value, label]) => (
          <option key={value} value={value}>
            {label}
          </option>
        ))}
      </select>
    </div>
  );
}
