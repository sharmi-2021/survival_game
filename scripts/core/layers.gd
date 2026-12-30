class_name Layers
## Physics layers. Keep in step with Project Settings > Layer Names > 3D Physics.

const WORLD := 1 << 0    ## Ground, trees, rocks: blocks players and the camera.
const PLAYERS := 1 << 1
const WALLS := 1 << 2    ## Map edge: blocks players, not the camera.
