"use client";

import { useEffect, useState } from "react";
import { api } from "~/trpc/react";
import { Button } from "~/components/ui/button";
import { Input } from "~/components/ui/input";
import { Label } from "~/components/ui/label";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "~/components/ui/card";
import { Copy, Check, KeyRound, Loader2, Plus, Trash2 } from "lucide-react";
import { toast } from "~/hooks/use-toast";
import { useParaEnabled } from "~/hooks/use-para-enabled";

type AccessLevel = "read" | "readwrite" | "opds";

export function ApiKeysSettings() {
  const { paraEnabled } = useParaEnabled();
  const [label, setLabel] = useState("");
  const [accessLevel, setAccessLevel] = useState<AccessLevel>("readwrite");
  const [newKey, setNewKey] = useState<string | null>(null);
  const [manifestUrl, setManifestUrl] = useState("/api/para/manifest");

  const [copiedTarget, setCopiedTarget] = useState<"manifest" | "key" | null>(
    null,
  );

  const utils = api.useUtils();
  const { data: keys = [], isLoading } = api.apiKey.list.useQuery();

  useEffect(() => {
    setManifestUrl(`${window.location.origin}/api/para/manifest`);
  }, []);

  const createKey = api.apiKey.create.useMutation({
    onSuccess: (data) => {
      setNewKey(data.key);
      setLabel("");
      void utils.apiKey.list.invalidate();
    },
  });

  const revokeKey = api.apiKey.revoke.useMutation({
    onSuccess: () => {
      void utils.apiKey.list.invalidate();
    },
  });

  const copyToClipboard = async (
    text: string,
    target: "manifest" | "key",
    label: string,
  ) => {
    try {
      await navigator.clipboard.writeText(text);
      setCopiedTarget(target);
      window.setTimeout(() => setCopiedTarget(null), 2000);
      toast({
        title: "Copied to clipboard",
        description: `${label} is ready to paste.`,
      });
    } catch {
      toast({
        variant: "destructive",
        title: "Copy failed",
        description: "Could not access your clipboard. Copy the text manually.",
      });
    }
  };

  return (
    <Card className="bg-surface border-rule mt-3">
      <CardHeader>
        <CardTitle className="text-foreground flex items-center gap-2">
          <KeyRound className="h-5 w-5" />
          API Keys
        </CardTitle>
        <CardDescription>
          {paraEnabled
            ? "Create keys for your Para e-reader and other integrations."
            : "Create keys for REST, MCP, and other integrations."}{" "}
          Use <code className="text-xs">Authorization: Bearer &lt;key&gt;</code>{" "}
          on requests.
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-6">
        {paraEnabled && (
          <div className="space-y-2">
            <Label className="text-foreground">Manifest URL</Label>
            <div className="flex gap-2">
              <Input
                readOnly
                value={manifestUrl}
                className="border-rule bg-background text-foreground-soft font-mono text-xs"
              />
              <Button
                type="button"
                variant="outline"
                size="icon"
                className="border-rule shrink-0"
                aria-label="Copy manifest URL"
                onClick={() =>
                  void copyToClipboard(manifestUrl, "manifest", "Manifest URL")
                }
              >
                {copiedTarget === "manifest" ? (
                  <Check className="h-4 w-4 text-emerald-400" />
                ) : (
                  <Copy className="h-4 w-4" />
                )}
              </Button>
            </div>
            <p className="text-muted-foreground text-xs">
              Set this URL on your device, plus an API key below.
            </p>
          </div>
        )}

        {newKey && (
          <div className="rounded-lg border border-amber-700/50 bg-amber-500/10 p-4">
            <p className="text-foreground text-sm font-medium">
              Copy your new API key now — it won&apos;t be shown again.
            </p>
            <div className="mt-2 flex gap-2">
              <Input
                readOnly
                value={newKey}
                className="border-rule bg-background font-mono text-xs"
              />
              <Button
                type="button"
                variant="outline"
                size="icon"
                aria-label="Copy API key"
                onClick={() => void copyToClipboard(newKey, "key", "API key")}
              >
                {copiedTarget === "key" ? (
                  <Check className="h-4 w-4 text-emerald-400" />
                ) : (
                  <Copy className="h-4 w-4" />
                )}
              </Button>
            </div>
            <Button
              type="button"
              variant="ghost"
              size="sm"
              className="text-muted-foreground mt-2"
              onClick={() => setNewKey(null)}
            >
              Dismiss
            </Button>
          </div>
        )}

        <div className="space-y-2">
          <div className="flex gap-2">
            <Input
              placeholder="Key label (e.g. Heltec bedroom)"
              value={label}
              onChange={(e) => setLabel(e.target.value)}
              className="border-rule bg-background"
            />
            <Button
              type="button"
              disabled={!label.trim() || createKey.isPending}
              onClick={() =>
                createKey.mutate({ label: label.trim(), accessLevel })
              }
            >
              {createKey.isPending ? (
                <Loader2 className="h-4 w-4 animate-spin" />
              ) : (
                <>
                  <Plus className="mr-2 h-4 w-4" />
                  Create
                </>
              )}
            </Button>
          </div>
          <div className="flex flex-wrap gap-2">
            <Button
              type="button"
              variant={accessLevel === "readwrite" ? "default" : "outline"}
              size="sm"
              className="border-rule"
              onClick={() => setAccessLevel("readwrite")}
            >
              Read &amp; write
            </Button>
            <Button
              type="button"
              variant={accessLevel === "read" ? "default" : "outline"}
              size="sm"
              className="border-rule"
              onClick={() => setAccessLevel("read")}
            >
              Read-only
            </Button>
            <Button
              type="button"
              size="sm"
              variant={accessLevel === "opds" ? "default" : "outline"}
              onClick={() => setAccessLevel("opds")}
            >
              Xteink / OPDS
            </Button>
          </div>
          <p className="text-muted-foreground text-xs">
            {accessLevel === "opds" ? (
              <span className="break-all">
                Only articles tagged xteink. In CrossPoint use{" "}
                {typeof window === "undefined" ? "" : window.location.origin}
                /api/opds with username xteink and the generated key as
                password.
              </span>
            ) : accessLevel === "readwrite" ? (
              "Can read and modify your library (articles, highlights, notes)."
            ) : paraEnabled ? (
              "Can only read your library. Use for the Para e-reader or read-only integrations."
            ) : (
              "Can only read your library. Use for read-only integrations."
            )}
          </p>
        </div>

        {isLoading ? (
          <div className="flex justify-center py-4">
            <Loader2 className="text-muted-foreground h-6 w-6 animate-spin" />
          </div>
        ) : keys.length === 0 ? (
          <p className="text-muted-foreground text-sm">No API keys yet.</p>
        ) : (
          <ul className="space-y-2">
            {keys.map((key) => (
              <li
                key={key.id}
                className="border-rule flex items-center justify-between rounded-lg border px-3 py-2"
              >
                <div>
                  <p className="text-foreground text-sm font-medium">
                    {key.label}
                  </p>
                  <p className="text-muted-foreground font-mono text-xs">
                    {!key.scopes.includes("opds:read") &&
                      `ril_${key.keyPrefix}… · `}
                    {key.scopes.includes("opds:read")
                      ? "Xteink / OPDS"
                      : key.scopes.includes("ril:write")
                        ? "read & write"
                        : "read-only"}
                    {key.revokedAt ? " · revoked" : ""}
                  </p>
                  {key.lastUsedAt && (
                    <p
                      className="text-muted-foreground text-xs"
                      suppressHydrationWarning
                    >
                      Last used {new Date(key.lastUsedAt).toLocaleDateString()}
                    </p>
                  )}
                </div>
                {!key.revokedAt && (
                  <Button
                    type="button"
                    variant="ghost"
                    size="icon"
                    className="text-red-400 hover:text-red-300"
                    onClick={() => {
                      if (confirm(`Revoke API key "${key.label}"?`)) {
                        revokeKey.mutate({ id: key.id });
                      }
                    }}
                    disabled={revokeKey.isPending}
                  >
                    <Trash2 className="h-4 w-4" />
                  </Button>
                )}
              </li>
            ))}
          </ul>
        )}
      </CardContent>
    </Card>
  );
}
