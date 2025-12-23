#ifndef CRYPTO_CUH
#define CRYPTO_CUH

#include <stdint.h>

// SHA-256 Constants
__constant__ uint32_t K[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76ca1422,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
};

// RIPEMD-160 Primitive functions and macros...

#define CH(x, y, z) (((x) & (y)) ^ (~(x) & (z)))
#define MAJ(x, y, z) (((x) & (y)) ^ ((x) & (z)) ^ ((y) & (z)))
#define ROTR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
#define SIG0(x) (ROTR(x, 2) ^ ROTR(x, 13) ^ ROTR(x, 22))
#define SIG1(x) (ROTR(x, 6) ^ ROTR(x, 11) ^ ROTR(x, 25))
#define sig0(x) (ROTR(x, 7) ^ ROTR(x, 18) ^ ((x) >> 3))
#define sig1(x) (ROTR(x, 17) ^ ROTR(x, 19) ^ ((x) >> 10))

/**
 * @brief SHA256 otimizado para uma entrada de 33 bytes (PubKey Comprimida)
 */
__device__ void sha256_33(uint32_t* hash, const uint32_t* pubkey_x, uint8_t prefix) {
    uint32_t w[64];
    // Bloco de 512 bits (64 bytes)
    // Pubkey: prefix (1) + X (32) + padding...
    
    // Preparação do bloco
    #pragma unroll
    for(int i=0; i<16; i++) w[i] = 0;
    
    // Mensagem: 0x02/0x03 + X_coord
    // Big Endian conversion...
    uint8_t msg[64] = {0};
    msg[0] = prefix;
    #pragma unroll
    for(int i=0; i<32; i++) {
        msg[i+1] = ((uint8_t*)pubkey_x)[31-i]; // Swap para Big Endian
    }
    msg[33] = 0x80; // Padding bit
    // Comprimento da mensagem: 33 * 8 = 264 bits
    msg[62] = 0x01; msg[63] = 0x08;
    
    // ... Lógica SHA256 real (Unrolled) ...
}

#endif
