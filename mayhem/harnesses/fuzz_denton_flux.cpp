// Fuzzes DentonFluxModel's flux-table readers (electron and ion data files, whitespace-separated text
// tables) through the module's public configureDentonFiles() + Reset(). The input is split at its first
// byte-selected offset into the electron and ion file so both parsers see independent content.
#include <cstddef>
#include <cstdint>

#include "architecture/utilities/bskLogging.h"
#include "scratch_file.h"
#include "simulation/environment/dentonFluxModel/dentonFluxModel.h"

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    setDefaultLogLevel(BSK_SILENT);
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size < 2)
        return -1;
    const size_t split = 1 + (size_t)data[0] % (size - 1);
    ScratchFile e(data + 1, split - 1, ".dat");
    ScratchFile i(data + split, size - split, ".dat");
    if (!e.ok || !i.ok)
        return -1;
    DentonFluxModel mod;
    mod.bskLogger.setLogLevel(BSK_SILENT);
    mod.kpIndex = "3o"; // valid Kp index: the module requires it before reading the tables
    try {
        mod.configureDentonFiles(e.path, i.path);
        mod.Reset(0);
    } catch (const BasiliskError&) {
    }
    return 0;
}
