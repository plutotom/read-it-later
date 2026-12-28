"use client";
import { useState } from "react";
import { Check, Copy, Tablet } from "lucide-react";
import { Button } from "~/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "~/components/ui/dialog";
import { ConfirmDialog } from "~/components/ui/confirm-dialog";
import { api, type RouterInputs } from "~/trpc/react";
import { toast } from "~/hooks/use-toast";

function Detail({ label, value }: { label: string; value: string }) {
  const [status, setStatus] = useState("");
  async function copy() {
    try {
      await navigator.clipboard.writeText(value);
      setStatus("Copied");
    } catch {
      setStatus("Select the text to copy manually.");
    }
  }
  return (
    <div className="flex items-center gap-2 py-2">
      <div className="min-w-0 flex-1">
        <p className="text-muted-foreground text-xs">{label}</p>
        <code className="text-sm break-all select-all">{value}</code>
        <span role="status" className="block text-xs">
          {status}
        </span>
      </div>
      <Button
        variant="ghost"
        size="icon"
        aria-label={"Copy " + label}
        onClick={() => void copy()}
      >
        {status === "Copied" ? <Check /> : <Copy />}
      </Button>
    </div>
  );
}

type Change = RouterInputs["apiKey"]["changeDevice"];
export function XteinkSetup() {
  const [open, setOpen] = useState(false);
  const [confirm, setConfirm] = useState<Exclude<
    Change,
    { action: "create" }
  > | null>(null);
  const utils = api.useUtils();
  const change = api.apiKey.changeDevice.useMutation({
    gcTime: 0,
    onSuccess: (result) => {
      void utils.apiKey.invalidate();
      if (result.disconnected) toast({ title: "Device disconnected" });
    },
    onError: () => void utils.apiKey.devices.invalidate(),
  });
  const fresh = change.data?.password ? change.data : null;
  const devices = api.apiKey.devices.useQuery(undefined, {
    refetchInterval: (query) =>
      open &&
      (fresh
        ? !query.state.data?.find((d) => d.id === fresh.id)?.lastUsedAt
        : query.state.data?.some((d) => !d.lastUsedAt))
        ? 5000
        : false,
  });
  const readers = devices.data ?? [];
  const current = readers.find((d) => d.id === fresh?.id);
  const replace = confirm?.action === "replace";
  function close() {
    if (change.isPending) return;
    setOpen(false);
    change.reset();
    setConfirm(null);
  }
  return (
    <Dialog
      open={open}
      onOpenChange={(next) => (next ? setOpen(true) : close())}
    >
      <DialogTrigger asChild>
        <Button variant={readers.length ? "outline" : "default"}>
          <Tablet />
          {readers.length ? "Manage device" : "Set up Xteink"}
        </Button>
      </DialogTrigger>
      <DialogContent
        className="max-h-[90dvh] grid-cols-1 overflow-y-auto p-4 sm:max-w-xl sm:p-6"
        onInteractOutside={(event) => {
          if (fresh) event.preventDefault();
        }}
      >
        <DialogHeader>
          <DialogTitle>Connect your Xteink</DialogTitle>
          <DialogDescription>
            Use a device password on a trusted network. It only gives read
            access to this list.
          </DialogDescription>
        </DialogHeader>
        <div className="space-y-5 text-sm leading-relaxed">
          <section>
            <h3 className="font-semibold">1. Add an OPDS server</h3>
            <p className="text-muted-foreground">
              Connect to Wi-Fi. If your reader has OPDS Servers, choose Add
              server. On CrossPoint, go to Settings → Connectivity → OPDS
              Servers.
            </p>
          </section>
          <section>
            <h3 className="font-semibold">2. Enter these details</h3>
            <div className="bg-surface divide-rule border-rule mt-2 divide-y rounded-xl border px-3">
              <Detail label="Server name" value="Paper Drive" />
              <Detail
                label="Server URL"
                value={open ? window.location.origin + "/api/opds" : ""}
              />
              <Detail label="Username" value="xteink" />
              {fresh && (
                <Detail
                  key={fresh.id}
                  label="Device password"
                  value={fresh.password}
                />
              )}
            </div>
            {open &&
              ["localhost", "127.0.0.1", "[::1]"].includes(
                window.location.hostname,
              ) && (
                <p className="text-muted-foreground mt-2">
                  This address works only on this computer. To connect a
                  physical reader, open Paper Drive at an HTTPS address your
                  reader can reach.
                </p>
              )}
            {fresh ? (
              <p role="status" className="mt-2 font-medium">
                Save this password now. It won’t be shown again after you close
                setup.
              </p>
            ) : (
              <>
                {readers.length > 0 && (
                  <p className="text-muted-foreground mt-2">
                    Use the password you saved earlier. Replace a lost password
                    below.
                  </p>
                )}
                {readers.map((device, index) => (
                  <div
                    key={device.id}
                    className="border-rule mt-3 border-l-2 pl-3"
                  >
                    <p className="font-medium break-all">
                      {device.label}
                      {readers.length > 1 && " · " + (index + 1)}
                    </p>
                    <p role="status" className="text-muted-foreground">
                      {device.lastUsedAt
                        ? "Last accessed " + device.lastUsedAt.toLocaleString()
                        : "Waiting for first access"}
                    </p>
                    <div className="mt-1 flex flex-wrap gap-1">
                      <Button
                        size="sm"
                        variant="outline"
                        disabled={change.isPending}
                        onClick={() =>
                          setConfirm({ action: "replace", id: device.id })
                        }
                      >
                        Replace password
                      </Button>
                      <Button
                        size="sm"
                        variant="ghost"
                        className="text-destructive"
                        disabled={change.isPending}
                        onClick={() =>
                          setConfirm({ action: "disconnect", id: device.id })
                        }
                      >
                        Disconnect
                      </Button>
                    </div>
                  </div>
                ))}
                <Button
                  className="mt-3"
                  variant={readers.length ? "outline" : "default"}
                  disabled={!devices.data || change.isPending}
                  onClick={() => change.mutate({ action: "create" })}
                >
                  {readers.length
                    ? "Add another reader"
                    : "Create device password"}
                </Button>
              </>
            )}
            {change.isError && (
              <p className="text-destructive" role="alert">
                Couldn’t update the device. Check the device list and try again.
              </p>
            )}
          </section>
          <section>
            <h3 className="font-semibold">
              3. Open Paper Drive on your reader
            </h3>
            <p className="text-muted-foreground">
              Save the server and open it to check access. Select an article or
              the collection to download manually.
            </p>
            {fresh && (
              <p className="mt-2 font-medium" role="status">
                {current?.lastUsedAt
                  ? "Connected · Last accessed " +
                    current.lastUsedAt.toLocaleString()
                  : "Waiting for first access…"}
              </p>
            )}
            {devices.isError ? (
              <p role="alert">
                Couldn’t check access.{" "}
                <Button
                  variant="outline"
                  onClick={() => void devices.refetch()}
                >
                  Try again
                </Button>
              </p>
            ) : (
              (fresh
                ? !current?.lastUsedAt
                : readers.some((d) => !d.lastUsedAt)) && (
                <p className="text-muted-foreground mt-2">
                  Checking automatically. If nothing changes, check Wi-Fi, the
                  URL and password, then reopen the server.
                </p>
              )
            )}
          </section>
        </div>
        <Button disabled={change.isPending} onClick={close}>
          {fresh ? "Done and hide password" : "Done"}
        </Button>
        <ConfirmDialog
          open={!!confirm}
          onOpenChange={(next) => {
            if (!next) setConfirm(null);
          }}
          destructive
          title={
            replace ? "Replace device password?" : "Disconnect this reader?"
          }
          description="The current password will stop working immediately. Your list and downloaded books will stay intact."
          confirmLabel={replace ? "Replace password" : "Disconnect"}
          onConfirm={() => {
            if (confirm) change.mutate(confirm);
          }}
        />
      </DialogContent>
    </Dialog>
  );
}
