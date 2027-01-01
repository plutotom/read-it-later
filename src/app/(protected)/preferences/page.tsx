"use client";

import { useState, useEffect } from "react";
import { DestinationSelect } from "~/app/_components/destination-select";
import { useSaveDestination } from "~/lib/save-destination";
import { useSession } from "~/lib/auth-client";
import { authClient } from "~/lib/auth-client";
import { useBrowserStorage } from "~/app/_components/browser-storage-provider";
import { persistTheme, isLightTheme, readStoredTheme } from "~/lib/theme";
import { Switch } from "~/components/ui/switch";
import {
  ArrowLeft,
  BookOpen,
  Check,
  Headphones,
  Tablet,
  UserRound,
  ChevronRight,
  Loader2,
  HardDrive,
} from "lucide-react";
import { ManageStorage } from "~/app/_components/manage-storage";
import "./settings.css";
import { setParaEnabled } from "~/hooks/use-para-enabled";
import Link from "next/link";
import { DEFAULT_VOICE } from "~/lib/tts-voices";
import { TTSUsageDisplay } from "~/app/_components/tts-usage-display";
import { VoiceSelector } from "~/app/_components/voice-selector";
import { ApiKeysSettings } from "~/app/_components/api-keys-settings";
const sections = [
  ["reading", "Reading", BookOpen],
  ["audio", "Listening", Headphones],
  ["devices", "Devices & storage", Tablet],
  ["account", "Account", UserRound],
] as const;

