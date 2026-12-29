# Offline Crop Guard

A Project Zomboid (Build 42) multiplayer mod. Crops don't dry out, sicken, wither or rot while everyone who looks after them is offline.

## When a crop is protected

A crop is protected while none of these players are online:

- the player who planted it, and their faction
- the owner and members of the safehouse it stands in, and the owner's faction

While someone on the team is online, crops need care as in vanilla. After the first of them logs in, crops stay protected for a grace period so there is time to tend them.

While protected:

- Water, health and disease levels don't get worse, whatever the weather or season.
- Healthy, watered crops keep growing and wait at their last stage instead of rotting. They have at least 24 game hours left once protection ends.
- Crops that are too dry or sick to grow wait as they are.

Zombies, vehicles and other players can still destroy or harvest crops, and too much fertilizer still kills them.

## Crops planted before the mod was installed

They are protected if they are in a safehouse. Elsewhere they behave as in vanilla until someone waters, fertilizes or treats them by hand; that player then counts as the planter.

## Sandbox options

| Option | Default | Effect |
| --- | --- | --- |
| `OfflineCropGuard.GrowOffline` | On | When off, crops pause completely while their team is offline. |
| `OfflineCropGuard.ReturnGraceMinutes` | 30 | Real minutes that crops stay protected after the first team member logs in. |
| `OfflineCropGuard.AlwaysProtect` | Off | When on, no planted crop dies of neglect, even while its team is online. The only option that does anything in single player. |

## Installation

Copy `Workshop/OfflineCropGuard` into your `Zomboid/Workshop` folder and enable the mod (ID `OfflineCropGuard`). In multiplayer, add it to the server's mod list. It works on existing saves.

## Code

`lua/server/OfflineCropGuard.lua` wraps vanilla's `SFarmingSystem` and `SPlantGlobalObject`, so a game update that changes them may require an update here. Planters are saved in the world's global mod data under `OfflineCropGuard`.
