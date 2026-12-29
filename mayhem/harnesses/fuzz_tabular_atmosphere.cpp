// Fuzzes TabularAtmosphere through its public API, as a simulation sets it up: the altitude / density /
// temperature tables (std::vectors, filled from the input as doubles) are assigned, one spacecraft state
// message is linked, then Reset() validates the tables and UpdateState() interpolates in them.
// BasiliskError is the module's documented rejection path (bad table lengths, empty tables).
#include <cstddef>
#include <cstdint>
#include <cstring>

#include "architecture/utilities/bskLogging.h"
#include "simulation/environment/TabularAtmosphere/tabularAtmosphere.h"

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    setDefaultLogLevel(BSK_SILENT);
    return 0;
}

namespace {
struct Reader
{
    const uint8_t* p;
    size_t n;
    double next()
    {
        double v = 0.0;
        if (n >= sizeof v) {
            memcpy(&v, p, sizeof v);
            p += sizeof v;
            n -= sizeof v;
        }
        return v;
    }
};
} // namespace

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size < 4)
        return -1;
    // data[0] bit 7 selects independent table lengths (exercises the length check); else one common length.
    const size_t na = 1 + data[1] % 24;
    const size_t nr = (data[0] & 0x80) ? data[2] % 25 : na;
    const size_t nt = (data[0] & 0x80) ? data[3] % 25 : na;
    Reader rd{ data + 4, size - 4 };
    TabularAtmosphere mod;
    mod.bskLogger.setLogLevel(BSK_SILENT);
    mod.planetRadius = 6378136.6; // [m]
    const double altitude = rd.next();
    for (size_t i = 0; i < na; i++)
        mod.altList.push_back(rd.next());
    for (size_t i = 0; i < nr; i++)
        mod.rhoList.push_back(rd.next());
    for (size_t i = 0; i < nt; i++)
        mod.tempList.push_back(rd.next());
    Message<SCStatesMsgPayload> scMsg;
    SCStatesMsgPayload sc = {};
    sc.r_BN_N[0] = mod.planetRadius + altitude;
    scMsg.write(&sc, 0, 0);
    mod.addSpacecraftToModel(&scMsg);
    try {
        mod.Reset(0);
        mod.UpdateState(0);
    } catch (const BasiliskError&) {
    }
    return 0;
}
