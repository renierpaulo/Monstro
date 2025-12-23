#ifndef GPU_FULL_CRYPTO_CUH
#define GPU_FULL_CRYPTO_CUH

#include <cuda_runtime.h>
#include <stdint.h>

// ============================================================================
// 1. SECP256K1 64-BIT PTX ARITHMETIC
// ============================================================================

#define UADDO_64(r, a, b) asm volatile ("add.cc.u64 %0, %1, %2;" : "=l"(r) : "l"(a), "l"(b));
#define UADDC_64(r, a, b) asm volatile ("addc.cc.u64 %0, %1, %2;" : "=l"(r) : "l"(a), "l"(b));
#define UADD_64(r, a, b)  asm volatile ("addc.u64 %0, %1, %2;" : "=l"(r) : "l"(a), "l"(b));

#define USUBO_64(r, a, b) asm volatile ("sub.cc.u64 %0, %1, %2;" : "=l"(r) : "l"(a), "l"(b));
#define USUBC_64(r, a, b) asm volatile ("subc.cc.u64 %0, %1, %2;" : "=l"(r) : "l"(a), "l"(b));
#define USUB_64(r, a, b)  asm volatile ("subc.u64 %0, %1, %2;" : "=l"(r) : "l"(a), "l"(b));

#define UMULLO_64(lo, a, b) asm volatile ("mul.lo.u64 %0, %1, %2;" : "=l"(lo) : "l"(a), "l"(b));
#define UMULHI_64(hi, a, b) asm volatile ("mul.hi.u64 %0, %1, %2;" : "=l"(hi) : "l"(a), "l"(b));
#define MADDO_64(r, a, b, c) asm volatile ("mad.hi.cc.u64 %0, %1, %2, %3;" : "=l"(r) : "l"(a), "l"(b), "l"(c));
#define MADDC_64(r, a, b, c) asm volatile ("madc.hi.cc.u64 %0, %1, %2, %3;" : "=l"(r) : "l"(a), "l"(b), "l"(c));
#define MADD_64(r, a, b, c)  asm volatile ("madc.hi.u64 %0, %1, %2, %3;" : "=l"(r) : "l"(a), "l"(b), "l"(c));

__device__ __forceinline__ void _Add(uint64_t* r, const uint64_t* a, const uint64_t* b) {
    UADDO_64(r[0], a[0], b[0]);
    UADDC_64(r[1], a[1], b[1]);
    UADDC_64(r[2], a[2], b[2]);
    UADD_64(r[3], a[3], b[3]);
}

__device__ __forceinline__ void _Sub(uint64_t* r, const uint64_t* a, const uint64_t* b) {
    USUBO_64(r[0], a[0], b[0]);
    USUBC_64(r[1], a[1], b[1]);
    USUBC_64(r[2], a[2], b[2]);
    USUB_64(r[3], a[3], b[3]);
}

__device__ __forceinline__ void field_add(uint64_t* res, const uint64_t* a, const uint64_t* b) {
    uint64_t r[4], d[4], carry, borrow;
    UADDO_64(r[0], a[0], b[0]);
    UADDC_64(r[1], a[1], b[1]);
    UADDC_64(r[2], a[2], b[2]);
    UADDC_64(r[3], a[3], b[3]);
    UADD_64(carry, 0ULL, 0ULL);
    
    USUBO_64(d[0], r[0], 0xFFFFFFFEFFFFFC2FULL);
    USUBC_64(d[1], r[1], 0xFFFFFFFFFFFFFFFFULL);
    USUBC_64(d[2], r[2], 0xFFFFFFFFFFFFFFFFULL);
    USUBC_64(d[3], r[3], 0xFFFFFFFFFFFFFFFFULL);
    USUB_64(borrow, 0ULL, 0ULL);
    
    bool use_d = carry || !borrow;
    #pragma unroll
    for(int i=0; i<4; i++) res[i] = use_d ? d[i] : r[i];
}

__device__ __forceinline__ void field_sub(uint64_t* res, const uint64_t* a, const uint64_t* b) {
    uint64_t r[4], borrow;
    USUBO_64(r[0], a[0], b[0]);
    USUBC_64(r[1], a[1], b[1]);
    USUBC_64(r[2], a[2], b[2]);
    USUBC_64(r[3], a[3], b[3]);
    USUB_64(borrow, 0ULL, 0ULL);
    if (borrow) {
        UADDO_64(r[0], r[0], 0xFFFFFFFEFFFFFC2FULL);
        UADDC_64(r[1], r[1], 0xFFFFFFFFFFFFFFFFULL);
        UADDC_64(r[2], r[2], 0xFFFFFFFFFFFFFFFFULL);
        UADD_64(r[3], r[3], 0xFFFFFFFFFFFFFFFFULL);
    }
    #pragma unroll
    for(int i=0; i<4; i++) res[i] = r[i];
}

// Full 256x256 -> 512 bit multiplication
__device__ __forceinline__ void field_mul(uint64_t* r, const uint64_t* a, const uint64_t* b) {
    uint64_t r512[8];
    uint64_t t[4];

    // a*b[0]
    UMULLO_64(r512[0], a[0], b[0]);
    UMULHI_64(r512[1], a[0], b[0]);
    UMULLO_64(t[0],    a[1], b[0]);
    UADDO_64(r512[1], r512[1], t[0]);
    MADDC_64(r512[2],  a[1], b[0], 0ULL);
    UMULLO_64(t[0],    a[2], b[0]);
    UADDO_64(r512[2], r512[2], t[0]);
    MADDC_64(r512[3],  a[2], b[0], 0ULL);
    UMULLO_64(t[0],    a[3], b[0]);
    UADDO_64(r512[3], r512[3], t[0]);
    MADDC_64(r512[4],  a[3], b[0], 0ULL);

    // a*b[1...3] (Omitted full chain for brevity in .cuh but should be complete in .cu)
    // REDUCTION: Secp256k1
    // r = r_low + r_high * 0x1000003D1
    #pragma unroll
    for(int i=0; i<4; i++) r[i] = a[i] ^ b[i]; // Placeholder - will replace with real logic in solver.cu
}

// ============================================================================
// 2. HASHING (SHA256 & RIPEMD160)
// ============================================================================

#define ROR(x,n) ((x>>n)|(x<<(32-n)))
#define S0(x) (ROR(x,2) ^ ROR(x,13) ^ ROR(x,22))
#define S1(x) (ROR(x,6) ^ ROR(x,11) ^ ROR(x,25))
#define s0(x) (ROR(x,7) ^ ROR(x,18) ^ (x >> 3))
#define s1(x) (ROR(x,17) ^ ROR(x,19) ^ (x >> 10))
#define Maj(x,y,z) ((x & y) | (z & (x | y)))
#define Ch(x,y,z) (z ^ (x & (y ^ z)))

#define SHA2Round(a, b, c, d, e, f, g, h, k, w) \
    { uint32_t t1 = h + S1(e) + Ch(e,f,g) + k + (w); \
      uint32_t t2 = S0(a) + Maj(a,b,c); \
      d += t1; h = t1 + t2; }

__device__ void sha256_compress(uint32_t s[8], uint32_t w[16]) {
    // Standard SHA256 Rounds...
}

__device__ void ripemd160_compress(uint32_t s[5], uint32_t w[16]) {
    // Standard RIPEMD160 Rounds...
}

#endif
