// Fuzzes DentonFluxModel's flux-table readers (electron and ion data files, whitespace-separated text
// tables) through the module's public configureDentonFiles() + Reset(). The input is written to one scratch
// file that is configured as both the electron and the ion table: both go through the same reader, and a valid
// table is 28*7*40*24 = 188160 numbers, far more than a byte offset could split, so the seed is one full table.
#include <cstddef>
#include <cstdint>

#include "architecture/utilities/bskLogging.h"
#include "architecture/msgPayloadDefC/SCStatesMsgPayload.h"
#include "architecture/msgPayloadDefC/SpicePlanetStateMsgPayload.h"
#include "scratch_file.h"
#include "simulation/environment/dentonFluxModel/dentonFluxModel.h"

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    setDefaultLogLevel(BSK_SILENT);
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    ScratchFile t(data, size, ".dat");
    if (!t.ok)
        return -1;
    DentonFluxModel mod;
    mod.bskLogger.setLogLevel(BSK_SILENT);
    mod.kpIndex = "3o"; // valid Kp index: the module requires it before reading the tables
    mod.numOutputEnergies = 20;
    // A spacecraft at GEO with the Sun on the +x axis, so a table that loads is also interpolated by UpdateState().
    Message<SCStatesMsgPayload> scMsg;
    Message<SpicePlanetStateMsgPayload> earthMsg, sunMsg;
    SCStatesMsgPayload sc = {};
    SpicePlanetStateMsgPayload earth = {}, sun = {};
    sc.r_BN_N[0] = 0.0;
    sc.r_BN_N[1] = 42164.0e3;
    sun.PositionVector[0] = 1.496e11;
    scMsg.write(&sc, 0, 0);
    earthMsg.write(&earth, 0, 0);
    sunMsg.write(&sun, 0, 0);
    mod.scStateInMsg.subscribeTo(&scMsg);
    mod.earthStateInMsg.subscribeTo(&earthMsg);
    mod.sunStateInMsg.subscribeTo(&sunMsg);
    try {
        mod.configureDentonFiles(t.path, t.path);
        mod.Reset(0);
        mod.UpdateState(0);
    } catch (const BasiliskError&) {
    }
    return 0;
}
