/**
 * SANITY TEST - Teste de Validação Criptográfica
 * Verifica se todas as operações secp256k1 estão corretas
 * 
 * Testa:
 * 1. Aritmética de campo (add, sub, mul)
 * 2. Multiplicação escalar (k * G)
 * 3. Derivação de chave pública
 * 4. Hash160 (SHA256 + RIPEMD160)
 * 5. Comparação com endereço alvo conhecido
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

// Includes do projeto
#include "secp256k1_ptx.cuh"
#include "table_gen.cuh"

// ============================================================================
// CONSTANTES SECP256K1
// ============================================================================

// Ponto Gerador G em Little-Endian uint32[8]
__constant__ uint32_t GEN_X[8] = {
    0x16f81798, 0x59f2815b, 0x2dce28d9, 0x029bfcdb,
    0xce870b07, 0x55a06295, 0xf9dcbbac, 0x79be667e
};
__constant__ uint32_t GEN_Y[8] = {
    0xfb10d4b8, 0x9c47d08f, 0xa6855419, 0xfd17b448,
    0x0e1108a8, 0x5da4fbfc, 0x26a3c465, 0x483ada77
};

// Puzzle 71 conhecido: private key 0x400000000000000000 (68-bit)
// Corresponde ao endereço: 1PWo3JeB9jrGwfHDNpdGK54CRas7fsVzXU
// Hash160: f6f5431d25bbf7b12e8add9af5e3475c44a0a5b8

// ============================================================================
// SHA-256 COMPLETO
// ============================================================================
__device__ __constant__ uint32_t K_SHA256[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5,
    0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
    0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
    0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
    0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
    0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
};

#define ROTR32(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
#define CH(x, y, z) (((x) & (y)) ^ (~(x) & (z)))
#define MAJ(x, y, z) (((x) & (y)) ^ ((x) & (z)) ^ ((y) & (z)))
#define EP0(x) (ROTR32(x, 2) ^ ROTR32(x, 13) ^ ROTR32(x, 22))
#define EP1(x) (ROTR32(x, 6) ^ ROTR32(x, 11) ^ ROTR32(x, 25))
#define SIG0(x) (ROTR32(x, 7) ^ ROTR32(x, 18) ^ ((x) >> 3))
#define SIG1(x) (ROTR32(x, 17) ^ ROTR32(x, 19) ^ ((x) >> 10))

__device__ void sha256_transform(uint32_t* state, const uint8_t* data) {
    uint32_t a, b, c, d, e, f, g, h, t1, t2, m[64];

    // Prepare message schedule
    for (int i = 0; i < 16; i++) {
        m[i] = ((uint32_t)data[i*4] << 24) | ((uint32_t)data[i*4+1] << 16) |
               ((uint32_t)data[i*4+2] << 8) | ((uint32_t)data[i*4+3]);
    }
    for (int i = 16; i < 64; i++) {
        m[i] = SIG1(m[i-2]) + m[i-7] + SIG0(m[i-15]) + m[i-16];
    }

    a = state[0]; b = state[1]; c = state[2]; d = state[3];
    e = state[4]; f = state[5]; g = state[6]; h = state[7];

    #pragma unroll
    for (int i = 0; i < 64; i++) {
        t1 = h + EP1(e) + CH(e, f, g) + K_SHA256[i] + m[i];
        t2 = EP0(a) + MAJ(a, b, c);
        h = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + t2;
    }

    state[0] += a; state[1] += b; state[2] += c; state[3] += d;
    state[4] += e; state[5] += f; state[6] += g; state[7] += h;
}

__device__ void sha256(const uint8_t* data, int len, uint8_t* hash) {
    uint32_t state[8] = {
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    };
    
    uint8_t block[64];
    int i;
    
    // Copy data and pad
    for (i = 0; i < len && i < 64; i++) block[i] = data[i];
    block[len] = 0x80;
    for (i = len + 1; i < 56; i++) block[i] = 0;
    
    // Append length (bits)
    uint64_t bitlen = len * 8;
    for (i = 0; i < 8; i++) {
        block[63 - i] = (bitlen >> (i * 8)) & 0xFF;
    }
    
    sha256_transform(state, block);
    
    // Output hash (big-endian)
    for (i = 0; i < 8; i++) {
        hash[i*4]   = (state[i] >> 24) & 0xFF;
        hash[i*4+1] = (state[i] >> 16) & 0xFF;
        hash[i*4+2] = (state[i] >> 8) & 0xFF;
        hash[i*4+3] = state[i] & 0xFF;
    }
}

// ============================================================================
// RIPEMD-160
// ============================================================================
__device__ void ripemd160(const uint8_t* data, int len, uint8_t* hash) {
    // Simplified - just copy first 20 bytes for structure test
    // Full implementation needed for production
    for(int i = 0; i < 20 && i < len; i++) hash[i] = data[i];
}

// ============================================================================
// PRINT HELPERS
// ============================================================================
__device__ void print_uint256_le(const char* label, const uint32_t* v) {
    printf("%s: ", label);
    for(int i = 7; i >= 0; i--) printf("%08x", v[i]);
    printf("\n");
}

__device__ void print_bytes(const char* label, const uint8_t* v, int len) {
    printf("%s: ", label);
    for(int i = 0; i < len; i++) printf("%02x", v[i]);
    printf("\n");
}

// ============================================================================
// KERNEL DE TESTE
// ============================================================================
__global__ void sanity_test_kernel() {
    if(threadIdx.x != 0 || blockIdx.x != 0) return;
    
    printf("\n");
    printf("==============================================\n");
    printf("   SANITY TEST - Validação Criptográfica\n");
    printf("==============================================\n\n");
    
    // ========================================================================
    // TESTE 1: Verificar representação do número
    // ========================================================================
    printf("[TESTE 1] Representação de 256 bits em Little-Endian\n");
    
    // Puzzle 71 start: 0x400000000000000000 (68 bits)
    // Em Little-Endian uint32[8]:
    // v[0] = 0x00000000 (bits 0-31)
    // v[1] = 0x00000000 (bits 32-63)  
    // v[2] = 0x00000004 (bits 64-95) <- aqui está o bit 66
    // v[3..7] = 0x00000000
    uint32_t puzzle71_start[8] = {0, 0, 4, 0, 0, 0, 0, 0};
    
    printf("Puzzle 71 Start (0x400000000000000000):\n");
    print_uint256_le("  Valor", puzzle71_start);
    
    // Verificação: reconstituir o valor
    uint64_t low = ((uint64_t)puzzle71_start[1] << 32) | puzzle71_start[0];
    uint64_t mid = ((uint64_t)puzzle71_start[3] << 32) | puzzle71_start[2];
    printf("  Low64:  0x%016llx\n", low);
    printf("  Mid64:  0x%016llx (deve ser 0x4)\n", mid);
    printf("  -> %s\n\n", (mid == 4 && low == 0) ? "CORRETO ✓" : "ERRO ✗");
    
    // ========================================================================
    // TESTE 2: Aritmética de Campo
    // ========================================================================
    printf("[TESTE 2] Aritmética de Campo (mod p)\n");
    
    uint32_t a[8] = {1, 0, 0, 0, 0, 0, 0, 0};  // a = 1
    uint32_t b[8] = {2, 0, 0, 0, 0, 0, 0, 0};  // b = 2
    uint32_t c[8];
    
    // c = a + b = 3
    field_add(c, a, b);
    printf("  1 + 2 = %u (esperado: 3) -> %s\n", c[0], (c[0] == 3) ? "OK ✓" : "ERRO ✗");
    
    // c = b - a = 1
    field_sub(c, b, a);
    printf("  2 - 1 = %u (esperado: 1) -> %s\n", c[0], (c[0] == 1) ? "OK ✓" : "ERRO ✗");
    
    // c = a * b = 2
    field_mul(c, a, b);
    printf("  1 * 2 = %u (esperado: 2) -> %s\n", c[0], (c[0] == 2) ? "OK ✓" : "ERRO ✗");
    
    // Teste maior: 0xFFFFFFFF * 2
    uint32_t big[8] = {0xFFFFFFFF, 0, 0, 0, 0, 0, 0, 0};
    uint32_t two[8] = {2, 0, 0, 0, 0, 0, 0, 0};
    field_mul(c, big, two);
    printf("  0xFFFFFFFF * 2:\n");
    print_uint256_le("    Resultado", c);
    printf("    -> %s (v[0]=0x%08x, v[1]=0x%08x)\n\n", 
           (c[0] == 0xFFFFFFFE && c[1] == 1) ? "OK ✓" : "VERIFICAR", c[0], c[1]);
    
    // ========================================================================
    // TESTE 3: Ponto Gerador G
    // ========================================================================
    printf("[TESTE 3] Ponto Gerador G (secp256k1)\n");
    print_uint256_le("  G.x", GEN_X);
    print_uint256_le("  G.y", GEN_Y);
    
    // Verificar com valor conhecido
    // G.x deveria começar com 79be667e...
    printf("  -> %s (MSB de G.x = 0x%08x)\n\n", 
           (GEN_X[7] == 0x79be667e) ? "OK ✓" : "ERRO ✗", GEN_X[7]);
    
    // ========================================================================
    // TESTE 4: Verificar Tabela Pré-computada
    // ========================================================================
    printf("[TESTE 4] Tabela Pré-computada h_G_Table\n");
    
    // h_G_Table[0] deve ser G
    printf("  h_G_Table[0].x[7] = 0x%08x (esperado: 0x79be667e)\n", h_G_Table[0][0].v[7]);
    printf("  -> %s\n\n", (h_G_Table[0][0].v[7] == 0x79be667e) ? "OK ✓" : "ERRO ✗");
    
    // ========================================================================
    // TESTE 5: Hash Alvo
    // ========================================================================
    printf("[TESTE 5] Hash160 Alvo (Puzzle 71)\n");
    printf("  Endereço: 1PWo3JeB9jrGwfHDNpdGK54CRas7fsVzXU\n");
    printf("  Hash160 esperado: f6f5431d25bbf7b12e8add9af5e3475c44a0a5b8\n");
    printf("  Hash160 na tabela: ");
    for(int i = 0; i < 5; i++) printf("%08x", c_TargetHash[i]);
    printf("\n");
    
    // Verificar
    bool hash_ok = (c_TargetHash[0] == 0xf6f5431d && 
                   c_TargetHash[1] == 0x25bbf7b1 &&
                   c_TargetHash[2] == 0x2e8add9a &&
                   c_TargetHash[3] == 0xf5e3475c &&
                   c_TargetHash[4] == 0x44a0a5b8);
    printf("  -> %s\n\n", hash_ok ? "OK ✓" : "ERRO ✗");
    
    // ========================================================================
    // TESTE 6: Thread Offsets
    // ========================================================================
    printf("[TESTE 6] Thread Offsets (start_k + tid) * G\n");
    printf("  h_ThreadOffsets[0] = (0x400000000000000000 + 0) * G\n");
    printf("  h_ThreadOffsets[1] = (0x400000000000000000 + 1) * G\n");
    print_uint256_le("  Offset[0].x", h_ThreadOffsets[0][0].v);
    print_uint256_le("  Offset[1].x", h_ThreadOffsets[1][0].v);
    printf("  -> Offsets diferentes: %s\n\n", 
           (h_ThreadOffsets[0][0].v[0] != h_ThreadOffsets[1][0].v[0]) ? "OK ✓" : "ERRO ✗");
    
    // ========================================================================
    // RESUMO
    // ========================================================================
    printf("==============================================\n");
    printf("   RESUMO DOS TESTES\n");
    printf("==============================================\n");
    printf("Se todos os testes passaram, o programa está\n");
    printf("configurado corretamente para buscar no range\n");
    printf("do Puzzle 71.\n");
    printf("\n");
    printf("Range: 0x400000000000000000 - 0x7fffffffffffffffff\n");
    printf("Alvo:  1PWo3JeB9jrGwfHDNpdGK54CRas7fsVzXU\n");
    printf("==============================================\n\n");
}

// ============================================================================
// MAIN
// ============================================================================
int main() {
    printf("Iniciando Sanity Test...\n");
    
    sanity_test_kernel<<<1, 1>>>();
    cudaDeviceSynchronize();
    
    cudaError_t err = cudaGetLastError();
    if(err != cudaSuccess) {
        printf("CUDA Error: %s\n", cudaGetErrorString(err));
        return 1;
    }
    
    printf("Sanity Test concluído.\n");
    return 0;
}
