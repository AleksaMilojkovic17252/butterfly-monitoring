// Working with the track and the speed. Times are milliseconds since 1970; positions are
// [latitude, longitude] as Leaflet wants them (MF-JSON has them the other way round).

import type { MovingPoint, SpeedSequence } from "./mfApi";

export type Position = [number, number];

// One stretch of the track without a gap.
export interface Piece {
  times: number[];
  positions: Position[];
}

// One speed sequence with its times already parsed.
export interface SpeedSeries {
  times: number[];
  values: number[];
}

// The loaded track of one feature.
export interface Track {
  featureId: string;
  pieces: Piece[];
  speeds: SpeedSeries[];
}

// The same bands and colours as the app (mobile/lib/features/focal_follow).
export const SPEED_BANDS = [
  { below: 0.5, label: "< 0.5", color: "#0d0887" },
  { below: 1.5, label: "0.5–1.5", color: "#9c179e" },
  { below: 3, label: "1.5–3", color: "#ed7953" },
  { below: Infinity, label: "> 3", color: "#f7c31f" },
];

// For a segment with no speed value.
const NO_SPEED_COLOR = "#555555";

// One piece per MovingPoint, so that nothing is drawn across a gap.
export function toPieces(sequences: MovingPoint[]): Piece[] {
  return sequences.map((s) => ({
    times: s.datetimes.map((t) => Date.parse(t)),
    positions: s.coordinates.map(([lon, lat]): Position => [lat, lon]),
  }));
}

// Done once when a track loads: playing asks for the speed on every frame.
export function toSpeeds(sequences: SpeedSequence[]): SpeedSeries[] {
  return sequences.map((s) => ({
    times: s.datetimes.map((t) => Date.parse(t)),
    values: s.values,
  }));
}

// The speed series is a Step: the value at a time is the last one given at or before it.
export function speedAt(speeds: SpeedSeries[], time: number): number | null {
  for (const { times, values } of speeds) {
    if (time < times[0] || time > times[times.length - 1]) continue;
    // Binary search for the last instant at or before the time.
    let low = 0;
    let high = times.length - 1;
    while (low < high) {
      const middle = Math.ceil((low + high) / 2);
      if (times[middle] <= time) low = middle;
      else high = middle - 1;
    }
    return values[low];
  }
  return null;
}

export function speedColor(speed: number | null) {
  if (speed === null) return NO_SPEED_COLOR;
  return SPEED_BANDS.find((band) => speed < band.below)?.color ?? NO_SPEED_COLOR;
}

// The segments of the track with their colour: the speed at the start of each.
export function toSegments(pieces: Piece[], speeds: SpeedSeries[]) {
  return pieces.flatMap((piece) =>
    piece.positions.slice(1).map((end, i) => ({
      positions: [piece.positions[i], end] as Position[],
      color: speedColor(speedAt(speeds, piece.times[i])),
    })),
  );
}

// Linear interpolation inside a piece; null in a gap.
export function positionAt(pieces: Piece[], time: number): Position | null {
  for (const { times, positions } of pieces) {
    if (time < times[0] || time > times[times.length - 1]) continue;
    const i = times.findIndex((t) => t >= time);
    if (i === 0) return positions[0];
    const share = (time - times[i - 1]) / (times[i] - times[i - 1]);
    const [lat1, lon1] = positions[i - 1];
    const [lat2, lon2] = positions[i];
    return [lat1 + (lat2 - lat1) * share, lon1 + (lon2 - lon1) * share];
  }
  return null;
}
