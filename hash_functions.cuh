#ifndef HASH_FUNCTIONS_CUH
#define HASH_FUNCTIONS_CUH

#include <stdint.h>

// ============================================================================
// SHA256 Implementation
// ============================================================================

__device__ __constant__ uint32_t K_SHA256[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
};

#define ROTR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
#define CH(x, y, z) (((x) & (y)) ^ (~(x) & (z)))
#define MAJ(x, y, z) (((x) & (y)) ^ ((x) & (z)) ^ ((y) & (z)))
#define EP0(x) (ROTR(x, 2) ^ ROTR(x, 13) ^ ROTR(x, 22))
#define EP1(x) (ROTR(x, 6) ^ ROTR(x, 11) ^ ROTR(x, 25))
#define SIG0(x) (ROTR(x, 7) ^ ROTR(x, 18) ^ ((x) >> 3))
#define SIG1(x) (ROTR(x, 17) ^ ROTR(x, 19) ^ ((x) >> 10))

__device__ void sha256_transform(uint32_t state[8], const uint8_t data[64]) {
    uint32_t a, b, c, d, e, f, g, h, t1, t2, m[64];
    
    // Prepare message schedule
    #pragma unroll
    for (int i = 0, j = 0; i < 16; ++i, j += 4) {
        m[i] = (data[j] << 24) | (data[j + 1] << 16) | (data[j + 2] << 8) | (data[j + 3]);
    }
    
    #pragma unroll
    for (int i = 16; i < 64; ++i) {
        m[i] = SIG1(m[i - 2]) + m[i - 7] + SIG0(m[i - 15]) + m[i - 16];
    }
    
    a = state[0];
    b = state[1];
    c = state[2];
    d = state[3];
    e = state[4];
    f = state[5];
    g = state[6];
    h = state[7];
    
    #pragma unroll
    for (int i = 0; i < 64; ++i) {
        t1 = h + EP1(e) + CH(e, f, g) + K_SHA256[i] + m[i];
        t2 = EP0(a) + MAJ(a, b, c);
        h = g;
        g = f;
        f = e;
        e = d + t1;
        d = c;
        c = b;
        b = a;
        a = t1 + t2;
    }
    
    state[0] += a;
    state[1] += b;
    state[2] += c;
    state[3] += d;
    state[4] += e;
    state[5] += f;
    state[6] += g;
    state[7] += h;
}

__device__ void sha256(uint8_t hash[32], const uint8_t* data, uint32_t len) {
    uint32_t state[8] = {
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    };
    
    uint8_t block[64];
    uint32_t i = 0;
    
    // Process full blocks
    while (i + 64 <= len) {
        #pragma unroll
        for (int j = 0; j < 64; j++) {
            block[j] = data[i + j];
        }
        sha256_transform(state, block);
        i += 64;
    }
    
    // Padding
    uint32_t remaining = len - i;
    #pragma unroll
    for (uint32_t j = 0; j < remaining; j++) {
        block[j] = data[i + j];
    }
    block[remaining] = 0x80;
    
    if (remaining >= 56) {
        for (uint32_t j = remaining + 1; j < 64; j++) {
            block[j] = 0;
        }
        sha256_transform(state, block);
        for (int j = 0; j < 56; j++) {
            block[j] = 0;
        }
    } else {
        for (uint32_t j = remaining + 1; j < 56; j++) {
            block[j] = 0;
        }
    }
    
    // Append length in bits
    uint64_t bitlen = ((uint64_t)len) << 3;
    block[56] = (bitlen >> 56) & 0xFF;
    block[57] = (bitlen >> 48) & 0xFF;
    block[58] = (bitlen >> 40) & 0xFF;
    block[59] = (bitlen >> 32) & 0xFF;
    block[60] = (bitlen >> 24) & 0xFF;
    block[61] = (bitlen >> 16) & 0xFF;
    block[62] = (bitlen >> 8) & 0xFF;
    block[63] = bitlen & 0xFF;
    
    sha256_transform(state, block);
    
    // Output hash
    #pragma unroll
    for (int i = 0; i < 8; i++) {
        hash[i * 4] = (state[i] >> 24) & 0xFF;
        hash[i * 4 + 1] = (state[i] >> 16) & 0xFF;
        hash[i * 4 + 2] = (state[i] >> 8) & 0xFF;
        hash[i * 4 + 3] = state[i] & 0xFF;
    }
}

