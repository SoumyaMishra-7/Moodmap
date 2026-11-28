export type EmbedTestStatus = "unverified" | "verified" | "blocked" | "removed";

export interface Track {
  id: string;
  title: string;
  artist: string;
  videoId: string;
  sourceType: "YouTube";
  startSeconds?: number;
  endSeconds?: number;
  embedTestStatus: EmbedTestStatus;
}

export interface Station {
  id: string;
  title: string;
  subtitle: string;
  description: string;
  artwork: string;
  accent: string;
  tracks: Track[];
}
