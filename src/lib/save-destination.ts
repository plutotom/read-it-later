"use client";

import { useSyncExternalStore } from "react";
import type { ArticleSaveDestination } from "~/schemas/article";

export const saveDestinationLabels = {
  top: "Top of Queue",
  bottom: "Bottom of Queue",
  archive: "Archive",
} satisfies Record<ArticleSaveDestination, string>;

const defaultDestination = "top";
const changeEvent = "paper-drive-destination-change";
const temporary = new Map<string, ArticleSaveDestination>();

function subscribe(refresh: () => void) {
  window.addEventListener(changeEvent, refresh);
  window.addEventListener("storage", refresh);
  return () => {
    window.removeEventListener(changeEvent, refresh);
    window.removeEventListener("storage", refresh);
  };
}

function readDestination(key: string): ArticleSaveDestination {
  const fallback = temporary.get(key);
  if (fallback) return fallback;

  try {
    const saved = localStorage.getItem(key);
    if (saved === saveDestinationLabels.bottom) return "bottom";
    if (saved === saveDestinationLabels.archive) return "archive";
  } catch {
    return defaultDestination;
  }
  return defaultDestination;
}

export function useSaveDestination(userId?: string) {
  const key = userId ? `paper-drive.destination.${userId}` : undefined;
  const destination = useSyncExternalStore<ArticleSaveDestination>(
    subscribe,
    () => (key ? readDestination(key) : defaultDestination),
    () => defaultDestination,
  );

  function setDestination(value: ArticleSaveDestination) {
    if (!key) return;
    try {
      localStorage.setItem(key, saveDestinationLabels[value]);
      temporary.delete(key);
    } catch {
      temporary.set(key, value);
    }
    window.dispatchEvent(new Event(changeEvent));
  }

  return { destination, setDestination };
}
