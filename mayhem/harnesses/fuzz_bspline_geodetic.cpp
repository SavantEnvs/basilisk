// Fuzzes the B-spline waypoint fitting/evaluation (BSpline.cpp interpolate/approximate/getData) and the
// geodetic position conversions (geodeticConversion.cpp). Waypoint coordinates, times, weights and query
// times are raw doubles from the input (NaN/Inf included: BSpline documents finite/increasing times and
// rejects violations with BasiliskError); counts and the spline degree are bounded to documented ranges.
#include <cstddef>
#include <cstdint>
#include <cstring>

#include <Eigen/Dense>

#include "architecture/utilities/BSpline.h"
#include "architecture/utilities/bskLogging.h"
#include "architecture/utilities/geodeticConversion.h"

namespace {
struct Reader
{
    const uint8_t* p;
    size_t n;
    double next()
    {
        double d = 0.0;
        if (n >= sizeof d) {
            memcpy(&d, p, sizeof d);
            p += sizeof d;
            n -= sizeof d;
        }
        return d;
    }
    uint8_t byte()
    {
        if (!n)
            return 0;
        n--;
        return *p++;
    }
};
} // namespace

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    setDefaultLogLevel(BSK_SILENT);
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size < 8)
        return -1;
    Reader in{ data, size };
    const uint8_t op = in.byte();
    const int count = 2 + in.byte() % 7; // waypoints
    const uint8_t flags = in.byte();
    const int degree = 1 + in.byte() % 5;
    const int samples = 2 + in.byte() % 40;
    try {
        if (op % 3 == 2) {
            Eigen::Vector3d pos(in.next(), in.next(), in.next());
            const double eq = in.next(), po = in.next();
            Eigen::Vector3d lla = PCPF2LLA(pos, eq, po);
            (void)LLA2PCPF(lla, eq, po);
            (void)C_PCPF2SEZ(lla[0], lla[1]);
            return 0;
        }
        Eigen::VectorXd X1(count), X2(count), X3(count), T(count), W(count);
        for (int i = 0; i < count; i++) {
            X1[i] = in.next();
            X2[i] = in.next();
            X3[i] = in.next();
            T[i] = in.next();
            W[i] = in.next();
        }
        InputDataSet input(X1, X2, X3);
        if (flags & 1)
            input.setT(T);
        else
            input.setAvgXDot(in.next());
        if (flags & 2)
            input.setW(W);
        if (flags & 4)
            input.setXDot_0(Eigen::Vector3d(in.next(), in.next(), in.next()));
        if (flags & 8)
            input.setXDot_N(Eigen::Vector3d(in.next(), in.next(), in.next()));
        if (flags & 16)
            input.setXDDot_0(Eigen::Vector3d(in.next(), in.next(), in.next()));
        if (flags & 32)
            input.setXDDot_N(Eigen::Vector3d(in.next(), in.next(), in.next()));
        OutputDataSet output;
        if (op % 3 == 0)
            interpolate(input, samples, degree, &output);
        else
            approximate(input, samples, 2 + (flags >> 6), degree, &output);
        double x[3], xd[3], xdd[3];
        for (int i = 0; i < 3; i++)
            output.getData(in.next(), x, xd, xdd);
    } catch (const BasiliskError&) {
    }
    return 0;
}
