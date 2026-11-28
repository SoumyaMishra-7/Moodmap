"use client";
import { useEffect, useMemo, useState } from "react";
import { PlayerDock } from "@/components/player/PlayerDock";
import { stations } from "@/lib/stations";
import { nextIndex, previousIndex } from "@/lib/player-utils";

const copy: Record<string, { kicker: string; subline: string }> = {
  "purane-nagme": { kicker: "A JOURNEY THROUGH SONGS", subline: "HINDI CLASSICS RADIO" }, safarnama: { kicker: "MILES MADE MUSICAL", subline: "ON THE ROAD RADIO" }, "baarish-ke-baad": { kicker: "AFTER THE MONSOON", subline: "INDIE • CHILL • UNWIND" },
};
export function RadioExperience() {
  const [stationIndex, setStationIndex] = useState(1), [trackIndex, setTrackIndex] = useState(0), [query, setQuery] = useState(""), [queueOpen, setQueueOpen] = useState(false), [clock, setClock] = useState("");
  const station = stations[stationIndex], track = station.tracks[trackIndex];
  useEffect(() => { const update = () => setClock(new Intl.DateTimeFormat(undefined, { hour: "2-digit", minute: "2-digit", hour12: true }).format(new Date())); update(); const timer = window.setInterval(update, 30000); return () => clearInterval(timer); }, []);
  const results = useMemo(() => { const term = query.trim().toLowerCase(); return term ? stations.flatMap((s, si) => s.tracks.map((song, ti) => ({ ...song, s, si, ti }))).filter((song) => `${song.title} ${song.artist} ${song.s.title}`.toLowerCase().includes(term)).slice(0, 5) : []; }, [query]);
  const selectStation = (index: number) => { setStationIndex(index); setTrackIndex(0); setQuery(""); };
  return <main className="experience" style={{ "--station-accent": station.accent } as React.CSSProperties}>
    <div className="scene-stack" aria-hidden="true">{stations.map((item, index) => <div key={item.id} className={`scene-art ${index === stationIndex ? "is-active" : ""}`} style={{ backgroundImage: `url(${item.artwork})` }} />)}</div><div className="scene-shade" aria-hidden="true" />
    <header className="topbar"><a className="wordmark" href="#home" aria-label="MoodMap home"><span className="wave-mark"><i/><i/><i/><i/><i/></span><span>Mood</span><b>Map</b></a><nav className="main-nav" aria-label="Primary navigation"><a className="active" href="#home">Home</a><a href="#stations">Stations</a><a href="#discover">Discover</a><a href="#about">About</a></nav><div className="header-actions"><div className="search-wrap"><span>⌕</span><input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Search songs, artists, moods..." aria-label="Search songs and artists" />{results.length > 0 && <div className="search-results">{results.map((result) => <button key={result.id} onClick={() => { setStationIndex(result.si); setTrackIndex(result.ti); setQuery(""); }}><span><b>{result.title}</b><small>{result.artist}</small></span><em>{result.s.title}</em></button>)}</div>}</div><div className="clock"><b>{clock || "--:--"}</b><small>local time</small></div><button className="avatar" aria-label="Open profile">MM</button></div></header>
    <section className="hero" id="home"><p className="eyebrow">{copy[station.id].kicker}</p><h1>{station.title}</h1><p className="hero-subtitle">{copy[station.id].subline}</p><p className="description">{station.description}</p></section>
    <nav className="station-switcher" id="stations" aria-label="Radio stations">{stations.map((item, index) => <button key={item.id} className={`station-card ${index === stationIndex ? "active" : ""}`} onClick={() => selectStation(index)}><span className="station-thumb" style={{ backgroundImage: `url(${item.artwork})` }}/><span className="station-details"><strong>{item.title}</strong><small>{copy[item.id].subline}</small></span>{index === stationIndex && <span className="equalizer" aria-label="Currently selected"><i/><i/><i/><i/></span>}</button>)}</nav>
    <section className={`queue-panel ${queueOpen ? "open" : ""}`} aria-label="Station queue"><div className="queue-heading"><span>UP NEXT</span><button onClick={() => setQueueOpen(false)} aria-label="Close queue">×</button></div><ol>{station.tracks.map((item, index) => <li key={item.id} className={index === trackIndex ? "current" : ""}><button onClick={() => setTrackIndex(index)}><span>0{index + 1}</span><span><b>{item.title}</b><small>{item.artist}</small></span><em>{index === trackIndex ? "NOW" : ""}</em></button></li>)}</ol></section>
    <PlayerDock track={track} accent={station.accent} onPrevious={() => setTrackIndex(previousIndex(trackIndex, station.tracks.length))} onNext={() => setTrackIndex(nextIndex(trackIndex, station.tracks.length))} onQueue={() => setQueueOpen((open) => !open)} />
  </main>;
}
