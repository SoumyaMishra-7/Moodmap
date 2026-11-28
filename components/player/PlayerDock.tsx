"use client";

import { useEffect, useRef, useState } from "react";
import type { Track } from "@/types/station";
import { formatTime, hasPlayableEmbed } from "@/lib/player-utils";

type PlayerDockProps = { track: Track; accent: string; onPrevious: () => void; onNext: () => void; onQueue: () => void };

export function PlayerDock({ track, accent, onPrevious, onNext, onQueue }: PlayerDockProps) {
  const iframeRef = useRef<HTMLIFrameElement>(null);
  const [playing, setPlaying] = useState(false);
  const [liked, setLiked] = useState(false);
  const [shuffle, setShuffle] = useState(false);
  const [repeat, setRepeat] = useState(false);
  const [elapsed, setElapsed] = useState(0);
  const [duration, setDuration] = useState(0);
  const playable = hasPlayableEmbed(track);
  const send = (func: string, args: number[] = []) => iframeRef.current?.contentWindow?.postMessage(JSON.stringify({ event: "command", func, args }), "https://www.youtube.com");

  useEffect(() => {
    setPlaying(false); setElapsed(0); setDuration(0);
  }, [track.id]);

  useEffect(() => {
    if (!playable) return;
    const receive = (event: MessageEvent) => {
      if (event.origin !== "https://www.youtube.com" || typeof event.data !== "string") return;
      try {
        const data = JSON.parse(event.data);
        if (data.event === "onStateChange") setPlaying(data.info === 1);
        if (data.event === "infoDelivery") {
          const info = data.info ?? {};
          if (typeof info.currentTime === "number") setElapsed(info.currentTime);
          if (typeof info.duration === "number") setDuration(info.duration);
        }
      } catch { /* Ignore unrelated postMessage payloads. */ }
    };
    window.addEventListener("message", receive);
    const poll = window.setInterval(() => { send("getCurrentTime"); send("getDuration"); }, 1000);
    return () => { window.removeEventListener("message", receive); window.clearInterval(poll); };
  }, [playable, track.id]);

  const togglePlayback = () => { if (!playable) return; send(playing ? "pauseVideo" : "playVideo"); setPlaying((value) => !value); };
  const seek = (value: number) => { setElapsed(value); send("seekTo", [value]); };
  const params = new URLSearchParams({ enablejsapi: "1", playsinline: "1", ...(track.startSeconds !== undefined ? { start: String(track.startSeconds) } : {}), ...(track.endSeconds !== undefined ? { end: String(track.endSeconds) } : {}) });

  return <>
    {playable && <aside className="video-panel" aria-label="Official YouTube video player"><iframe ref={iframeRef} title={`${track.title} by ${track.artist}`} src={`https://www.youtube.com/embed/${track.videoId}?${params}`} allow="autoplay; encrypted-media; picture-in-picture" allowFullScreen /></aside>}
    <aside className="player-dock music-player" style={{ "--accent": accent } as React.CSSProperties}>
      <section className="player-song"><div className="album-art" aria-hidden="true">♫</div><div className="track-copy"><h2>{track.title}</h2><p>{track.artist}</p></div><button className={`heart ${liked ? "liked" : ""}`} onClick={() => setLiked((value) => !value)} aria-label={liked ? "Remove from favourites" : "Save to favourites"}>♡</button></section>
      <section className="player-transport" aria-label="Playback controls"><div className="transport"><button className={shuffle ? "is-active" : ""} onClick={() => setShuffle((value) => !value)} aria-label="Toggle shuffle" aria-pressed={shuffle}>⌘</button><button onClick={onPrevious} aria-label="Previous track">◀</button><button className="play" aria-label={playing ? "Pause" : "Play"} onClick={togglePlayback} disabled={!playable}>{playing ? "Ⅱ" : "▶"}</button><button onClick={onNext} aria-label="Next track">▶</button><button className={repeat ? "is-active" : ""} onClick={() => setRepeat((value) => !value)} aria-label="Toggle repeat" aria-pressed={repeat}>↻</button></div><input className="seek" aria-label="Seek through track" type="range" min="0" max={Math.max(duration, 1)} step="0.1" value={Math.min(elapsed, Math.max(duration, 1))} style={{ "--progress": `${duration ? (elapsed / duration) * 100 : 0}%` } as React.CSSProperties} onChange={(event) => seek(Number(event.target.value))} disabled={!playable || duration === 0} /></section>
      <section className="player-tools"><div className={`visualizer ${playing ? "is-playing" : ""}`} aria-label={playing ? "Audio visualizer" : "Paused audio visualizer"}>{Array.from({ length: 20 }, (_, index) => <i key={index} style={{ "--bar": `${20 + ((index * 17) % 70)}%` } as React.CSSProperties} />)}</div><span className="track-time">{duration ? `${formatTime(elapsed)} / ${formatTime(duration)}` : "--:-- / --:--"}</span><button className="queue-button" onClick={onQueue}>☷ <span>Queue</span></button><button className="more-button" aria-label="More options">•••</button></section>
    </aside>
  </>;
}
