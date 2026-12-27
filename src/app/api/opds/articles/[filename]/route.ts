import { withDevice } from "~/server/lib/opdsAuth";
import { download } from "~/server/services/opdsService";
export async function GET(
  req: Request,
  ctx: { params: Promise<{ filename: string }> },
) {
  const { filename } = await ctx.params;
  return withDevice(req, (user) => download(user, filename));
}
