# NPC Roam Routes

A standalone Garry's Mod addon that lets you create persistent NPC walking routes with the Tool Gun.

## Features

- Works with standard spawned `npc_*` entities, including NPCs created by common spawn menus and scripted spawners.
- NPCs automatically select the route whose first waypoint is closest to their spawn position.
- Manually assign any NPC to a selected route with the Tool Gun.
- Routes can contain as many waypoints as needed and loop back to the beginning.
- Routes are saved per map in the server's data folder.
- Waypoints are drawn in-world while using the route editor.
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

## Navigation requirements

NPC movement uses Garry's Mod's built-in navigation and forced-go schedules. The map must have a valid NPC navmesh/navigation data, and the selected waypoints must be reachable by the NPC's hull and movement capabilities. A route cannot make an NPC walk through walls, across gaps, or through areas that its navigation system cannot traverse.

If an NPC does not move, check that:
- The map has a valid navmesh (for example, use `nav_edit 1` to inspect it where supported).
- The waypoint positions are on walkable ground.
- The NPC is alive and can use normal navigation.
- The route contains at least one waypoint.

## Compatibility notes

This targets standard Source-engine NPC entities (`IsNPC()`). It does not directly control NextBot entities or custom scripted actors that are not Garry's Mod NPC entities. Those systems use different movement APIs and need a separate adapter.

## Data and performance

The server owns route editing and NPC movement. Clients receive route data for visualization. NPC movement is checked on a lightweight half-second timer; the addon does not create a Think hook for every NPC.
