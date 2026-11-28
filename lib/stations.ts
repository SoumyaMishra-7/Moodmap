import rawStations from "@/data/stations.json";
import type { Station } from "@/types/station";

export const stations = rawStations as Station[];

export function getStation(id: string): Station {
  return stations.find((station) => station.id === id) ?? stations[0];
}
