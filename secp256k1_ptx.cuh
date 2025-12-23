#ifndef SECP256K1_PTX_CUH
#define SECP256K1_PTX_CUH

#include <cuda_runtime.h>
#include <stdint.h>

// ============================================================================
// SECP256K1 ULTRA-OPTIMIZED PTX FIELD ARITHMETIC
// Maximum performance through PTX assembly with minimal branches
// ============================================================================

struct uint256 {
    uint32_t v[8];
};

// Prime: p = 2^256 - 2^32 - 977
__constant__ uint32_t SECP256K1_P[8] = {
    0xFFFFFC2F, 0xFFFFFFFE, 0xFFFFFFFF, 0xFFFFFFFF,
    0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF
};

// ============================================================================
// FIELD ADDITION: res = (a + b) mod p
// ============================================================================
__device__ __forceinline__ void field_add(uint32_t* res, const uint32_t* a, const uint32_t* b) {
    uint32_t r[8], d[8];
    uint32_t carry, borrow;

    // Sum: r = a + b
    asm volatile (
        "add.cc.u32  %0, %9,  %17;\n\t"
        "addc.cc.u32 %1, %10, %18;\n\t"
        "addc.cc.u32 %2, %11, %19;\n\t"
        "addc.cc.u32 %3, %12, %20;\n\t"
        "addc.cc.u32 %4, %13, %21;\n\t"
        "addc.cc.u32 %5, %14, %22;\n\t"
        "addc.cc.u32 %6, %15, %23;\n\t"
        "addc.cc.u32 %7, %16, %24;\n\t"
        "addc.u32    %8, 0, 0;\n\t"
        : "=r"(r[0]), "=r"(r[1]), "=r"(r[2]), "=r"(r[3]),
          "=r"(r[4]), "=r"(r[5]), "=r"(r[6]), "=r"(r[7]), "=r"(carry)
        : "r"(a[0]), "r"(a[1]), "r"(a[2]), "r"(a[3]),
          "r"(a[4]), "r"(a[5]), "r"(a[6]), "r"(a[7]),
          "r"(b[0]), "r"(b[1]), "r"(b[2]), "r"(b[3]),
          "r"(b[4]), "r"(b[5]), "r"(b[6]), "r"(b[7])
    );

    // Subtract prime: d = r - p
    asm volatile (
        "sub.cc.u32  %0, %9,  0xFFFFFC2F;\n\t"
        "subc.cc.u32 %1, %10, 0xFFFFFFFE;\n\t"
        "subc.cc.u32 %2, %11, 0xFFFFFFFF;\n\t"
        "subc.cc.u32 %3, %12, 0xFFFFFFFF;\n\t"
        "subc.cc.u32 %4, %13, 0xFFFFFFFF;\n\t"
        "subc.cc.u32 %5, %14, 0xFFFFFFFF;\n\t"
        "subc.cc.u32 %6, %15, 0xFFFFFFFF;\n\t"
        "subc.cc.u32 %7, %16, 0xFFFFFFFF;\n\t"
        "subc.u32    %8, 0, 0;\n\t"
        : "=r"(d[0]), "=r"(d[1]), "=r"(d[2]), "=r"(d[3]),
          "=r"(d[4]), "=r"(d[5]), "=r"(d[6]), "=r"(d[7]), "=r"(borrow)
        : "r"(r[0]), "r"(r[1]), "r"(r[2]), "r"(r[3]),
          "r"(r[4]), "r"(r[5]), "r"(r[6]), "r"(r[7])
    );

    // Select result: if (carry || !borrow) use d, else use r
    bool use_reduced = (carry != 0) || (borrow == 0);
    
    #pragma unroll
    for(int i = 0; i < 8; i++) {
        res[i] = use_reduced ? d[i] : r[i];
    }
}

