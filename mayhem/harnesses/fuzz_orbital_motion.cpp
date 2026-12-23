// Fuzzes the orbit-element / atmosphere / perturbation math in orbitalMotion.c through its public API.
// Input: 6..N doubles (raw bytes, NaN/Inf included) — the C API documents finite-or-NaN contracts
// (debyeLength returns NaN out of range; the *Checked variants validate), so any double is valid input.
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <initializer_list>

#include "architecture/utilities/orbitalMotion.h"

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

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size < 1 + 3 * sizeof(double))
        return -1;
    Reader in{ data, size };
    const uint8_t op = in.byte();
    double a = in.next(), b = in.next(), c = in.next();
    double r[3], v[3], r2[3], v2[3], out[3], out2[3];
    for (double* x : { r, v, r2, v2 })
        for (int i = 0; i < 3; i++)
            x[i] = in.next();
    ClassicElements el = {}, el2 = {};
    equinoctialElements eq = {};
    double HN[3][3];
    switch (op % 14) {
        case 0:
            (void)debyeLength(a);
            break;
        case 1:
            (void)atmosphericDensity(a);
            break;
        case 2:
            atmosphericDrag(a, b, c, r, v, out);
            break;
        case 3:
            rv2elem(a, r, v, &el);
            elem2rv(a, &el, out, out2);
            break;
        case 4:
            el.a = a; el.e = b; el.i = c; el.Omega = r[0]; el.omega = r[1]; el.f = r[2]; el.rmag = v[0]; el.alpha = v[1]; el.rPeriap = v[2];
            elem2rv(r2[0], &el, out, out2);
            break;
        case 5:
            (void)E2f(a, b); (void)E2M(a, b); (void)f2E(a, b); (void)f2H(a, b);
            break;
        case 6:
            (void)H2f(a, b); (void)H2N(a, b); (void)M2E(a, b); (void)N2H(a, b);
            break;
        case 7:
            el.a = a; el.e = b; el.i = c; el.Omega = r[0]; el.omega = r[1]; el.f = r[2];
            clMeanOscMapChecked(r2[0], r2[1], &el, &el2, (in.byte() & 1) ? 1.0 : -1.0);
            clElem2eqElemChecked(&el, &eq);
            break;
        case 8:
            hillFrameChecked(r, v, HN);
            break;
        case 9:
            hill2rvChecked(r, v, r2, v2, out, out2);
            rv2hillChecked(r, v, r2, v2, out, out2);
            break;
        case 10:
            jPerturbEarth(r, (int)(in.byte() % 7), out);
            break;
        case 11:
            jPerturbForPlanet(r, (int)(in.byte() % 7), out, (CelestialObject_t)(in.byte() % MAX_CELESTIAL));
            break;
        case 12:
            solarRad(a, b, r, out);
            break;
        default:
            rv2hill(r, v, r2, v2, out, out2);
            hill2rv(r, v, out, out2, r2, v2);
            break;
    }
    return 0;
}
