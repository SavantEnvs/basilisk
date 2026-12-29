// Fuzzes WaypointReference's attitude-waypoint data-file reader (delimited text: time + MRP/EP/quaternion
// + rates/accelerations). The first input byte picks the attitude format, header-line count and the
// reference-frame flag (all documented module settings); the rest is the file.
#include <cstddef>
#include <cstdint>
#include <stdexcept>

#include "architecture/utilities/bskLogging.h"
#include "fswAlgorithms/attGuidance/waypointReference/waypointReference.h"
#include "scratch_file.h"

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    setDefaultLogLevel(BSK_SILENT);
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size < 1)
        return -1;
    const uint8_t cfg = data[0];
    ScratchFile f(data + 1, size - 1, ".csv");
    if (!f.ok)
        return -1;
    WaypointReference mod;
    mod.bskLogger.setLogLevel(BSK_SILENT);
    mod.dataFileName = f.path;
    mod.attitudeType = cfg % 3;
    mod.headerLines = (cfg >> 2) % 4;
    mod.useReferenceFrame = (cfg >> 4) & 1;
    mod.delimiter = ((cfg >> 5) & 1) ? " " : ",";
    try {
        mod.Reset(0);
        for (uint64_t t = 0; t < 6; t++)
            mod.UpdateState(t * 500000000ULL);
    } catch (const BasiliskError&) {
        // documented rejection path for malformed files
    } catch (const std::invalid_argument&) {
        // pullScalar uses std::stod on each field: a non-numeric field throws this, which a caller
        // reading a data file is expected to handle (reported as an upstream finding, not a crash)
    } catch (const std::out_of_range&) {
        // std::stod on a field that overflows a double
    }
    return 0;
}