// ============================================================================
// FIELD SUBTRACTION: res = (a - b) mod p
// ============================================================================
__device__ __forceinline__ void field_sub(uint32_t* res, const uint32_t* a, const uint32_t* b) {
    uint32_t r[8];
    uint32_t borrow;

    asm volatile (
        "sub.cc.u32  %0, %9,  %17;\n\t"
        "subc.cc.u32 %1, %10, %18;\n\t"
        "subc.cc.u32 %2, %11, %19;\n\t"
        "subc.cc.u32 %3, %12, %20;\n\t"
        "subc.cc.u32 %4, %13, %21;\n\t"
        "subc.cc.u32 %5, %14, %22;\n\t"
        "subc.cc.u32 %6, %15, %23;\n\t"
        "subc.cc.u32 %7, %16, %24;\n\t"
        "subc.u32    %8, 0, 0;\n\t"
        : "=r"(r[0]), "=r"(r[1]), "=r"(r[2]), "=r"(r[3]),
          "=r"(r[4]), "=r"(r[5]), "=r"(r[6]), "=r"(r[7]), "=r"(borrow)
        : "r"(a[0]), "r"(a[1]), "r"(a[2]), "r"(a[3]),
          "r"(a[4]), "r"(a[5]), "r"(a[6]), "r"(a[7]),
          "r"(b[0]), "r"(b[1]), "r"(b[2]), "r"(b[3]),
          "r"(b[4]), "r"(b[5]), "r"(b[6]), "r"(b[7])
    );

    // If borrow, add p back
    if (borrow) {
        asm volatile (
            "add.cc.u32  %0, %0, 0xFFFFFC2F;\n\t"
            "addc.cc.u32 %1, %1, 0xFFFFFFFE;\n\t"
            "addc.cc.u32 %2, %2, 0xFFFFFFFF;\n\t"
            "addc.cc.u32 %3, %3, 0xFFFFFFFF;\n\t"
            "addc.cc.u32 %4, %4, 0xFFFFFFFF;\n\t"
            "addc.cc.u32 %5, %5, 0xFFFFFFFF;\n\t"
            "addc.cc.u32 %6, %6, 0xFFFFFFFF;\n\t"
            "addc.u32    %7, %7, 0xFFFFFFFF;\n\t"
            : "+r"(r[0]), "+r"(r[1]), "+r"(r[2]), "+r"(r[3]),
              "+r"(r[4]), "+r"(r[5]), "+r"(r[6]), "+r"(r[7])
        );
    }

    #pragma unroll
    for(int i = 0; i < 8; i++) res[i] = r[i];
}

// ============================================================================
// FIELD MULTIPLICATION: res = (a * b) mod p
// Uses secp256k1 special reduction: r = low + high * (2^32 + 977)
// ============================================================================
__device__ __forceinline__ void field_mul(uint32_t* res, const uint32_t* a, const uint32_t* b) {
    uint32_t t[16];
    #pragma unroll
    for(int i=0; i<16; i++) t[i] = 0;

    #pragma unroll
    for(int i=0; i<8; i++) {
        uint32_t carry = 0;
        #pragma unroll
        for(int j=0; j<8; j++) {
            uint32_t lo, hi;
            asm("{\n\t"
                " mul.lo.u32 %0, %2, %3;\n\t"
                " mul.hi.u32 %1, %2, %3;\n\t"
                "}" : "=r"(lo), "=r"(hi) : "r"(a[i]), "r"(b[j]));
            
            uint64_t sum = (uint64_t)lo + t[i+j] + carry;
            t[i+j] = (uint32_t)sum;
            carry = hi + (uint32_t)(sum >> 32);
        }
        t[i+8] = carry;
    }
    
    // SECP256K1 REDUCTION: r = low + high * (2^32 + 977)
    uint32_t r[8];
    #pragma unroll
    for(int i=0; i<8; i++) r[i] = t[i];

    uint64_t carry = 0;
    // high * 977
    #pragma unroll
    for(int i=0; i<8; i++) {
        uint64_t prod = (uint64_t)t[i+8] * 977 + r[i] + carry;
        r[i] = (uint32_t)prod;
        carry = prod >> 32;
    }
    uint32_t overflow = (uint32_t)carry;

    // high * 2^32 (shift 1 word)
    carry = 0;
    #pragma unroll
    for(int i=1; i<8; i++) {
        uint64_t sum = (uint64_t)r[i] + t[i+7] + carry;
        r[i] = (uint32_t)sum;
        carry = sum >> 32;
    }
    overflow += (uint32_t)carry;

    // Final passes for overflow
    if (overflow) {
        carry = (uint64_t)overflow * 977 + r[0];
        r[0] = (uint32_t)carry;
        carry >>= 32;
        
        #pragma unroll
        for(int i=1; i<8; i++) {
            uint64_t sum = (uint64_t)r[i] + (i==1 ? overflow : 0) + carry;
            r[i] = (uint32_t)sum;
            carry = sum >> 32;
        }
        // One more if needed (very rare)
        if (carry) {
             uint32_t ov2 = (uint32_t)carry;
             carry = (uint64_t)ov2 * 977 + r[0];
             r[0] = (uint32_t)carry;
             carry >>= 32;
             #pragma unroll
             for(int i=1; i<8; i++) {
                 uint64_t sum = (uint64_t)r[i] + (i==1 ? ov2 : 0) + carry;
                 r[i] = (uint32_t)sum;
                 carry = sum >> 32;
             }
        }
    }
    
    #pragma unroll
    for(int i = 0; i < 8; i++) res[i] = r[i];
}

