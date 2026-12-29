// Fuzzes the albedo grid CSV reader (PlanetGrid::loadAlbedoGridFromCsv, used by the Albedo module) through
// its public entry point PlanetGrid::initialize(): the input is written to a scratch file, and the grid is
// configured to read it (albedoDataPath = scratch dir, albedoDataFile = file name), then built from it.
// BasiliskError is the loader's documented rejection path (bad path, empty field, bad double, ragged rows).
#include <cstddef>
#include <cstdint>
#include <string>

#include "architecture/utilities/bskLogging.h"
#include "scratch_file.h"
#include "simulation/environment/_GeneralModuleFiles/planetRadiationBase.h"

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
    const size_t slash = f.path.rfind('/');
    PlanetGrid grid;
    grid.albedoDataPath = f.path.substr(0, slash == 0 ? 1 : slash);
    grid.albedoDataFile = f.path.substr(slash + 1);
    grid.REQ_m = 6378136.6; // [m] Earth, spherical (RP_m stays -1)
    BSKLogger logger;
    logger.setLogLevel(BSK_SILENT);
    try {
        grid.initialize(logger);
    } catch (const BasiliskError&) {
    }
    return 0;
}
