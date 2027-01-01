// @vitest-environment jsdom
import { act, type ReactNode } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, beforeEach, expect, it, vi } from "vitest";

const session = vi.hoisted(() => ({
  user: { id: "fixture-user", email: "fixture@example.invalid" },
}));
vi.mock("~/lib/auth-client", () => ({
  useSession: () => ({ data: session }),
}));
vi.mock("~/app/_components/layout", () => ({
  Layout: ({ children }: { children: ReactNode }) => children,
}));
vi.mock("~/app/_components/tts-usage-display", () => ({
  TTSUsageDisplay: () => null,
}));
vi.mock("~/app/_components/voice-selector", () => ({
  VoiceSelector: () => null,
}));
vi.mock("~/app/_components/api-keys-settings", () => ({
  ApiKeysSettings: () => null,
}));

import PreferencesPage from "./page";

let container: HTMLDivElement;
let root: ReturnType<typeof createRoot>;
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  container = document.createElement("div");
  document.body.append(container);
  root = createRoot(container);
});
afterEach(async () => {
  await act(async () => root.unmount());
  container.remove();
  vi.unstubAllGlobals();
});

async function mount(hasPassword: boolean | undefined) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ theme: "dark", hasPassword }),
    }),
  );
  await act(async () => root.render(<PreferencesPage />));
}

it("shows password status and a change action when a password exists", async () => {
  await mount(true);
  expect(container.textContent).toContain("Password is set.");
  expect(
    container.querySelector('a[href="/native/password"]')?.textContent,
  ).toBe("Change password");
});

it("shows a setup action when no password exists", async () => {
  await mount(false);
  expect(container.textContent).toContain("No password set.");
  expect(
    container.querySelector('a[href="/native/password"]')?.textContent,
  ).toBe("Set up password");
});

it("keeps the roadmap out of settings", async () => {
  await mount(true);
  expect(
    container.querySelector('a[href="/preferences/coming-soon"]')?.textContent,
  ).toBeUndefined();
});

it("does not misreport an unknown status as a missing password", async () => {
  await mount(undefined);
  expect(container.textContent).toContain("Could not check password status.");
  expect(container.textContent).not.toContain("No password set.");
  expect(
    container.querySelector('a[href="/native/password"]')?.textContent,
  ).toBe("Manage password");
});

it("renders a PARA e-reader sync switch", async () => {
  await mount(true);
  expect(container.textContent).toContain("E-reader sync");
  expect(container.querySelector("#para-enabled-toggle")).not.toBeNull();
});

it("keeps the saved PARA setting when the server rejects a change", async () => {
  await mount(true);
  vi.mocked(fetch).mockResolvedValueOnce(new Response(null, { status: 500 }));
  const toggle = container.querySelector<HTMLButtonElement>(
    "#para-enabled-toggle",
  )!;
  await act(async () => toggle.click());
  expect(toggle.getAttribute("aria-checked")).toBe("true");
  expect(container.querySelector('[role="alert"]')?.textContent).toContain(
    "Could not save the PARA preference",
  );
});

it("applies the light theme immediately and rolls back a rejected save", async () => {
  await mount(true);
  vi.mocked(fetch)
    .mockResolvedValueOnce(new Response(null, { status: 200 }))
    .mockResolvedValueOnce(new Response(null, { status: 500 }));
  const light =
    container.querySelector<HTMLButtonElement>(".theme-pair button")!;
  await act(async () => {
    light.click();
    expect(document.documentElement.classList.contains("dark")).toBe(false);
  });
  expect(light.getAttribute("aria-pressed")).toBe("false");
  expect(document.documentElement.classList.contains("dark")).toBe(true);
  expect(container.querySelector('[role="alert"]')?.textContent).toContain(
    "Could not save the theme",
  );
  localStorage.removeItem("ril.theme");
  document.documentElement.removeAttribute("data-theme");
  document.documentElement.classList.remove("dark");
});

it("expands storage in place and keeps the other controls mounted", async () => {
  await mount(true);
  const toggle = container.querySelector<HTMLButtonElement>("#storage")!;
  const para = container.querySelector("#para-enabled-toggle");
  const url = window.location.href;
  await act(async () => toggle.click());
  expect(toggle.getAttribute("aria-expanded")).toBe("true");
  expect(container.querySelector("#cache-heading")?.textContent).toBe(
    "Cached audio",
  );
  expect(window.location.href).toBe(url);
  await act(async () => toggle.click());
  expect(container.querySelector("#cache-heading")).toBeNull();
  expect(container.querySelector("#para-enabled-toggle")).toBe(para);
});
