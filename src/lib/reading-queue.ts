import { useSyncExternalStore } from "react";

export const destinations = [
  "Top of Queue",
  "Bottom of Queue",
  "Archive",
] as const;
export type Destination = (typeof destinations)[number];
const key = "paper-drive.queue";
const change = "paper-drive-queue-change";

function subscribe(refresh: () => void) {
  window.addEventListener(change, refresh);
  window.addEventListener("storage", refresh);
  return () => {
    window.removeEventListener(change, refresh);
    window.removeEventListener("storage", refresh);
  };
}
const temporary = new Map<string, string>();
function read(name: string) {
  const fallback = temporary.get(name);
  if (fallback !== undefined) return fallback;
  try {
    return localStorage.getItem(name) ?? "";
  } catch {
    return "";
  }
}
function write(name: string, value: string) {
  try {
    localStorage.setItem(name, value);
    temporary.delete(name);
  } catch {
    temporary.set(name, value);
  }
  window.dispatchEvent(new Event(change));
}
export function useDestination(userId?: string) {
  const name = "paper-drive.destination." + userId;
  const stored = useSyncExternalStore(
    subscribe,
    () => read(name),
    () => "",
  );
  const destination = destinations.find((d) => d === stored) ?? destinations[0];
  return {
    destination,
    setDestination: (value: Destination) => write(name, value),
  };
}

// Article UUIDs are unique across accounts. Only explicit moves need a rank.
function ranks(raw: string) {
  try {
    const entries: unknown = JSON.parse(raw || "{}");
    if (entries && typeof entries === "object")
      return new Map(
        Object.entries(entries).filter((entry): entry is [string, number] =>
          Number.isSafeInteger(entry[1]),
        ),
      );
  } catch {
    /* Ignore damaged local data. */
  }
  return new Map<string, number>();
}
export function moveInQueue(id: string, destination: Destination) {
  if (destination === "Archive") return;
  const positions = ranks(read(key));
  const top = destination === "Top of Queue";
  let edge = 0;
  for (const rank of positions.values())
    edge = top ? Math.min(edge, rank) : Math.max(edge, rank);
  positions.set(id, edge + (top ? -1 : 1));
  write(key, JSON.stringify(Object.fromEntries(positions)));
}
export function useQueueRanks() {
  return useSyncExternalStore(
    subscribe,
    () => read(key),
    () => "",
  );
}
export function queueComparator(raw: string) {
  const positions = ranks(raw);
  return (
    a: { id: string; createdAt: Date },
    b: { id: string; createdAt: Date },
  ) =>
    (positions.get(a.id) ?? 0) - (positions.get(b.id) ?? 0) ||
    +new Date(b.createdAt) - +new Date(a.createdAt) ||
    a.id.localeCompare(b.id);
}
