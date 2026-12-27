import { isDevicePassword } from "./apiKey";
import { authenticateKey } from "./apiAuth";
export function deviceToken(header: string | null) {
  const value = /^Basic ([A-Za-z0-9+/]+=*)$/i.exec(header ?? "")?.[1];
  if (!value) return null;
  const decoded = Buffer.from(value, "base64").toString("utf8");
  if (!decoded.startsWith("xteink:")) return null;
  const password = decoded.slice("xteink:".length);
  // Existing OPDS credentials remain valid until revoked.
  return isDevicePassword(password) || /^ril_[a-f0-9]{48}$/.test(password)
    ? password
    : null;
}
export function deviceResponse(
  status: number,
  body: BodyInit | null = null,
  headers: Record<string, string> = {},
) {
  return new Response(body, {
    status,
    headers: { "Cache-Control": "private, no-store", ...headers },
  });
}
export async function withDevice(
  req: Request,
  handler: (userId: string) => Promise<Response>,
) {
  if (
    process.env.NODE_ENV === "production" &&
    new URL(req.url).protocol !== "https:"
  )
    return deviceResponse(403);
  const auth = await authenticateKey(
    deviceToken(req.headers.get("authorization")),
    "opds:read",
  );
  if (!auth.ok)
    return deviceResponse(
      auth.status,
      null,
      auth.status === 401
        ? { "WWW-Authenticate": 'Basic realm="Read It Later"' }
        : {},
    );
  return handler(auth.userId);
}