// ============================================================================
// RIPEMD160 Implementation
// ============================================================================

#define F(x, y, z) ((x) ^ (y) ^ (z))
#define G(x, y, z) (((x) & (y)) | (~(x) & (z)))
#define H(x, y, z) (((x) | ~(y)) ^ (z))
#define I(x, y, z) (((x) & (z)) | ((y) & ~(z)))
#define J(x, y, z) ((x) ^ ((y) | ~(z)))

#define ROTL(x, n) (((x) << (n)) | ((x) >> (32 - (n))))

__device__ void ripemd160_transform(uint32_t state[5], const uint8_t block[64]) {
    uint32_t al, bl, cl, dl, el;
    uint32_t ar, br, cr, dr, er;
    uint32_t t, x[16];
    
    // Convert block to words
    #pragma unroll
    for (int i = 0; i < 16; i++) {
        x[i] = (uint32_t)block[i * 4] |
               ((uint32_t)block[i * 4 + 1] << 8) |
               ((uint32_t)block[i * 4 + 2] << 16) |
               ((uint32_t)block[i * 4 + 3] << 24);
    }
    
    al = ar = state[0];
    bl = br = state[1];
    cl = cr = state[2];
    dl = dr = state[3];
    el = er = state[4];
    
    // Left rounds
    #define RL(a, b, c, d, e, f, k, r, s) \
        t = a + f(b, c, d) + x[r] + k; \
        a = ROTL(t, s) + e; \
        c = ROTL(c, 10);
    
    // Round 1 left
    RL(al, bl, cl, dl, el, F, 0x00000000, 0, 11);
    RL(el, al, bl, cl, dl, F, 0x00000000, 1, 14);
    RL(dl, el, al, bl, cl, F, 0x00000000, 2, 15);
    RL(cl, dl, el, al, bl, F, 0x00000000, 3, 12);
    RL(bl, cl, dl, el, al, F, 0x00000000, 4, 5);
    RL(al, bl, cl, dl, el, F, 0x00000000, 5, 8);
    RL(el, al, bl, cl, dl, F, 0x00000000, 6, 7);
    RL(dl, el, al, bl, cl, F, 0x00000000, 7, 9);
    RL(cl, dl, el, al, bl, F, 0x00000000, 8, 11);
    RL(bl, cl, dl, el, al, F, 0x00000000, 9, 13);
    RL(al, bl, cl, dl, el, F, 0x00000000, 10, 14);
    RL(el, al, bl, cl, dl, F, 0x00000000, 11, 15);
    RL(dl, el, al, bl, cl, F, 0x00000000, 12, 6);
    RL(cl, dl, el, al, bl, F, 0x00000000, 13, 7);
    RL(bl, cl, dl, el, al, F, 0x00000000, 14, 9);
    RL(al, bl, cl, dl, el, F, 0x00000000, 15, 8);
    
    // Round 2 left
    RL(el, al, bl, cl, dl, G, 0x5A827999, 7, 7);
    RL(dl, el, al, bl, cl, G, 0x5A827999, 4, 6);
    RL(cl, dl, el, al, bl, G, 0x5A827999, 13, 8);
    RL(bl, cl, dl, el, al, G, 0x5A827999, 1, 13);
    RL(al, bl, cl, dl, el, G, 0x5A827999, 10, 11);
    RL(el, al, bl, cl, dl, G, 0x5A827999, 6, 9);
    RL(dl, el, al, bl, cl, G, 0x5A827999, 15, 7);
    RL(cl, dl, el, al, bl, G, 0x5A827999, 3, 15);
    RL(bl, cl, dl, el, al, G, 0x5A827999, 12, 7);
    RL(al, bl, cl, dl, el, G, 0x5A827999, 0, 12);
    RL(el, al, bl, cl, dl, G, 0x5A827999, 9, 15);
    RL(dl, el, al, bl, cl, G, 0x5A827999, 5, 9);
    RL(cl, dl, el, al, bl, G, 0x5A827999, 2, 11);
    RL(bl, cl, dl, el, al, G, 0x5A827999, 14, 7);
    RL(al, bl, cl, dl, el, G, 0x5A827999, 11, 13);
    RL(el, al, bl, cl, dl, G, 0x5A827999, 8, 12);
    
    // Round 3 left
    RL(dl, el, al, bl, cl, H, 0x6ED9EBA1, 3, 11);
    RL(cl, dl, el, al, bl, H, 0x6ED9EBA1, 10, 13);
    RL(bl, cl, dl, el, al, H, 0x6ED9EBA1, 14, 6);
    RL(al, bl, cl, dl, el, H, 0x6ED9EBA1, 4, 7);
    RL(el, al, bl, cl, dl, H, 0x6ED9EBA1, 9, 14);
    RL(dl, el, al, bl, cl, H, 0x6ED9EBA1, 15, 9);
    RL(cl, dl, el, al, bl, H, 0x6ED9EBA1, 8, 13);
    RL(bl, cl, dl, el, al, H, 0x6ED9EBA1, 1, 15);
    RL(al, bl, cl, dl, el, H, 0x6ED9EBA1, 2, 14);
    RL(el, al, bl, cl, dl, H, 0x6ED9EBA1, 7, 8);
    RL(dl, el, al, bl, cl, H, 0x6ED9EBA1, 0, 13);
    RL(cl, dl, el, al, bl, H, 0x6ED9EBA1, 6, 6);
    RL(bl, cl, dl, el, al, H, 0x6ED9EBA1, 13, 5);
    RL(al, bl, cl, dl, el, H, 0x6ED9EBA1, 11, 12);
    RL(el, al, bl, cl, dl, H, 0x6ED9EBA1, 5, 7);
    RL(dl, el, al, bl, cl, H, 0x6ED9EBA1, 12, 5);
    
    // Round 4 left
    RL(cl, dl, el, al, bl, I, 0x8F1BBCDC, 1, 11);
    RL(bl, cl, dl, el, al, I, 0x8F1BBCDC, 9, 12);
    RL(al, bl, cl, dl, el, I, 0x8F1BBCDC, 11, 14);
    RL(el, al, bl, cl, dl, I, 0x8F1BBCDC, 10, 15);
    RL(dl, el, al, bl, cl, I, 0x8F1BBCDC, 0, 14);
    RL(cl, dl, el, al, bl, I, 0x8F1BBCDC, 8, 15);
    RL(bl, cl, dl, el, al, I, 0x8F1BBCDC, 12, 9);
    RL(al, bl, cl, dl, el, I, 0x8F1BBCDC, 4, 8);
    RL(el, al, bl, cl, dl, I, 0x8F1BBCDC, 13, 9);
    RL(dl, el, al, bl, cl, I, 0x8F1BBCDC, 3, 14);
    RL(cl, dl, el, al, bl, I, 0x8F1BBCDC, 7, 5);
    RL(bl, cl, dl, el, al, I, 0x8F1BBCDC, 15, 6);
    RL(al, bl, cl, dl, el, I, 0x8F1BBCDC, 14, 8);
    RL(el, al, bl, cl, dl, I, 0x8F1BBCDC, 5, 6);
    RL(dl, el, al, bl, cl, I, 0x8F1BBCDC, 6, 5);
    RL(cl, dl, el, al, bl, I, 0x8F1BBCDC, 2, 12);
    
    // Round 5 left
    RL(bl, cl, dl, el, al, J, 0xA953FD4E, 4, 9);
    RL(al, bl, cl, dl, el, J, 0xA953FD4E, 0, 15);
    RL(el, al, bl, cl, dl, J, 0xA953FD4E, 5, 5);
    RL(dl, el, al, bl, cl, J, 0xA953FD4E, 9, 11);
    RL(cl, dl, el, al, bl, J, 0xA953FD4E, 7, 6);
    RL(bl, cl, dl, el, al, J, 0xA953FD4E, 12, 8);
    RL(al, bl, cl, dl, el, J, 0xA953FD4E, 2, 13);
    RL(el, al, bl, cl, dl, J, 0xA953FD4E, 10, 12);
    RL(dl, el, al, bl, cl, J, 0xA953FD4E, 14, 5);
    RL(cl, dl, el, al, bl, J, 0xA953FD4E, 1, 12);
    RL(bl, cl, dl, el, al, J, 0xA953FD4E, 3, 13);
    RL(al, bl, cl, dl, el, J, 0xA953FD4E, 8, 14);
    RL(el, al, bl, cl, dl, J, 0xA953FD4E, 11, 11);
    RL(dl, el, al, bl, cl, J, 0xA953FD4E, 6, 8);
    RL(cl, dl, el, al, bl, J, 0xA953FD4E, 15, 5);
    RL(bl, cl, dl, el, al, J, 0xA953FD4E, 13, 6);
    
    // Right rounds (parallel)
    #define RR(a, b, c, d, e, f, k, r, s) \
        t = a + f(b, c, d) + x[r] + k; \
        a = ROTL(t, s) + e; \
        c = ROTL(c, 10);
    
    // Round 1 right
    RR(ar, br, cr, dr, er, J, 0x50A28BE6, 5, 8);
    RR(er, ar, br, cr, dr, J, 0x50A28BE6, 14, 9);
    RR(dr, er, ar, br, cr, J, 0x50A28BE6, 7, 9);
    RR(cr, dr, er, ar, br, J, 0x50A28BE6, 0, 11);
    RR(br, cr, dr, er, ar, J, 0x50A28BE6, 9, 13);
    RR(ar, br, cr, dr, er, J, 0x50A28BE6, 2, 15);
    RR(er, ar, br, cr, dr, J, 0x50A28BE6, 11, 15);
    RR(dr, er, ar, br, cr, J, 0x50A28BE6, 4, 5);
    RR(cr, dr, er, ar, br, J, 0x50A28BE6, 13, 7);
    RR(br, cr, dr, er, ar, J, 0x50A28BE6, 6, 7);
    RR(ar, br, cr, dr, er, J, 0x50A28BE6, 15, 8);
    RR(er, ar, br, cr, dr, J, 0x50A28BE6, 8, 11);
    RR(dr, er, ar, br, cr, J, 0x50A28BE6, 1, 14);
    RR(cr, dr, er, ar, br, J, 0x50A28BE6, 10, 14);
    RR(br, cr, dr, er, ar, J, 0x50A28BE6, 3, 12);
    RR(ar, br, cr, dr, er, J, 0x50A28BE6, 12, 6);
    
    // Round 2 right
    RR(er, ar, br, cr, dr, I, 0x5C4DD124, 6, 9);
    RR(dr, er, ar, br, cr, I, 0x5C4DD124, 11, 13);
    RR(cr, dr, er, ar, br, I, 0x5C4DD124, 3, 15);
    RR(br, cr, dr, er, ar, I, 0x5C4DD124, 7, 7);
    RR(ar, br, cr, dr, er, I, 0x5C4DD124, 0, 12);
    RR(er, ar, br, cr, dr, I, 0x5C4DD124, 13, 8);
    RR(dr, er, ar, br, cr, I, 0x5C4DD124, 5, 9);
    RR(cr, dr, er, ar, br, I, 0x5C4DD124, 10, 11);
    RR(br, cr, dr, er, ar, I, 0x5C4DD124, 14, 7);
    RR(ar, br, cr, dr, er, I, 0x5C4DD124, 15, 7);
    RR(er, ar, br, cr, dr, I, 0x5C4DD124, 8, 12);
    RR(dr, er, ar, br, cr, I, 0x5C4DD124, 12, 7);
    RR(cr, dr, er, ar, br, I, 0x5C4DD124, 4, 6);
    RR(br, cr, dr, er, ar, I, 0x5C4DD124, 9, 15);
    RR(ar, br, cr, dr, er, I, 0x5C4DD124, 1, 13);
    RR(er, ar, br, cr, dr, I, 0x5C4DD124, 2, 11);
    
    // Round 3 right
    RR(dr, er, ar, br, cr, H, 0x6D703EF3, 15, 9);
    RR(cr, dr, er, ar, br, H, 0x6D703EF3, 5, 7);
    RR(br, cr, dr, er, ar, H, 0x6D703EF3, 1, 15);
    RR(ar, br, cr, dr, er, H, 0x6D703EF3, 3, 11);
    RR(er, ar, br, cr, dr, H, 0x6D703EF3, 7, 8);
    RR(dr, er, ar, br, cr, H, 0x6D703EF3, 14, 6);
    RR(cr, dr, er, ar, br, H, 0x6D703EF3, 6, 6);
    RR(br, cr, dr, er, ar, H, 0x6D703EF3, 9, 14);
    RR(ar, br, cr, dr, er, H, 0x6D703EF3, 11, 12);
    RR(er, ar, br, cr, dr, H, 0x6D703EF3, 8, 13);
    RR(dr, er, ar, br, cr, H, 0x6D703EF3, 12, 5);
    RR(cr, dr, er, ar, br, H, 0x6D703EF3, 2, 14);
    RR(br, cr, dr, er, ar, H, 0x6D703EF3, 10, 13);
    RR(ar, br, cr, dr, er, H, 0x6D703EF3, 0, 13);
    RR(er, ar, br, cr, dr, H, 0x6D703EF3, 4, 7);
    RR(dr, er, ar, br, cr, H, 0x6D703EF3, 13, 5);
    
    // Round 4 right
    RR(cr, dr, er, ar, br, G, 0x7A6D76E9, 8, 15);
    RR(br, cr, dr, er, ar, G, 0x7A6D76E9, 6, 5);
    RR(ar, br, cr, dr, er, G, 0x7A6D76E9, 4, 8);
    RR(er, ar, br, cr, dr, G, 0x7A6D76E9, 1, 11);
    RR(dr, er, ar, br, cr, G, 0x7A6D76E9, 3, 14);
    RR(cr, dr, er, ar, br, G, 0x7A6D76E9, 11, 14);
    RR(br, cr, dr, er, ar, G, 0x7A6D76E9, 15, 6);
    RR(ar, br, cr, dr, er, G, 0x7A6D76E9, 0, 14);
    RR(er, ar, br, cr, dr, G, 0x7A6D76E9, 5, 6);
    RR(dr, er, ar, br, cr, G, 0x7A6D76E9, 12, 9);
    RR(cr, dr, er, ar, br, G, 0x7A6D76E9, 2, 12);
    RR(br, cr, dr, er, ar, G, 0x7A6D76E9, 13, 9);
    RR(ar, br, cr, dr, er, G, 0x7A6D76E9, 9, 12);
    RR(er, ar, br, cr, dr, G, 0x7A6D76E9, 7, 5);
    RR(dr, er, ar, br, cr, G, 0x7A6D76E9, 10, 15);
    RR(cr, dr, er, ar, br, G, 0x7A6D76E9, 14, 8);
    
    // Round 5 right
    RR(br, cr, dr, er, ar, F, 0x00000000, 12, 8);
    RR(ar, br, cr, dr, er, F, 0x00000000, 15, 5);
    RR(er, ar, br, cr, dr, F, 0x00000000, 10, 12);
    RR(dr, er, ar, br, cr, F, 0x00000000, 4, 9);
    RR(cr, dr, er, ar, br, F, 0x00000000, 1, 12);
    RR(br, cr, dr, er, ar, F, 0x00000000, 5, 5);
    RR(ar, br, cr, dr, er, F, 0x00000000, 8, 14);
    RR(er, ar, br, cr, dr, F, 0x00000000, 7, 6);
    RR(dr, er, ar, br, cr, F, 0x00000000, 6, 8);
    RR(cr, dr, er, ar, br, F, 0x00000000, 2, 13);
    RR(br, cr, dr, er, ar, F, 0x00000000, 13, 6);
    RR(ar, br, cr, dr, er, F, 0x00000000, 14, 5);
    RR(er, ar, br, cr, dr, F, 0x00000000, 0, 15);
    RR(dr, er, ar, br, cr, F, 0x00000000, 3, 13);
    RR(cr, dr, er, ar, br, F, 0x00000000, 9, 11);
    RR(br, cr, dr, er, ar, F, 0x00000000, 11, 11);
    
    t = state[1] + cl + dr;
    state[1] = state[2] + dl + er;
    state[2] = state[3] + el + ar;
    state[3] = state[4] + al + br;
    state[4] = state[0] + bl + cr;
    state[0] = t;
}

