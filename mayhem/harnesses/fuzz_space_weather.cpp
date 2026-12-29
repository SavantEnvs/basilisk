// Fuzzes SpaceWeatherData::loadSpaceWeatherFile (CelesTrak space-weather CSV parser), then Reset/UpdateState
// on the parsed table. BasiliskError is the loader's documented rejection path for malformed files.
#include <cstddef>
#include <cstdint>

#include "architecture/utilities/bskLogging.h"
#include "scratch_file.h"
#include "simulation/environment/spaceWeatherData/spaceWeatherData.h"

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    setDefaultLogLevel(BSK_SILENT);
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    ScratchFile f(data, size, ".csv");
    if (!f.ok)
        return -1;
    SpaceWeatherData mod;
    mod.bskLogger.setLogLevel(BSK_SILENT);
    // Reset() requires a linked epoch message: a fixed, valid date inside the seed tables.
    Message<EpochMsgPayload> epochMsg;
    EpochMsgPayload epoch = {};
    epoch.year = 2026;
    epoch.month = 3;
    epoch.day = 2;
    epoch.hours = 12;
    epochMsg.write(&epoch, 0, 0);
    mod.epochInMsg.subscribeTo(&epochMsg);
    try {
        mod.loadSpaceWeatherFile(f.path);
        mod.Reset(0);
        for (uint64_t t = 0; t < 3; t++)
            mod.UpdateState(t * 86400ULL * 1000000000ULL);
    } catch (const BasiliskError&) {
    }
    return 0;
}
