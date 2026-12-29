// Fuzzes CSPICE's kernel loader: the input is written to a scratch file and loaded with furnsh_c() as
// SpiceInterface does (error action RETURN, so a bad kernel is reported through failed_c() instead of
// exiting), then queried with the same calls the module makes on a loaded kernel set, and unloaded with
// unload_c(). Text kernels (LSK/PCK/FK/SCLK) and binary ones (SPK/CK/PCK DAF) are told apart by their
// content, so one input surface covers every kernel format.
#include <cstddef>
#include <cstdint>

extern "C" {
#include "SpiceUsr.h"
}
#include "scratch_file.h"

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    erract_c("SET", 0, const_cast<char*>("RETURN"));
    errprt_c("SET", 0, const_cast<char*>("NONE")); // keep stderr quiet; errors are still flagged
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    ScratchFile f(data, size, ".ker");
    if (!f.ok)
        return -1;
    furnsh_c(f.path.c_str());
    if (!failed_c()) {
        SpiceDouble et = 0.0, radii[3], state[6], lt;
        SpiceInt dim;
        str2et_c("2026-03-02 12:00:00", &et);
        reset_c();
        bodvrd_c("EARTH", "RADII", 3, &dim, radii);
        reset_c();
        spkezr_c("EARTH", et, "J2000", "NONE", "SUN", state, &lt);
        reset_c();
    }
    unload_c(f.path.c_str());
    // Each input's result must depend only on that input: drop every kernel and the error state.
    kclear_c();
    reset_c();
    return 0;
}
