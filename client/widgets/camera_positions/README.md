# Camera positions (`camera_positions`)

## Purpose

Return to places on the map at once.

## Template

`camera_save_position.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt.

## Function

- Actions `camera_positions.save1` to `save10` and `recall1` to `recall10`, plus `camera_positions.start` (own start position). None has a default key, as in Zero-K; bind them in the keys window.
- Setting `save_zoom` (default on): a recall restores distance, heading and angle too, else only the point.
- Setting `recall_seconds` (0 to 1, default 0): duration of the movement; 0 jumps. Moving the camera ends it.
- A new map clears the saved positions.

## Deviation

- Positions are not kept across matches (Zero-K option, off by default).
- No jump to the last map message or own damage: the bridge reports neither.
