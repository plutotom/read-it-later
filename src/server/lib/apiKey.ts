import { createHash, randomBytes, randomInt } from "node:crypto";
import { API_KEY_PREFIX } from "~/lib/paraConstants";

// Single keyboard layout on e-ink readers. Omit i, l and o.
const deviceAlphabet = "abcdefghjkmnpqrstuvwxyz";
const deviceLength = 16;
const devicePattern = new RegExp(`^[${deviceAlphabet}]{${deviceLength}}$`);

export function generateDevicePassword(): string {
  return Array.from({ length: deviceLength }, () =>
    deviceAlphabet.charAt(randomInt(deviceAlphabet.length)),
  ).join("");
}

export function isDevicePassword(value: string): boolean {
  return devicePattern.test(value);
}

export function generateApiKey(): string {
  return `${API_KEY_PREFIX}${randomBytes(24).toString("hex")}`;
}

export function hashApiKey(key: string): string {
  return createHash("sha256").update(key, "utf8").digest("hex");
}

export function getApiKeyPrefix(key: string): string {
  // Never expose half a device password as a display hint.
  if (isDevicePassword(key)) return "device";
  const withoutPrefix = key.startsWith(API_KEY_PREFIX)
    ? key.slice(API_KEY_PREFIX.length)
    : key;
  return withoutPrefix.slice(0, 8);
}

export function extractBearerToken(authHeader: string | null): string | null {
  if (!authHeader) return null;
  const match = /^Bearer\s+(.+)$/i.exec(authHeader.trim());
  return match?.[1]?.trim() ?? null;
}
