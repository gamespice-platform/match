extends RefCounted

## GameSpice Match's API level. The rule for bumping it is on [GSAddonApi].
##
## LEVEL rises for anything new a game could call; OLDEST rises to LEVEL when a callable
## is removed or changes meaning.

# 1: everything before this file existed.
# 2: Gone with the move into GameSpice Sim (needs 1129): GSSpawnPoint.is_available, has_tag and mark_used.
# 3: team lists and balancing run in GameSpice Sim (needs 1130).
const LEVEL := 3
const OLDEST := 2
