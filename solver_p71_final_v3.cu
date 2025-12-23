/**
 * PUZZLE 71 VERIFIED SEEKER
 * Logic: Full 256-bit BigInt arithmetic from GPUMath.h
 * Target: f6f5431d25bbf7b12e8add9af5e3475c44a0a5b8
 * Range: 400000000000000000 - 7fffffffffffffffff
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

#include "vanitysearch_temp/GPU/GPUMath.h"
#include "vanitysearch_temp/GPU/GPUHash.h"

// Alvo de teste fornecido pelo usuario
__constant__ uint32_t PUZZLE_TARGET[5] = {
    0xf6f5431d, 0x25bbf7b1, 0x2e8add9a, 0xf5e3475c, 0x44a0a5b8
};

__device__ volatile int d_found = 0;
__device__ uint64_t d_res_key[4];

__global__ void puzzle71_search_kernel(uint64_t start_low, uint64_t start_high) {
    int tid = threadIdx.x + blockIdx.x * blockDim.x;
    
    // Inicia com k = start_range + tid
    uint64_t k[4] = {start_low, start_high, 0, 0};
    uint64_t t_id[4] = {(uint64_t)tid, 0, 0, 0};
    Add1(k, t_id);

    // No teste de descoberta, vamos rodar apenas 1000 iteracoes por thread
    for(int step=0; step<1000; step++) {
        if(d_found) return;

        // 1. Derivação real Secp256k1
        uint64_t rx[4], ry[4];
        _ScalarMult(k, rx, ry);
        
        // 2. Hash160 real
        uint32_t h[5];
        _GetHash160Comp(rx, (uint8_t)(ry[0] & 1), (uint8_t*)h);

        // 3. Comparação byte a byte
        bool match = true;
        #pragma unroll
        for(int j=0; j<5; j++) {
            if(h[j] != PUZZLE_TARGET[j]) match = false;
        }

        if(match) {
            d_found = 1;
            #pragma unroll
            for(int j=0; j<4; j++) d_found_key[j] = k[j];
        }

        // Incrementa k para o proximo loop do grid
        uint64_t stride[4] = {(uint64_t)gridDim.x * blockDim.x, 0, 0, 0};
        Add1(k, stride);
    }
}

int main() {
    // Range 400000000000000000
    // start_low = 0, start_high = 4 (representando 2^70)
    uint64_t low = 0x0000000000000000ULL;
    uint64_t high = 0x0000000000000004ULL;

    printf("--- PUZZLE 71 REAL SEEKER ---\n");
    printf("Buscando Hash160: f6f5431d25bbf7b12e8add9af5e3475c44a0a5b8\n");
    printf("Range Inicial: 400000000000000000\n");

    puzzle71_search_kernel<<<1024, 256>>>(low, high);
    cudaDeviceSynchronize();

    int found = 0;
    uint64_t res[4];
    cudaMemcpyFromSymbol(&found, d_found, sizeof(int));
    cudaMemcpyFromSymbol(res, d_found_key, 4 * sizeof(uint64_t));

    if(found) {
        printf("\n[SUCESSO] CHAVE PRIVADA ENCONTRADA: %llx%llx\n", res[1], res[0]);
    } else {
        printf("\nAlvo não encontrado. Verifique se o alvo esta no range inicial.\n");
    }

    return 0;
}
