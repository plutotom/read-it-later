// @vitest-environment jsdom
import { act, type ReactNode, type ReactElement } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import XteinkPage from "./page";

type Input = { articleId: string; queued: boolean };
const state = vi.hoisted(() => ({
  empty: true,
  mutate: vi.fn(),
  invalidate: vi.fn(),
  toast:
    vi.fn<
      (notice: { action: ReactElement<{ onClick: () => void }> }) => void
    >(),
}));
vi.mock("~/app/_components/layout", () => ({
  Layout: ({ children }: { children: ReactNode }) => children,
}));
vi.mock("~/app/_components/navigation/LibraryNav", () => ({
  LibraryNav: () => null,
}));
vi.mock("~/app/_components/xteink-setup", () => ({ XteinkSetup: () => null }));
vi.mock("~/hooks/use-toast", () => ({ toast: state.toast }));
vi.mock("~/trpc/react", () => ({
  api: {
    useUtils: () => ({ article: { invalidate: state.invalidate } }),
    article: {
      xteink: {
        useQuery: () => ({
          data: {
            items: state.empty
              ? []
              : [{ id: "abc", title: "Example", minutes: 3, missing: true }],
            problem: "Shorten the list.",
          },
        }),
      },
      setXteink: {
        useMutation: ({
          onSuccess,
        }: {
          onSuccess: (
            result: { changed: boolean },
            input: Input,
          ) => Promise<void>;
        }) => ({
          mutate: (input: Input) => {
            state.mutate(input);
            void onSuccess({ changed: true }, input);
          },
        }),
      },
    },
  },
}));
it("explains an empty list and lets readers undo removal without replacing other tags", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const container = document.createElement("div");
  const root = createRoot(container);
  try {
    await act(async () => root.render(<XteinkPage />));
    expect(container.textContent).toContain("Add to Xteink");
    state.empty = false;
    await act(async () => root.render(<XteinkPage />));
    expect(container.textContent).toContain("Shorten the list.");
    expect(container.textContent).toContain("No readable text");
    expect(container.querySelector("a")?.getAttribute("href")).toBe(
      "/article/abc?from=%2Fxteink",
    );
    await act(async () => container.querySelector("button")!.click());
    expect(state.mutate).toHaveBeenCalledWith({
      articleId: "abc",
      queued: false,
    });
    await act(async () => state.toast.mock.calls[0]![0].action.props.onClick());
    expect(state.mutate).toHaveBeenLastCalledWith({
      articleId: "abc",
      queued: true,
    });
    expect(state.invalidate).toHaveBeenCalledTimes(2);
  } finally {
    await act(async () => root.unmount());
    vi.unstubAllGlobals();
  }
});
