// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { XteinkSetup } from "./xteink-setup";

const fixture = vi.hoisted(() => ({
  readers: [] as { id: string; label: string; lastUsedAt: Date | null }[],
  result: null as { id: string; password: string } | null,
  mutate: vi.fn(),
}));
vi.mock("~/trpc/react", () => ({
  api: {
    useUtils: () => ({}),
    apiKey: {
      devices: { useQuery: () => ({ data: fixture.readers }) },
      changeDevice: {
        useMutation: () => ({
          data: fixture.result,
          mutate: fixture.mutate,
          reset: () => {
            fixture.result = null;
          },
        }),
      },
    },
  },
}));

it("guides setup, confirms first use for the new reader only and forgets the password on close", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const container = document.createElement("div");
  document.body.append(container);
  const root = createRoot(container);
  const render = () => act(async () => root.render(<XteinkSetup />));
  const click = async (label: string) => {
    const button = Array.from(document.querySelectorAll("button")).find(
      (b) => b.textContent === label,
    );
    expect(button).toBeDefined();
    await act(async () => button!.click());
  };
  try {
    await render();
    await click("Set up Xteink");
    expect(document.body.textContent).toContain(
      window.location.origin + "/api/opds",
    );
    expect(document.body.textContent).toContain("CrossPoint");
    await click("Create device password");
    expect(fixture.mutate).toHaveBeenCalledWith({ action: "create" });
    fixture.result = { id: "new", password: "fixture-only" };
    fixture.readers = [
      { id: "old", label: "First", lastUsedAt: new Date() },
      { id: "new", label: "Second", lastUsedAt: null },
    ];
    await render();
    expect(document.body.textContent).toContain("fixture-only");
    expect(document.body.textContent).toContain("Waiting for first access");
    fixture.readers[1]!.lastUsedAt = new Date();
    await render();
    expect(document.body.textContent).toContain("Connected");
    await click("Done and hide password");
    await click("Manage device");
    expect(document.body.textContent).not.toContain("fixture-only");
    await click("Disconnect");
    expect(fixture.mutate).toHaveBeenCalledTimes(1);
    await click("Cancel");
    expect(fixture.mutate).toHaveBeenCalledTimes(1);
  } finally {
    await act(async () => root.unmount());
    container.remove();
    vi.unstubAllGlobals();
  }
});
