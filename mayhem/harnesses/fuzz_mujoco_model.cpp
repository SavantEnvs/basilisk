// Fuzzes MuJoCo's model loader, the entry point of Basilisk's MuJoCo dynamics (MJScene builds its scene from a
// MJCF XML model): the input is parsed with mj_parseXMLString(), compiled with mj_compile(), and a model that
// compiles is instantiated and stepped, as a simulation does. MuJoCo reports a bad model through its error
// buffer / null returns; that is the documented rejection path. No files are written; XML <include>/asset
// references resolve against the working directory like in a real load.
#include <cstddef>
#include <cstdint>
#include <string>

#include <mujoco/mujoco.h>

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    mju_user_warning = [](const char*) {}; // keep stderr quiet; warnings are not failures
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    const std::string xml(reinterpret_cast<const char*>(data), size);
    char err[1000] = "";
    mjSpec* spec = mj_parseXMLString(xml.c_str(), nullptr, err, sizeof err);
    if (!spec)
        return 0;
    mjModel* m = mj_compile(spec, nullptr);
    if (m) {
        mjData* d = mj_makeData(m);
        if (d) {
            for (int i = 0; i < 3; i++)
                mj_step(m, d);
            mj_deleteData(d);
        }
        mj_deleteModel(m);
    }
    mj_deleteSpec(spec);
    return 0;
}