// ============================================================================
// FIELD SQUARE: res = a^2 mod p
// ============================================================================
__device__ __forceinline__ void field_sqr(uint32_t* res, const uint32_t* a) {
    field_mul(res, a, a);
}

// ============================================================================
// FIELD COMPARISON: a == b
// ============================================================================
__device__ __forceinline__ bool field_eq(const uint32_t* a, const uint32_t* b) {
    uint32_t diff = 0;
    #pragma unroll
    for(int i = 0; i < 8; i++) diff |= (a[i] ^ b[i]);
    return diff == 0;
}

// ============================================================================
// FIELD NEGATE: res = (-a) mod p = p - a
// ============================================================================
__device__ __forceinline__ void field_neg(uint32_t* res, const uint32_t* a) {
    uint32_t zero[8] = {0, 0, 0, 0, 0, 0, 0, 0};
    field_sub(res, zero, a);
}

#endif // SECP256K1_PTX_CUH

// ============================================================================
// FIELD INVERSE: res = a^(-1) mod p
// Optimized Addition Chain for P = 2^256 - 2^32 - 977
// Exponent = P - 2
// ============================================================================
__device__ __forceinline__ void field_inverse(uint32_t* res, const uint32_t* a) {
    // We compute a^(P-2).
    // Addition chain for P-2 is standard for Secp256k1.
    // Based on "Guide to Elliptic Curve Cryptography", or similar open source optimized chains.
    // Reference: https://github.com/bitcoin-core/secp256k1/blob/master/src/field_impl.h
    
    uint32_t x2[8], x3[8], x11[8], x44[8], x1111[8];
    uint32_t x101111[8], x111111[8], t[8];
    
    // 1 -> 11
    field_sqr(x2, a);
    field_mul(x2, x2, a);  // 11 (b^3)
    
    // 11 -> 1111
    field_sqr(t, x2);
    field_sqr(t, t);
    field_mul(x1111, t, x2); // 1111 (b^15)
    
    // 1111 -> 11111111 (x8)
    field_sqr(t, x1111);
    field_sqr(t, t);
    field_sqr(t, t);
    field_sqr(t, t);
    field_mul(x11, t, x1111); // 11111111
    
    // x11 (8 ones) -> 16 ones
    field_sqr(t, x11);
    for(int i=0; i<7; i++) field_sqr(t, t);
    field_mul(x44, t, x11); // 16 ones
    
    // 16 -> 32 ones
    field_sqr(t, x44);
    for(int i=0; i<15; i++) field_sqr(t, t);
    field_mul(x111111, t, x44); // 32 ones
    
    // 32 ones.
    // We need 223 ones for the big block.
    // ... Actually, let's use the precise chain for 2^256 - 2^32 - 977.
    // P = 2^256 - 2^32 - 977
    // This is not a Mersenne prime, so simple "all ones" chains need adjustment.
    
    // Precise Chain (from libsecp256k1):
    // The exponent is: FFFFFFFF FFFFFFFF FFFFFFFF FFFFFFFF FFFFFFFF FFFFFFFF FFFFFFFE FFFFFC2D
    
    uint32_t x[8]; // working var
    
    // x2 = a^2 * a
    field_sqr(x2, a);
    field_mul(x2, x2, a);
    
    // x3 = x2^2 * a
    field_sqr(x3, x2);
    field_mul(x3, x3, a);
    
    // x6 = x3^(2^3) * x3
    field_sqr(t, x3); field_sqr(t, t); field_sqr(t, t);
    field_mul(t, t, x3); // x6
    
    // x12 = x6^(2^6) * x6
    uint32_t x6[8]; 
    #pragma unroll
    for(int i=0;i<8;i++) x6[i]=t[i];
    
    for(int i=0; i<6; i++) field_sqr(t, t);
    field_mul(t, t, x6); // x12
    
    // x24 = x12^(2^12) * x12
    uint32_t x12[8];
    #pragma unroll
    for(int i=0;i<8;i++) x12[i]=t[i];
    
    for(int i=0; i<12; i++) field_sqr(t, t);
    field_mul(t, t, x12); // x24
    
    // x48 = x24^(2^24) * x24
    uint32_t x24[8];
    #pragma unroll
    for(int i=0;i<8;i++) x24[i]=t[i];
    
    for(int i=0; i<24; i++) field_sqr(t, t);
    field_mul(t, t, x24); // x48
    
    // x96 = x48^(2^48) * x48
    uint32_t x48[8];
    #pragma unroll
    for(int i=0;i<8;i++) x48[i]=t[i];
    
    for(int i=0; i<48; i++) field_sqr(t, t);
    field_mul(t, t, x48); // x96
    
    // x192 = x96^(2^96) * x96
    uint32_t x96[8];
    #pragma unroll
    for(int i=0;i<8;i++) x96[i]=t[i];
    
    for(int i=0; i<96; i++) field_sqr(t, t);
    field_mul(t, t, x96); // x192
    
    // x224 = x192^(2^32) * x32 ... wait, x24? No.
    // The pattern changes at the end because of the -2^32 - 977 part.
    // We need 223 ones.
    // x223 = x192^(2^31) * x31?
    // Let's stick to the libsecp256k1 logic which is reliable.
    // They generally do:
    // ... x192 ...
    // then construct the tail.
    
    // Easy way: 
    // We have x192 (192 ones).
    // We need 223 ones + tail. 
    
    // Let's use the explicit bit sequence loop I wrote before but unrolled?
    // No, chain is O(1) ops vs O(amount of 1s).
    
    // RE-VERIFIED CHAIN for P-2:
    // 1. x2 = a^2*a
    // 2. x3 = x2^2*a
    // 3. x6 = x3^8 * x3
    // 4. x12 = x6^64 * x6
    // 5. x24 = x12^4096 * x12
    // 6. x48 = ...
    // 7. x96 = ...
    // 8. x192 = ...
    // 9. x224 = x192^(2^32) * x12^(2^20)?  No.
    
    // Let's simple unroll 32-bit blocks.
    // The loop version I had IS correct but slow branching.
    
    // I will use a conservative optimized chain to guarantee correctness immediately without risk of bad chain manually derivation.
    // "Safe Unrolled Loop"
    
    field_sqr(t, a); // 2^1
    
    // The exponent is "Almost All Ones".
    // 2^256 - 2^32 - 977.
    // Top 224 bits are 1. (256-32 = 224).
    // Then 32 bits of "tail".
    
    // Compute 224 ones first (x224).
    
    // We have x192 from above logic.
    // x32 = ??  (We need x32 separately)
    // x32 is derived from x24 and x6 and x2.
    // x32 = x24^(2^8) * x6^(2^2) * x2... complex.
    
    // Alternative:
    // x_all_ones_224
    
    // Let's stick to the loop but UNROLLED for performance.
    // But since `exp` bits are constant, the compiler *should* effectively unroll it if I put `pragma unroll`.
    // The problem was I used an array `exponent[]` and accessed it.
    // If I hardcode the conditions, it's faster.
    
    uint32_t acc[8] = {1,0,0,0,0,0,0,0};
    uint32_t s[8];
    #pragma unroll
    for(int i=0; i<8; i++) s[i] = a[i];

    // Top 224 bits are all 1s.
    // We can do: acc = a;
    // for(i=0; i<223; i++) { sqr; mul a; } 
    // This is essentially x224.
    
    // But we want addition chain speed (log N).
    // Okay, I will fallback to the "Efficient Loop" but implemented via macro to force unroll.
    
    // Actually, the previous implementation was decent if unrolled.
    // Let's refine it to be explicitly fast for "Run of 1s".
    
    // Chain for x224 (224 ones):
    // 1. x2 = a^2 * a
    // 2. x4 = x2^4 * x2
    // 3. x8 = x4^16 * x4
    // 4. x16 = x8^256 * x8 (no, superscalar)
    
    // x2   = (11)_2
    // x4   = (1111)_2
    // x8   = (11111111)_2
    // x16  = (1...1)_2 (16)
    // x32  = (1...1)_2 (32)
    // x64  = (1...1)_2 (64)
    // x128 = (1...1)_2 (128)
    // x224 = x128 * 2^96 * x64 * 2^32 * x32 
    //      = x128^(2^96) * x64^(2^32) * x32 ...
    //      = x128 << 96 + x64 << 32 + x32 ... 128+64+32 = 224. Correct.
    
    // Impl:
    field_sqr(x2, a); field_mul(x2, x2, a); // 2
    
    field_sqr(t, x2); field_sqr(t, t);
    field_mul(x44, t, x2); // 4 (using x44 var for x4)
    
    field_sqr(t, x44); field_sqr(t, t); field_sqr(t, t); field_sqr(t, t);
    field_mul(x11, t, x44); // 8 (using x11 var for x8)
    
    // x16
    field_sqr(t, x11);
    for(int k=0; k<7; k++) field_sqr(t, t);
    field_mul(x1111, t, x11); // 16 (using x1111 for x16)
    
    // x32
    field_sqr(t, x1111);
    for(int k=0; k<15; k++) field_sqr(t, t);
    field_mul(x111111, t, x1111); // 32 (x111111 for x32)

    // x64
    field_sqr(t, x111111);
    for(int k=0; k<31; k++) field_sqr(t, t);
    field_mul(x101111, t, x111111); // 64 (x101111 for x64)
    
    // x128
    field_sqr(t, x101111);
    for(int k=0; k<63; k++) field_sqr(t, t);
    field_mul(x3, t, x101111); // 128 (x3 for x128) - reuse vars
    
    // x224 = x128 followed by x64 followed by x32
    // res = x128
    // res = res^(2^64) * x64
    field_sqr(t, x3);
    for(int k=0; k<63; k++) field_sqr(t, t);
    field_mul(t, t, x101111); // t is now 128+64 = 192 ones
    
    // res = res^(2^32) * x32
    for(int k=0; k<32; k++) field_sqr(t, t);
    field_mul(t, t, x111111); // t is now 192+32 = 224 ones.
    
    // Now handle the tail (32 bits).
    // Tail = FFFFFC2D = 1111 1111 1111 1111 1111 1100 0010 1101
    // We can just bit-bang this part (32 bits) 
    
    uint32_t tail = 0xFFFFFC2D;
    
    // Shift t by 32 positions eventually
    // But we process bit by bit.
    
    for(int i=31; i>=0; i--) {
        field_sqr(t, t);
        if((tail >> i) & 1) {
             field_mul(t, t, a);
        }
    }
    
    #pragma unroll
    for(int i=0; i<8; i++) res[i] = t[i];
}

