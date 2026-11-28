import type { Track } from "@/types/station";

export function nextIndex(index: number, length: number): number {
  return length === 0 ? 0 : (index + 1) % length;
}

export function previousIndex(index: number, length: number): number {
  return length === 0 ? 0 : (index - 1 + length) % length;
}

export function formatTime(seconds: number): string {
  if (!Number.isFinite(seconds) || seconds < 0) return "0:00";
  const minutes = Math.floor(seconds / 60);
  return `${minutes}:${Math.floor(seconds % 60).toString().padStart(2, "0")}`;
}

export function hasPlayableEmbed(track: Track): boolean {
  return Boolean(track.videoId) && track.embedTestStatus !== "blocked" && track.embedTestStatus !== "removed";
}
