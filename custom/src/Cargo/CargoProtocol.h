#pragma once

/// \file CargoProtocol.h
/// \brief MAVLink used by the cargo profile. Full description: docs/PROTOKOL_FC.md (Cargo).
///
/// Standard ArduPilot, no script needed:
///   FC -> GCS : WINCH_STATUS (#9005) when a winch is configured (WINCH_TYPE)
///   GCS -> FC : COMMAND_LONG MAV_CMD_DO_GRIPPER (211), MAV_CMD_DO_WINCH (42600)
/// Optional Lua script (load cell, hook sensor, delivery state):
///   FC -> GCS : NAMED_VALUE_FLOAT names below, 1-5 Hz

namespace CargoProtocol {

inline constexpr const char *kNameState = "CG_STATE";   ///< State enum below
inline constexpr const char *kNameMass  = "CG_MASS";    ///< Payload mass from load cell [kg], -1 = unknown
inline constexpr const char *kNameHook  = "CG_HOOK";    ///< Hook / gripper sensor: 1 = payload attached, 0 = empty

enum State {
    StateIdle      = 0,   ///< No delivery running
    StateLoaded    = 1,   ///< Payload attached, ready
    StateEnroute   = 2,   ///< Flying to the drop point
    StateAtDrop    = 3,   ///< Over the drop point
    StateLowering  = 4,   ///< Winch lowering / descending to place
    StateReleased  = 5,   ///< Payload released
    StateWinding   = 6,   ///< Winding the line back
    StateReturning = 7,
    StateDone      = 8,
    StateFault     = 9,   ///< e.g. line tension too high, hook did not open
    StateCount
};

inline constexpr int kTelemetryTimeoutMs = 5000;   ///< WINCH_STATUS is sent at a low rate

} // namespace CargoProtocol
