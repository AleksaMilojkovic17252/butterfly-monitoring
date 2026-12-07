import { useEffect, useMemo } from "react";
import { CircleMarker, MapContainer, Polyline, TileLayer, useMap } from "react-leaflet";
import { positionAt, SPEED_BANDS, toSegments } from "./track";
import type { Track } from "./track";

// Moves the map to a newly loaded track.
function FitTrack({ track }: { track: Track | null }) {
  const map = useMap();
  useEffect(() => {
    const positions = track?.pieces.flatMap((p) => p.positions) ?? [];
    if (positions.length) map.fitBounds(positions, { padding: [40, 40], maxZoom: 19 });
  }, [map, track]);
  return null;
}

export default function TrackMap({ track, time }: { track: Track | null; time: number }) {
  const here = track ? positionAt(track.pieces, time) : null;
  // Made once per track: the time changes on every frame while playing.
  const lines = useMemo(
    () =>
      track &&
      toSegments(track.pieces, track.speeds).map((segment, i) => (
        <Polyline
          key={`${track.featureId}-${i}`}
          positions={segment.positions}
          pathOptions={{ color: segment.color, weight: 5 }}
        />
      )),
    [track],
  );
  return (
    <div className="map">
      <MapContainer center={[44, 21]} zoom={7} maxZoom={22}>
        <TileLayer
          url="https://tile.openstreetmap.org/{z}/{x}/{y}.png"
          attribution="&copy; OpenStreetMap contributors"
          maxNativeZoom={19}
          maxZoom={22}
        />
        <FitTrack track={track} />
        {lines}
        {here && (
          <CircleMarker
            center={here}
            radius={8}
            pathOptions={{ color: "#ffffff", weight: 3, fillColor: "#000000", fillOpacity: 1 }}
          />
        )}
      </MapContainer>
      <div className="legend">
        Speed, m/s
        {SPEED_BANDS.map((band) => (
          <div key={band.label}>
            <span style={{ background: band.color }} />
            {band.label}
          </div>
        ))}
      </div>
    </div>
  );
}
