-- Absolute addresses for the Steam 1.0.4.0 executable (fixed image base 0x120000).
return {
  imageBase = 0x120000,
  signature = { address = 0x00229D20, bytes = { 0x0F, 0xB6, 0x0D, 0xAA, 0xAD, 0xE3, 0x01 } },

  state = {
    gameState = 0x02064AD3,       -- 2 while in the field
    mapLoadState = 0x02ADD0D8,    -- 1 once the map is ready
    autoPause = 0x01FD4940, manualPause = 0x0209AD28,
  },

  save = {
    pointer = 0x02EBF190, party = 0x021B290C, marker = 0x05071901,
    slots = 0x5A5A, slotCount = 4, leader = 0x5AA4, records = 0x08, recordSize = 0x1C8, maxMember = 0x27,
  },

  actors = {
    poolPointer = 0x0208E688, count = 0x0208E6A0, stride = 0xF50, maxCount = 1024,
    flags = 0x00,                 -- 0x10 while the actor takes part in battle
    steered = 0x40000,            -- in flags: the player moves them, set by the game every frame
    unit = 0x10, record = 0x698, targetHandle = 0x710, action = 0x714,
    progress = 0x700,             -- 0x02 once the action has gone off
    state = 0x6B4,                -- how far the action is; 4 while it charges
    charging = 4, attack = 150,   -- values of state and action
    charge = 0x768, full = 0x76C, -- the charge so far and the one at which the action goes off, also what the gauge shows
    close = 0x6D4, middle = 0x6D8, far = 0x6DC,  -- the three distances the game works out for an action, in metres
    recordSide = 0x05, recordHp = 0x48, recordWeapon = 0x50,
  },

  unit = { kind = 0x03, actor = 0x30, generation = 0x16, position = 0xB8, model = 0xC0, modelBody = 0x138, facing = { [1] = 0x38, [3] = 0xA8 } },
  handles = { manager = 0x02098E10, stride = 0x288, gate = 0x02089340 },

  -- The bodies the game keeps from standing inside each other. After it has worked out its own pushes (hook), it moves
  -- everyone by their push, walls included. The hooked instruction calls that routine.
  bodies = { pool = 0x02B4E4C0, stride = 0x130, count = 128, solid = 0x07, weight = 0x08, width = 0xF0, depth = 0xF4,
             hook = 0x00314244, original = { 0xE8, 0x27, 0x6A, 0x0C, 0x00 } },

  -- While an action charges, this call sets the place its owner walks to, once a frame. rdi is the actor.
  walking = { hook = 0x00304CD8, original = { 0xE8, 0x33, 0x44, 0x01, 0x00 } },

  -- The game only lets the leader walk by themselves with gambits on and the stick at rest. This call asks for the gambits.
  leading = { hook = 0x00325E36, original = { 0xE8, 0x95, 0x5E, 0xFE, 0xFF } },

  -- The battle pack's equipment. `rows` holds an address: the base the game adds to it is never set.
  weapons = { descriptor = 0x02EBF0F8, count = 0x04, stride = 0x08, rows = 0x0C, rowSize = 0x34, first = 0x1000,
              category = 0x09, lastCategory = 17, reach = 0x18, distance = 0x25, ranged = 2 },
}
