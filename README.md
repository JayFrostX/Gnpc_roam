# NPC Roam Routes

A standalone Garry's Mod addon that lets you create persistent NPC walking routes with the Tool Gun.

## Features

- Works with standard spawned `npc_*` entities, including NPCs created by common spawn menus and scripted spawners.
- NPCs automatically select the route whose first waypoint is closest to their spawn position.
- Manually assign any NPC to a selected route with the Tool Gun.
- Routes can contain as many waypoints as needed and loop back to the beginning.
- Routes are saved per map in the server's data folder.
- Waypoints are snapped to ground and drawn in-world while using the route editor.
- Assigned routes use direct, collision-checked movement and do not require a navmesh.
- NPCs follow waypoint order and loop back to the first point.
- Right-click an NPC to stop its roaming behavior.

## Installation

1. Download or clone this repository.
2. Place the addon folder in `garrysmod/addons/npc_roam_routes/`.
3. Restart the server or reload the map.

The addon creates route data under:

`garrysmod/data/npc_roam/<mapname>.json`

Back up this file if you want to preserve routes between server installations.

## Using the Tool Gun

Open the Tool Gun and select **NPCs → NPC Roam Routes**.

1. Enter a route name in the tool panel. Use the same name to keep editing that route.
2. Left-click the ground to add waypoints in walking order.
3. Left-click an NPC to assign it to the selected route.
4. Right-click near a waypoint to remove the closest waypoint from that route.
5. Right-click an NPC to stop that NPC from roaming.
6. Press Reload to see how many waypoints are in the selected route.

Routes are map-specific. For example, a route named `town_patrol` on one map does not affect a route with the same name on another map.

## Movement and map requirements

Assigned route movement does **not** use a navmesh or node graph. The addon moves NPCs directly between the saved ground waypoints and uses NPC-sized collision traces to prevent them from passing through solid map geometry.

For the most reliable path:
- Place waypoints in the exact order the NPC should walk.
- Put points on floors or other walkable surfaces; the tool snaps clicks down to the ground.
- Add extra points around corners, doorways, stairs, and obstacles.
- NPCs stop when a solid obstacle blocks the segment. They do not automatically find a detour, so add waypoints around the obstruction.

This is direct point-to-point movement, not full pathfinding. It can run on maps such as Bigcity without a navmesh, but it cannot invent a route around walls or gaps.

Unassigned NPCs still use their normal idle-wander schedule where supported; reliable custom paths are made by assigning a route.

## Compatibility notes

This targets standard Source-engine NPC entities (`IsNPC()`). It does not directly control NextBot entities or custom scripted actors that are not Garry's Mod NPC entities. Those systems use different movement APIs and need a separate adapter.

## Data and performance

The server owns route editing and NPC movement. Clients receive route data for visualization. Route movement is updated at 20 Hz for smoother, controlled movement; the addon uses one shared server timer rather than a Think hook for every NPC.
