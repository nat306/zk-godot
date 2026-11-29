# Camera movement (`camera_motion`)

## Purpose

Set how soft the camera moves and offer scrolling with the middle button.

## Template

`camera_smoothcam.lua` and `camera_smooth_move.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt.

## Function

- Setting `smoothness` (0 to 1 second, default 0.3 as in Zero-K): time until a movement, zoom or turn has settled, independent of the frame rate; 0 follows at once.
- Setting `middle_scroll` (default off): holding the middle button puts the pointer on the screen centre; the camera moves towards the pointer, the farther the faster (25 elmos per second and pixel), until the release. The pointer is hidden; a line from the anchor to the pointer shows the direction. Off: the middle button drags the map.

## Deviation

- No tilt strength (`tiltZoom`, off in Zero-K): the client's camera angle already follows the zoom.
- Where the system cannot move the pointer, the point of the press is the anchor.