export default function PreferencesPage() {
  const { data: session } = useSession();
  const userId = session?.user.id;
  const { destination, setDestination } = useSaveDestination(userId);
  const [theme, setTheme] = useState<"light" | "dark">("light");
  const [ttsVoiceName, setTtsVoiceName] = useState(DEFAULT_VOICE);
  const [paraEnabled, setParaEnabledState] = useState(true);
  const storage = useBrowserStorage();
  const [isLoading, setIsLoading] = useState(true);
  const [storageOpen, setStorageOpen] = useState(false);
  useEffect(() => {
    if (isLoading) return;
    function openLinkedStorage() {
      if (window.location.hash === "#storage") {
        setStorageOpen(true);
        document.getElementById("storage")?.scrollIntoView({ block: "start" });
      }
    }
    openLinkedStorage();
    window.addEventListener("hashchange", openLinkedStorage);
    return () => window.removeEventListener("hashchange", openLinkedStorage);
  }, [isLoading]);
  const [saveError, setSaveError] = useState("");
  const [isSaving, setIsSaving] = useState(false);
  useEffect(() => {
    setTheme(isLightTheme(readStoredTheme()) ? "light" : "dark");
  }, []);
  const [isSavingVoice, setIsSavingVoice] = useState(false);
  const [paraError, setParaError] = useState(false);
  const [isSavingPara, setIsSavingPara] = useState(false);
  const [passwordStatus, setPasswordStatus] = useState<{
    userId: string;
    hasPassword: boolean;
  } | null>(null);
  const hasPassword =
    passwordStatus?.userId === userId ? passwordStatus?.hasPassword : undefined;

  // Load preferences on mount
  useEffect(() => {
    const loadPreferences = async () => {
      try {
        const response = await fetch("/api/preferences");
        if (response.ok) {
          const data = (await response.json()) as {
            theme?: "light" | "dark";
            ttsVoiceName?: string;
            hasPassword?: boolean;
            paraEnabled?: boolean;
          };

          if (data.ttsVoiceName) {
            setTtsVoiceName(data.ttsVoiceName);
          }
          const nextParaEnabled = data.paraEnabled !== false;
          setParaEnabledState(nextParaEnabled);
          setParaEnabled(nextParaEnabled);
          if (userId && typeof data.hasPassword === "boolean") {
            setPasswordStatus({
              userId,
              hasPassword: data.hasPassword,
            });
          }
        }
      } catch (error) {
        console.error("Failed to load preferences:", error);
      } finally {
        setIsLoading(false);
      }
    };

    if (userId) {
      void loadPreferences();
    } else {
      setIsLoading(false);
    }
  }, [userId]);

  const handleThemeChange = async (newTheme: "light" | "dark") => {
    if (theme === newTheme) return;
    const previous = readStoredTheme();
    setSaveError("");
    persistTheme(newTheme === "light" ? "parchment" : "forest");
    setTheme(newTheme);
    setIsSaving(true);

    try {
      const response = await fetch("/api/preferences", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ theme: newTheme }),
      });
      if (!response.ok) throw new Error();
    } catch {
      persistTheme(previous);
      setTheme(theme);
      setSaveError("Could not save the theme. Try again.");
    } finally {
      setIsSaving(false);
    }
  };

  const handleParaEnabledChange = async (enabled: boolean) => {
    setParaEnabledState(enabled);
    setParaError(false);
    setIsSavingPara(true);

    try {
      const response = await fetch("/api/preferences", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ paraEnabled: enabled }),
      });
      if (!response.ok) {
        throw new Error();
      }
      setParaEnabledState(enabled);
      setParaEnabled(enabled);
    } catch {
      setParaEnabledState(!enabled);
      setParaError(true);
    } finally {
      setIsSavingPara(false);
    }
  };

  const handleVoiceChange = async (newVoice: string) => {
    setSaveError("");
    setTtsVoiceName(newVoice);
    setIsSavingVoice(true);

    try {
      const response = await fetch("/api/preferences", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ttsVoiceName: newVoice }),
      });
      if (!response.ok) throw new Error();
    } catch {
      setTtsVoiceName(ttsVoiceName);
      setSaveError("Could not save your voice. Try again.");
    } finally {
      setIsSavingVoice(false);
    }
  };

  async function signOut() {
    try {
      await storage?.clear(true, true);
    } catch {
      /* Storage can be unavailable. */
    }
    storage?.dispose();
    await authClient.signOut();
    window.location.assign("/login");
  }
  return (
    <div className="settings">
      <div className="settings-scroll">
        <div className="settings-grid">
          <aside>
            <Link className="back-library" href="/">
              <ArrowLeft /> Back to library
            </Link>
            <h1>Settings</h1>
            <nav aria-label="Settings">
              {sections.map(([id, label, Icon]) => (
                <a key={id} href={"#" + id}>
                  <Icon />
                  {label}
                </a>
              ))}
            </nav>
          </aside>
          {isLoading ? (
            <Loader2
              className="m-auto animate-spin"
              aria-label="Loading settings"
            />
          ) : (
            <main>
              {saveError && <p role="alert">{saveError}</p>}
              <section id="reading">
                <h2>Reading</h2>
                <h3>Appearance</h3>
                <div className="theme-pair">
                  {(["light", "dark"] as const).map((mode) => (
                    <button
                      key={mode}
                      disabled={isSaving}
                      aria-pressed={theme === mode}
                      onClick={() => void handleThemeChange(mode)}
                    >
                      <span
                        className={"sample " + mode + "-sample"}
                        aria-hidden
                      >
                        <b>Aa</b>
                        <i />
                        <i />
                        <i />
                      </span>
                      <span>
                        {mode === "light" ? "Light" : "Dark"}
                        {theme === mode && <Check />}
                      </span>
                    </button>
                  ))}
                </div>
                <div className="setting-line">
                  <div>
                    <h3>Save new articles to</h3>
                    <p>
                      Default for this browser. You can change it each time you
                      save.
                    </p>
                  </div>
                  <DestinationSelect
                    id="default-save-destination"
                    label="Default save location"
                    value={destination}
                    onChange={setDestination}
                    disabled={!userId}
                    className="border-rule bg-surface rounded-lg border p-2"
                  />
                </div>
              </section>
              <section id="audio">
                <h2>Listening</h2>
                <div className="setting-line">
                  <div>
                    <h3>Reading voice</h3>
                    <p>Used when generating new audio.</p>
                  </div>
                  <VoiceSelector
                    value={ttsVoiceName}
                    disabled={isSavingVoice}
                    onValueChange={handleVoiceChange}
                    triggerClassName="w-56 max-w-full border-rule bg-surface"
                  />
                </div>
                <details>
                  <summary>Audio usage</summary>
                  <TTSUsageDisplay />
                </details>
              </section>
              <section id="devices">
                <h2>Devices &amp; storage</h2>
                <div className="setting-line">
                  <div>
                    <label htmlFor="para-enabled-toggle">E-reader sync</label>
                    <p>Show PARA in the sidebar and article menus.</p>
                    {paraError && (
                      <p role="alert">
                        Could not save the PARA preference. Try again.
                      </p>
                    )}
                  </div>
                  <Switch
                    id="para-enabled-toggle"
                    checked={paraEnabled}
                    onCheckedChange={handleParaEnabledChange}
                    disabled={isSavingPara}
                  />
                </div>
                <button
                  type="button"
                  id="storage"
                  className="setting-line storage-toggle"
                  aria-expanded={storageOpen}
                  aria-controls="storage-panel"
                  onClick={() => setStorageOpen((open) => !open)}
                >
                  <HardDrive />
                  <span className="flex-1">
                    <strong>Manage storage</strong>
                    <span>Downloads, saved audio and cache limits</span>
                  </span>
                  <ChevronRight />
                </button>
                <div id="storage-panel" hidden={!storageOpen}>
                  {storageOpen && <ManageStorage />}
                </div>
                <details>
                  <summary>API keys &amp; integrations</summary>
                  <ApiKeysSettings />
                </details>
              </section>
              <section id="account">
                <h2>Account</h2>
                <div className="setting-line">
                  <div>
                    <h3>{session?.user.name ?? "Email"}</h3>
                    <p>{session?.user.email}</p>
                  </div>
                  <button onClick={() => void signOut()}>Sign out</button>
                </div>
                <div className="setting-line">
                  <div>
                    <h3>Password</h3>
                    <p>
                      {hasPassword === true
                        ? "Password is set."
                        : hasPassword === false
                          ? "No password set."
                          : "Could not check password status."}
                    </p>
                  </div>
                  <Link href="/native/password">
                    {hasPassword === true
                      ? "Change password"
                      : hasPassword === false
                        ? "Set up password"
                        : "Manage password"}
                  </Link>
                </div>
              </section>
            </main>
          )}
        </div>
      </div>
    </div>
  );
}
