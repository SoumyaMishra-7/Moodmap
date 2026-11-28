import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "MoodMap Radio",
  description: "Three illustrated stations for songs, memories, and the roads between.",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return <html lang="en"><body>{children}</body></html>;
}
