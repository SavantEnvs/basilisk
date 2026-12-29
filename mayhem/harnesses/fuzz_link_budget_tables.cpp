// Fuzzes LinkBudget's atmospheric-absorption lookup-table readers (oxygen.json / waterVapour.json, parsed by
// LinkBudget::generateLookupTable) through the module's public API: a space-to-ground antenna pair with
// atmospheric attenuation enabled makes the first UpdateState() read both tables from the paths set with
// setOxygenLookupFilePath()/setWaterVaporLookupFilePath(). The input is split into the two files at a
// byte-selected offset. BasiliskError is the documented rejection path.
#include <cstddef>
#include <cstdint>
#include <cstring>

#include "architecture/utilities/bskLogging.h"
#include "scratch_file.h"
#include "simulation/communication/linkBudget/linkBudget.h"

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    setDefaultLogLevel(BSK_SILENT);
    return 0;
}

static AntennaLogMsgPayload antenna(uint32_t env)
{
    AntennaLogMsgPayload a = {};
    a.environment = env; // 0: space, 1: earth
    a.antennaState = 3;  // RxTx
    a.frequency = 10.0e9;
    a.B = 1.0e6;
    a.HPBW_az = a.HPBW_el = 0.5;
    a.P_Tx = 10.0;
    a.DdB = 20.0;
    a.eta_r = 0.8;
    a.P_N = 1e-13;
    a.T_Ambient = 290.0;
    if (env == 1) {
        a.r_AP_N[0] = 6378137.0 + 100.0;
        a.r_AN_N[0] = a.r_AP_N[0];
    } else {
        a.r_AN_N[0] = 7.0e6;
    }
    return a;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size < 3)
        return -1;
    // Bytes 0-1 (big endian) pick the offset where the oxygen file ends and the water-vapor file starts; a
    // valid table is about 4 kB, more than one byte can address.
    const size_t split = 2 + (((size_t)data[0] << 8) | data[1]) % (size - 2);
    ScratchFile ox(data + 2, split - 2, ".json");
    ScratchFile wv(data + split, size - split, ".json");
    if (!ox.ok || !wv.ok)
        return -1;
    LinkBudget mod;
    mod.bskLogger.setLogLevel(BSK_SILENT);
    Message<AntennaLogMsgPayload> m1, m2;
    AntennaLogMsgPayload gnd = antenna(1), sc = antenna(0);
    m1.write(&gnd, 0, 0);
    m2.write(&sc, 0, 0);
    mod.antennaInPayload_1.subscribeTo(&m1);
    mod.antennaInPayload_2.subscribeTo(&m2);
    mod.atmosAtt = true;
    mod.setOxygenLookupFilePath(ox.path);
    mod.setWaterVaporLookupFilePath(wv.path);
    try {
        mod.Reset(0);
        mod.UpdateState(0);
    } catch (const BasiliskError&) {
    }
    return 0;
}
