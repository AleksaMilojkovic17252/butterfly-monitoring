import { useEffect, useState } from "react";
import type { Dispatch, SetStateAction } from "react";
import { FaPause, FaPlay } from "react-icons/fa6";
import { positionAt, speedAt } from "./track";
import type { Track } from "./track";

interface Props {
  track: Track | null;
  time: number;
  onChange: Dispatch<SetStateAction<number>>;
}

// How many seconds of the track pass in one second of playing.
const PLAYBACK_SPEED = 10;

// The play/pause button and the time slider, from the first instant of the track to the last.
export default function TrackSlider({ track, time, onChange }: Props) {
  const [playing, setPlaying] = useState(false);
  const first = track?.pieces[0]?.times[0] ?? 0;
  const last = track?.pieces.at(-1)?.times.at(-1) ?? 0;

  // While playing, every frame moves the time on. A gap is played through, without a marker.
  useEffect(() => {
    if (!playing) return undefined;
    let previous = performance.now();
    let frame = requestAnimationFrame(function tick(now) {
      // Never negative: the first frame can be stamped before `previous`.
      const step = Math.max(now - previous, 0) * PLAYBACK_SPEED;
      previous = now;
      onChange((t) => Math.min(t + step, last));
      frame = requestAnimationFrame(tick);
    });
    return () => cancelAnimationFrame(frame);
  }, [playing, last, onChange]);

  // Stops at the end.
  useEffect(() => {
    if (playing && time >= last) setPlaying(false);
  }, [playing, time, last]);

  function togglePlay() {
    // At the end, play starts over.
    if (!playing && time >= last) onChange(first);
    setPlaying(!playing);
  }

  if (!track) return <div className="slider">Choose a feature.</div>;
  if (!track.pieces.length) return <div className="slider">This feature has no track.</div>;

  const speed = speedAt(track.speeds, time);
  const inGap = positionAt(track.pieces, time) === null;

  return (
    <div className="slider">
      <button
        className="play"
        onClick={togglePlay}
        title={playing ? "Pause" : `Play (${PLAYBACK_SPEED}× real time)`}
        aria-label={playing ? "Pause" : "Play"}
      >
        {playing ? <FaPause /> : <FaPlay />}
      </button>
      <input
        type="range"
        min={first}
        max={last}
        step="any"
        value={time}
        onChange={(e) => onChange(Number(e.target.value))}
      />
      <span>
        {new Date(time).toLocaleTimeString()}
        {" · "}
        {inGap ? "No position (gap)" : speed === null ? "–" : `${speed.toFixed(1)} m/s`}
      </span>
    </div>
  );
}