__device__ void ripemd160(uint8_t hash[20], const uint8_t* data, uint32_t len) {
    uint32_t state[5] = {0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0};
    
    uint8_t block[64];
    uint32_t i = 0;
    
    // Process full blocks
    while (i + 64 <= len) {
        #pragma unroll
        for (int j = 0; j < 64; j++) {
            block[j] = data[i + j];
        }
        ripemd160_transform(state, block);
        i += 64;
    }
    
    // Padding
    uint32_t remaining = len - i;
    for (uint32_t j = 0; j < remaining; j++) {
        block[j] = data[i + j];
    }
    block[remaining] = 0x80;
    
    if (remaining >= 56) {
        for (uint32_t j = remaining + 1; j < 64; j++) {
            block[j] = 0;
        }
        ripemd160_transform(state, block);
        for (int j = 0; j < 56; j++) {
            block[j] = 0;
        }
    } else {
        for (uint32_t j = remaining + 1; j < 56; j++) {
            block[j] = 0;
        }
    }
    
    // Append length in bits (little-endian)
    uint64_t bitlen = ((uint64_t)len) << 3;
    block[56] = bitlen & 0xFF;
    block[57] = (bitlen >> 8) & 0xFF;
    block[58] = (bitlen >> 16) & 0xFF;
    block[59] = (bitlen >> 24) & 0xFF;
    block[60] = (bitlen >> 32) & 0xFF;
    block[61] = (bitlen >> 40) & 0xFF;
    block[62] = (bitlen >> 48) & 0xFF;
    block[63] = (bitlen >> 56) & 0xFF;
    
    ripemd160_transform(state, block);
    
    // Output hash (little-endian)
    #pragma unroll
    for (int i = 0; i < 5; i++) {
        hash[i * 4] = state[i] & 0xFF;
        hash[i * 4 + 1] = (state[i] >> 8) & 0xFF;
        hash[i * 4 + 2] = (state[i] >> 16) & 0xFF;
        hash[i * 4 + 3] = (state[i] >> 24) & 0xFF;
    }
}

// ============================================================================
// Bitcoin Hash160: RIPEMD160(SHA256(data))
// ============================================================================
__device__ void hash160(uint8_t output[20], const uint8_t* data, uint32_t len) {
    uint8_t sha_hash[32];
    sha256(sha_hash, data, len);
    ripemd160(output, sha_hash, 32);
}

#endif // HASH_FUNCTIONS_CUH
