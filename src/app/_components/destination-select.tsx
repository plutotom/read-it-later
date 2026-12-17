import { destinations, type Destination } from "~/lib/reading-queue";
export function DestinationSelect({
  label,
  value,
  onChange,
}: {
  label: string;
  value: Destination;
  onChange: (value: Destination) => void;
}) {
  return (
    <label className="text-foreground flex items-center justify-between gap-3 text-sm font-medium">
      {label}
      <select
        className="bg-surface border-rule rounded-lg border px-3 py-2"
        value={value}
        onChange={(e) => onChange(e.target.value as Destination)}
      >
        {destinations.map((d) => (
          <option key={d}>{d}</option>
        ))}
      </select>
    </label>
  );
}
