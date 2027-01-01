"use client";
import { useContext, useEffect, useRef, useState, useMemo } from "react";
import {
  X,
  Paperclip,
  Search,
  Maximize2,
  Minimize2,
  ChevronUp,
  ChevronDown,
} from "lucide-react";
import { GeneralContext } from "../(protected)/contexts/general-context";
import { api } from "~/trpc/react";
import { useSession } from "~/lib/auth-client";
import { useSaveDestination } from "~/lib/save-destination";
import { inspectDraft } from "~/lib/reading-room";
import { toast } from "~/hooks/use-toast";
import type { ArticleSaveDestination } from "~/schemas/article";
import { importReading } from "~/lib/import-reading";

export function Capture() {
  const { isAddFormOpen: open, setIsAddFormOpen: show } =
    useContext(GeneralContext);
  const dialog = useRef<HTMLDialogElement>(null);
  const area = useRef<HTMLTextAreaElement>(null);
  const file = useRef<HTMLInputElement>(null);
  const [text, setText] = useState("");
  const [title, setTitle] = useState("");
  const [author, setAuthor] = useState("");
  const [tags, setTags] = useState("");
  const [folder, setFolder] = useState("");
  const [error, setError] = useState("");
  const [details, setDetails] = useState(false);
  const [expanded, setExpanded] = useState<boolean>();
  const [finding, setFinding] = useState(false);
  const [query, setQuery] = useState("");
  const [hit, setHit] = useState(0);
  const [busy, setBusy] = useState(false);
  const [view, setView] = useState({ start: 0, height: 100 });
  const { data: session } = useSession();
  const { destination } = useSaveDestination(session?.user.id);
  const [place, setPlace] = useState<ArticleSaveDestination>();
  const utils = api.useUtils();
  const link = api.article.create.useMutation(),
    pasted = api.article.createFromText.useMutation();
  const folders = api.folder.getAll.useQuery(undefined, {
    enabled: open && details,
  });
  const draft = useMemo(() => inspectDraft(text), [text]);
  const big = expanded ?? draft.large;
  const lines = useMemo(
    () =>
      Array.from(text.matchAll(/^\S.*$/gm), (m) => ({
        at: m.index,
        label: m[0].slice(0, 55),
      })),
    [text],
  );
  const matches = useMemo(
    () =>
      query
        ? Array.from(
            text.matchAll(
              new RegExp(query.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "giu"),
            ),
            (m) => m.index,
          )
        : [],
    [text, query],
  );
  function measure() {
    const el = area.current;
    if (el)
      setView({
        start: (100 * el.scrollTop) / el.scrollHeight,
        height: (100 * el.clientHeight) / el.scrollHeight,
      });
  }
  useEffect(() => {
    const el = area.current;
    if (!el || !open) return;
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    measure();
    return () => observer.disconnect();
  }, [open, text]);
  useEffect(() => {
    if (open) {
      dialog.current?.showModal();
      area.current?.focus();
    } else dialog.current?.close();
  }, [open]);
  function change(value: string) {
    setText(value);
    setError("");
    setHit(0);
    if (!value) {
      setExpanded(undefined);
      setFinding(false);
      setQuery("");
    }
  }
  async function load(f?: File) {
    if (!f || busy) return;
    show(true);
    if (text.trim()) {
      setError("Clear or save this draft before importing a file.");
      return;
    }
    setBusy(true);
    try {
      const body = await importReading(f);
      if (!body.trim()) throw new Error("No readable text found in this file.");
      change(body);
      setTitle(f.name.replace(/\.[^.]+$/, ""));
      setDetails(true);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not read file.");
    } finally {
      setBusy(false);
    }
  }
  useEffect(() => {
    function paste(e: ClipboardEvent) {
      if (
        busy ||
        (e.target instanceof Element &&
          e.target.closest("input,textarea,[contenteditable=true]")) ||
        document.querySelector(
          '[role="dialog"]:not([aria-modal="false"]),dialog[open]',
        )
      )
        return;
      const value = e.clipboardData?.getData("text/plain");
      if (!value) return;
      e.preventDefault();
      show(true);
      if (!text) change(value);
      else
        setError(
          "Your previous draft is still here. Save or clear it before pasting.",
        );
    }
    document.addEventListener("paste", paste);
    return () => document.removeEventListener("paste", paste);
  }, [busy, text, show]);
  function jump(start: number, length = 0, focus = true) {
    const el = area.current;
    if (!el) return;
    const mirror = document.createElement("div");
    const css = getComputedStyle(el);
    Object.assign(mirror.style, {
      position: "fixed",
      visibility: "hidden",
      whiteSpace: "pre-wrap",
      overflowWrap: "break-word",
      width: el.clientWidth + "px",
      font: css.font,
      lineHeight: css.lineHeight,
      padding: css.padding,
      boxSizing: "border-box",
    });
    mirror.textContent = text.slice(0, start) + "\u200b";
    document.body.append(mirror);
    if (focus) el.focus();
    el.setSelectionRange(start, start + length);
    el.scrollTop =
      start === text.length
        ? el.scrollHeight
        : mirror.offsetHeight - el.clientHeight * 0.32;
    mirror.remove();
  }
  function find(i: number) {
    if (!matches.length) return;
    const next = (i + matches.length) % matches.length;
    setHit(next);
    jump(matches[next]!, query.length, false);
  }
  async function submit() {
    if (!text.trim() || busy || draft.error) return;
    const parsed = [
      ...new Set(
        tags
          .split(",")
          .map((t) => t.trim().replace(/^#/, ""))
          .filter(Boolean),
      ),
    ];
    if (parsed.length > 20 || parsed.some((t) => t.length > 50)) {
      setError("Use up to 20 tags, each at most 50 characters.");
      return;
    }
    setBusy(true);
    setError("");
    const input = {
      destination: place ?? destination,
      author: author.trim() || undefined,
      tags: parsed,
      folderId: folder || undefined,
    };
    try {
      if (draft.url) await link.mutateAsync({ ...input, url: draft.url });
      else {
        const content = text
          .trim()
          .split(/\n+/)
          .map(
            (line) =>
              "<p>" +
              line
                .replaceAll("&", "&amp;")
                .replaceAll("<", "&lt;")
                .replaceAll(">", "&gt;") +
              "</p>",
          )
          .join("");
        await pasted.mutateAsync({
          ...input,
          title: title.trim() || text.trim().split("\n")[0]!.slice(0, 100),
          content,
        });
      }
      change("");
      setTitle("");
      setAuthor("");
      setTags("");
      setFolder("");
      setDetails(false);
      setPlace(undefined);
      show(false);
      toast({
        title:
          input.destination === "archive"
            ? "Saved to Archive"
            : "Saved to Queue",
      });
      void utils.article.invalidate();
    } catch (err) {
      setError(
        err instanceof Error ? err.message : "Unable to save. Try again.",
      );
    } finally {
      setBusy(false);
    }
  }
  return (
    <dialog
      className={"capture " + (big ? "expanded" : "")}
      ref={dialog}
      aria-label="Save for later"
      onDragOver={(e) => e.preventDefault()}
      onDrop={(e) => {
        e.preventDefault();
        void load(e.dataTransfer.files[0]);
      }}
      onCancel={(e) => {
        e.preventDefault();
        if (finding) setFinding(false);
        else if (!busy) show(false);
      }}
      onKeyDown={(e) => {
        if (e.nativeEvent.isComposing) return;
        const mod = e.metaKey || e.ctrlKey;
        if (mod && e.key === "f" && big) {
          e.preventDefault();
          setFinding(true);
        }
        if (
          e.key === "Enter" &&
          (mod || (draft.url && e.target === area.current && !e.shiftKey))
        ) {
          e.preventDefault();
          void submit();
        }
      }}
    >
      <fieldset disabled={busy}>
        <div className="capture-head">
          <span>
            {draft.url
              ? new URL(draft.url).hostname
              : draft.words
                ? draft.words.toLocaleString() +
                  " words · " +
                  Math.ceil(draft.words / 210) +
                  " min read"
                : "Save for later"}
          </span>
          {big && (
            <>
              <button
                aria-label="Find in draft"
                onClick={() => setFinding(!finding)}
              >
                <Search />
              </button>
              <select
                aria-label="Jump to"
                value=""
                onChange={(e) => jump(Number(e.target.value))}
              >
                <option disabled value="">
                  Jump to
                </option>
                <option value="0">Beginning</option>
                {lines
                  .filter(
                    (_, i) =>
                      i > 0 &&
                      i % Math.max(1, Math.ceil(lines.length / 35)) === 0,
                  )
                  .map((l) => (
                    <option key={l.at} value={l.at}>
                      {l.label}
                    </option>
                  ))}
                <option value={text.length}>End</option>
              </select>
            </>
          )}
          <button
            aria-label={big ? "Compact editor" : "Expand editor"}
            onClick={() => {
              setExpanded(!big);
              setFinding(false);
            }}
          >
            {big ? <Minimize2 /> : <Maximize2 />}
          </button>
          <button aria-label="Close and keep draft" onClick={() => show(false)}>
            <X />
          </button>
        </div>
        {finding && big && (
          <div className="capture-head">
            <input
              autoFocus
              placeholder="Find in draft"
              value={query}
              onChange={(e) => {
                setQuery(e.target.value);
                setHit(0);
              }}
              onKeyDown={(e) => {
                if (e.key === "Enter" && !e.metaKey && !e.ctrlKey) {
                  e.preventDefault();
                  find(e.shiftKey ? hit - 1 : hit + 1);
                }
              }}
            />
            {matches.length ? hit + 1 : 0}/{matches.length}
            <button aria-label="Previous match" onClick={() => find(hit - 1)}>
              <ChevronUp />
            </button>
            <button aria-label="Next match" onClick={() => find(hit + 1)}>
              <ChevronDown />
            </button>
            <button
              aria-label="Close search"
              onClick={() => {
                setFinding(false);
                if (matches.length) jump(matches[hit]!, query.length);
              }}
            >
              <X />
            </button>
          </div>
        )}
        <div className="draft-body">
          <textarea
            aria-label="Link or text"
            ref={area}
            value={text}
            placeholder="Paste a link or write something…"
            onScroll={measure}
            onChange={(e) => change(e.target.value)}
            onPaste={() => {
              if (!text)
                requestAnimationFrame(() => {
                  area.current?.setSelectionRange(0, 0);
                  if (area.current) area.current.scrollTop = 0;
                });
            }}
          />
          {big && (
            <div
              className="draft-map"
              aria-hidden="true"
              onPointerDown={(e) => {
                e.currentTarget.setPointerCapture(e.pointerId);
                scrub(e);
              }}
              onPointerMove={(e) => {
                if (e.currentTarget.hasPointerCapture(e.pointerId)) scrub(e);
              }}
            >
              {Array.from({ length: 90 }, (_, i) => (
                <i
                  key={i}
                  style={{
                    width:
                      Math.min(
                        100,
                        (text
                          .slice(
                            Math.floor((text.length * i) / 90),
                            Math.floor((text.length * i) / 90) + 50,
                          )
                          .split("\n", 1)[0]?.length ?? 0) * 2,
                      ) + "%",
                  }}
                />
              ))}
              <b style={{ top: view.start + "%", height: view.height + "%" }} />
            </div>
          )}
        </div>
        {details && (
          <div className="capture-details">
            {!draft.url && (
              <input
                aria-label="Article title"
                placeholder="Title (defaults to first line)"
                maxLength={500}
                value={title}
                onChange={(e) => setTitle(e.target.value)}
              />
            )}
            <input
              aria-label="Author"
              placeholder="Author"
              maxLength={200}
              value={author}
              onChange={(e) => setAuthor(e.target.value)}
            />
            <input
              aria-label="Tags"
              placeholder="Tags, comma separated"
              value={tags}
              onChange={(e) => setTags(e.target.value)}
            />
            <select
              aria-label="Folder"
              value={folder}
              onChange={(e) => setFolder(e.target.value)}
            >
              <option value="">No folder</option>
              {folders.data?.map((f) => (
                <option value={f.id} key={f.id}>
                  {f.name}
                </option>
              ))}
            </select>
          </div>
        )}
        {(error || draft.error) && <p role="alert">{error || draft.error}</p>}
        <div className="capture-foot">
          <input
            hidden
            type="file"
            ref={file}
            accept=".epub,.pdf,.md,.markdown,.txt"
            onChange={(e) => {
              void load(e.target.files?.[0]);
              e.target.value = "";
            }}
          />
          <button onClick={() => file.current?.click()}>
            <Paperclip />
            File
          </button>
          <button aria-expanded={details} onClick={() => setDetails(!details)}>
            Details
          </button>
          <select
            aria-label="Queue position"
            value={place ?? destination}
            onChange={(e) => setPlace(e.target.value as ArticleSaveDestination)}
          >
            <option value="top">↑ Top</option>
            <option value="bottom">↓ Bottom</option>
            <option value="archive">Archive</option>
          </select>
          <button
            className="room-primary"
            disabled={busy || !text.trim() || !!draft.error}
            onClick={() => void submit()}
          >
            {busy ? "Working…" : "Save"}
          </button>
        </div>
        {!big && (
          <small>
            Drop a TXT, Markdown, EPUB or PDF file to import its text.
          </small>
        )}
      </fieldset>
    </dialog>
  );
  function scrub(e: React.PointerEvent<HTMLDivElement>) {
    const el = area.current;
    if (el)
      el.scrollTop =
        ((e.clientY - e.currentTarget.getBoundingClientRect().top) /
          e.currentTarget.clientHeight) *
          el.scrollHeight -
        el.clientHeight / 2;
  }
}
