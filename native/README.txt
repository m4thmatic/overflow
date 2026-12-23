Overflow Detour navigation bridge

The 32-bit overflow_nav_clearance.dll is loaded by LuaJIT when a workflow specifies
navmesh = 'filename.nav'. The file must be a trusted Detour MSET version 1
mesh in the workflows directory. A missing, unsupported or unreachable mesh
is reported as an error; Overflow does not fall back to straight-line movement.

The optional workflow setting navmesh_clearance specifies minimum sampled wall
clearance in world units, default 0.4 (greater than 0 and at most 10). It is
independent of a movement step's destination tolerance. Paths are inset and
checked against walls at intervals of at most 0.15 units and by segment raycast.
If the start, projected endpoint, or route is too close to a wall, the query
fails instead of using an unsafe direct route. A narrow corridor or a route
chosen by Detour may be rejected even if a different route exists; move the
character or adjust the clearance or destination and retry.
Near a waypoint, Overflow may advance to the next one early only when a fresh
navmesh query confirms that the direct segment satisfies the same checks.

The navmesh is a static approximation and may omit or misrepresent obstacles.
Sampling, steering and the character's actual collision radius are not exact.
Supervise in-game movement. Off-mesh connections are excluded.

Rebuilding requires Visual Studio 2022 x86 build tools and RecastNavigation
at commit 1078bfe346d9bb560faa748c8fde2e7aae73a3ab, and the LSB server's
src\map\navmesh\path_inset.cpp and .h. From this directory:

  .\build.ps1 -RecastRoot C:\path\to\recastnavigation -LsbRoot C:\Games\LSBserver

The script builds overflow_nav_clearance.dll and build\navprobe.exe. The latter can query
a mesh without launching the game:

  .\build\navprobe.exe ..\workflows\Purgonorgo.nav -386 -409 0 -371 -420 0 0.4

Coordinates are X Y height; the optional last argument is wall clearance.
The probe prints the projected path waypoints.
The Detour library is from https://github.com/recastnavigation/recastnavigation
and is provided under its zlib license.
The bridge also links LSB's path_inset, copyright LandSandBoat Dev Teams,
under GPL version 3 or later; its source and license notice remain in the LSB
source tree.
