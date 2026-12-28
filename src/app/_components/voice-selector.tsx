"use client";

import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "~/components/ui/select";
import { TTS_VOICE_OPTIONS } from "~/lib/tts-voices";

interface VoiceSelectorProps {
  value: string;
  onValueChange: (value: string) => void;
  disabled?: boolean;
  triggerClassName?: string;
}

/**
 * Shared voice selector dropdown component
 * Used in preferences page and audio player
 */
export function VoiceSelector({
  value,
  onValueChange,
  disabled = false,
  triggerClassName = "w-[200px] border-rule bg-background",
}: VoiceSelectorProps) {
  return (
    <Select value={value} onValueChange={onValueChange} disabled={disabled}>
      <SelectTrigger aria-label="Voice" className={triggerClassName}>
        <SelectValue placeholder="Select a voice" />
      </SelectTrigger>
      <SelectContent className="max-h-80 overflow-y-auto">
        {/* Chirp 3 HD voices - 8x price (recommended default) */}
        <div className="px-2 py-1.5">
          <div className="flex items-center gap-2">
            <span className="text-foreground-soft text-xs font-semibold">
              Chirp 3 HD
            </span>
            <span className="rounded bg-emerald-900/60 px-1.5 py-0.5 text-[10px] font-medium text-emerald-300">
              Recommended
            </span>
          </div>
          <div className="text-muted-foreground text-[10px]">
            Natural narration • 8x usage • Paragraph pauses
          </div>
        </div>
        {TTS_VOICE_OPTIONS.filter((v) => v.tier === "chirp3").map((voice) => (
          <SelectItem key={voice.name} value={voice.name}>
            <div className="flex w-full items-center justify-between gap-3">
              <span>{voice.label}</span>
              <span className="text-muted-foreground text-xs">
                {voice.description}
              </span>
            </div>
          </SelectItem>
        ))}

        {/* Standard voices - 1x price */}
        <div className="px-2 py-1.5">
          <div className="text-foreground-soft text-xs font-semibold">
            Standard
          </div>
          <div className="text-muted-foreground text-[10px]">
            Basic quality • 1x usage • Best value
          </div>
        </div>
        {TTS_VOICE_OPTIONS.filter((v) => v.tier === "standard").map((voice) => (
          <SelectItem key={voice.name} value={voice.name}>
            <div className="flex w-full items-center justify-between gap-3">
              <span>{voice.label}</span>
              <span className="text-muted-foreground text-xs">
                {voice.description}
              </span>
            </div>
          </SelectItem>
        ))}

        {/* WaveNet voices - 4x price */}
        <div className="border-rule mt-2 border-t px-2 py-1.5">
          <div className="text-foreground-soft text-xs font-semibold">
            WaveNet
          </div>
          <div className="text-muted-foreground text-[10px]">
            Neural network • 4x usage • Natural sounding
          </div>
        </div>
        {TTS_VOICE_OPTIONS.filter((v) => v.tier === "wavenet").map((voice) => (
          <SelectItem key={voice.name} value={voice.name}>
            <div className="flex w-full items-center justify-between gap-3">
              <span>{voice.label}</span>
              <span className="text-muted-foreground text-xs">
                {voice.description}
              </span>
            </div>
          </SelectItem>
        ))}

        {/* Neural2 voices - 4x price */}
        <div className="border-rule mt-2 border-t px-2 py-1.5">
          <div className="text-foreground-soft text-xs font-semibold">
            Neural2
          </div>
          <div className="text-muted-foreground text-[10px]">
            Latest AI • 4x usage • Most natural & expressive
          </div>
        </div>
        {TTS_VOICE_OPTIONS.filter((v) => v.tier === "neural2").map((voice) => (
          <SelectItem key={voice.name} value={voice.name}>
            <div className="flex w-full items-center justify-between gap-3">
              <span>{voice.label}</span>
              <span className="text-muted-foreground text-xs">
                {voice.description}
              </span>
            </div>
          </SelectItem>
        ))}

        {/* Studio voices - 16x price */}
        <div className="border-rule mt-2 border-t px-2 py-1.5">
          <div className="text-foreground-soft text-xs font-semibold">
            Studio
          </div>
          <div className="text-muted-foreground text-[10px]">
            Professional • 16x usage • Highest quality
          </div>
        </div>
        {TTS_VOICE_OPTIONS.filter((v) => v.tier === "studio").map((voice) => (
          <SelectItem key={voice.name} value={voice.name}>
            <div className="flex w-full items-center justify-between gap-3">
              <span>{voice.label}</span>
              <span className="text-muted-foreground text-xs">
                {voice.description}
              </span>
            </div>
          </SelectItem>
        ))}
      </SelectContent>
    </Select>
  );
}