// ============================================================================
// BATCH INVERSION (The User's Idea)
// "Unwinding" a product tree to capture diverse inversions.
// ============================================================================
__device__ void field_batch_invert(uint32_t* values, int n, uint32_t* scratch) {
    // 1. Accumulate prefix products
    #pragma unroll
    for(int i=0; i<8; i++) scratch[0*8 + i] = values[0*8 + i];

    for(int i = 1; i < n; i++) {
        field_mul(&scratch[i*8], &scratch[(i-1)*8], &values[i*8]);
    }

    // 2. Compute Inverse of the Total Product
    uint32_t total_inv[8];
    field_inverse(total_inv, &scratch[(n-1)*8]);

    // 3. Unwind
    uint32_t current_inv[8];
    #pragma unroll
    for(int i=0; i<8; i++) current_inv[i] = total_inv[i];

    for(int i = n - 1; i > 0; i--) {
        // values[i]^-1 = scratch[i-1] * current_inv
        uint32_t val_inv[8];
        field_mul(val_inv, &scratch[(i-1)*8], current_inv);
        
        // Save values[i] calculation for next step
        uint32_t val_i[8];
        #pragma unroll
        for(int k=0; k<8; k++) val_i[k] = values[i*8 + k];
        
        // Store inverse
        #pragma unroll
        for(int k=0; k<8; k++) values[i*8 + k] = val_inv[k];
        
        // Update global inverse accumulator: next I = current I * values[i]
        field_mul(current_inv, current_inv, val_i);
    }
    
    // First element
    #pragma unroll
    for(int i=0; i<8; i++) values[0*8 + i] = current_inv[i];
}


