import { withDevice } from "~/server/lib/opdsAuth";
import { feed } from "~/server/services/opdsService";
export function GET(req: Request) {
  return withDevice(req, (user) =>
    feed(user, new URL(req.url).searchParams.get("cursor")),
  );
}
