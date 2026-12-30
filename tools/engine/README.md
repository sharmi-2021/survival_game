# Browser engine patch

The game runs on any unmodified Godot 4.7.2. The browser build we share uses export
templates built with `web-lazy-shaders.patch`.

Stock Godot prepares four graphics programs for every shader the first time it is
used, even if three are never drawn with. In a browser each one blocks the page.
The patch prepares a program only when something is drawn with it. Loading the forest
went from 90 programs to 35.

To rebuild the template: apply the patch to the `4.7.2-stable` source and run
`scons platform=web target=template_release threads=no optimize=size`.

Rooms need the modules `multiplayer`, `webrtc` and `websocket`, so do not switch those off to make it smaller.
