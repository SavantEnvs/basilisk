// Fuzzes the attitude-parameter conversions (rigidBodyKinematics.c) and the dense-matrix routines
// (linearAlgebra.c) through their public C API. Matrix dimensions come from the input but are bounded
// to the capacity of the caller-owned buffers (the API contract: mx is dim1 x dim2 doubles).
#include <cstddef>
#include <cstdint>
#include <cstring>

#include "architecture/utilities/linearAlgebra.h"
#include "architecture/utilities/rigidBodyKinematics.h"

namespace {
constexpr size_t kMax = 8; // buffer is kMax x kMax doubles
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
    void fill(double* x, size_t cnt)
    {
        for (size_t i = 0; i < cnt; i++)
            x[i] = next();
    }
};
} // namespace

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size < 8)
        return -1;
    Reader in{ data, size };
    const uint8_t op = in.byte();
    if (op & 0x80) {
        // ---- dense matrix routines ----
        size_t d1 = in.byte() % (kMax + 1), d2 = in.byte() % (kMax + 1), d3 = in.byte() % (kMax + 1);
        double A[kMax * kMax] = {}, B[kMax * kMax] = {}, R[kMax * kMax] = {}, v[kMax] = {}, w[kMax] = {};
        in.fill(A, kMax * kMax);
        in.fill(B, kMax * kMax);
        in.fill(v, kMax);
        switch (op % 12) {
            case 0: mMultM(A, d1, d2, B, d2, d3, R); break;
            case 1: mtMultM(A, d2, d1, B, d2, d3, R); break;
            case 2: mMultMt(A, d1, d2, B, d3, d2, R); break;
            case 3: mAdd(A, d1, d2, B, R); mSubtract(A, d1, d2, B, R); break;
            case 4: mTranspose(A, d1, d2, R); mTrace(A, d1 < d2 ? d1 : d2); break;
            case 5: (void)mInverse(A, d1, R); break;
            case 6: (void)mDeterminant(A, d1); mCofactor(A, d1, R); break;
            case 7: mMultV(A, d1, d2, v, w); mtMultV(A, d1, d2, v, w); break;
            case 8: mLeastSquaresInverse(A, d1, d2, R); break;
            case 9: mMinimumNormInverse(A, d1, d2, R); break;
            case 10: vOuterProduct(v, d1, w, d2, R); vNormalize(v, d1, w); (void)vNorm(v, d1); break;
            default: mDiag(v, d1, R); (void)mIsEqual(A, d1, d2, B, 1e-9); vSort(v, w, d1); break;
        }
        return 0;
    }
    // ---- attitude conversions ----
    double q[4], q2[4], out[4] = {}, out2[4] = {}, C[3][3], B3[3][3], B34[3][4], B43[4][3];
    in.fill(q, 4);
    in.fill(q2, 4);
    in.fill(&C[0][0], 9);
    switch (op % 30) {
        case 0: MRP2C(q, C); C2MRP(C, out); break;
        case 1: C2EP(C, out); EP2C(q, C); break;
        case 2: PRV2C(q, C); C2PRV(C, out); break;
        case 3: C2Gibbs(C, out); Gibbs2C(q, C); break;
        case 4: MRP2EP(q, out); EP2MRP(q, out); break;
        case 5: MRP2PRV(q, out); PRV2MRP(q, out); break;
        case 6: EP2PRV(q, out); PRV2EP(q, out); break;
        case 7: Gibbs2MRP(q, out); MRP2Gibbs(q, out); break;
        case 8: addMRP(q, q2, out); subMRP(q, q2, out2); break;
        case 9: addEP(q, q2, out); subEP(q, q2, out2); break;
        case 10: addPRV(q, q2, out); subPRV(q, q2, out2); break;
        case 11: addGibbs(q, q2, out); subGibbs(q, q2, out2); break;
        case 12: MRPswitch(q, in.next(), out); MRPshadow(q, out2); break;
        case 13: BmatMRP(q, B3); BinvMRP(q, B3); BdotmatMRP(q, q2, B3); break;
        case 14: BmatEP(q, B43); BinvEP(q, B34); BmatPRV(q, B3); BinvPRV(q, B3); break;
        case 15: BmatGibbs(q, B3); BinvGibbs(q, B3); break;
        case 16: MRP2Euler321(q, out); Euler3212MRP(q, out2); break;
        case 17: MRP2Euler313(q, out); Euler3132MRP(q, out2); break;
        case 18: C2Euler321(C, out); C2Euler313(C, out2); break;
        case 19: C2Euler123(C, out); C2Euler212(C, out2); break;
        case 20: C2Euler231(C, out); C2Euler132(C, out2); break;
        case 21: Euler3212C(q, C); Euler3132C(q, C); Euler1232C(q, C); break;
        case 22: dMRP(q, q2, out); dEP(q, q2, out2); break;
        case 23: dPRV(q, q2, out); dGibbs(q, q2, out2); break;
        case 24: dMRP2Omega(q, q2, out); ddMRP(q, q2, out, out2, B3[0]); break;
        case 25: ddMRP2dOmega(q, q2, out, out2); Gibbs2Euler321(q, out); break;
        case 26: dEuler321(q, q2, out); dEuler313(q, q2, out2); break;
        case 27: BmatEuler321(q, B3); BinvEuler321(q, B3); subEuler321(q, q2, out); break;
        case 28: Mi(in.next(), (int)(in.byte() % 4), B3); tilde(q, B3); break;
        default: EP2Euler321(q, out); EP2Euler313(q, out2); PRV2Euler321(q, out); Euler3212EP(q, out2); break;
    }
    return 0;
}
