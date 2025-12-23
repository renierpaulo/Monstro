/**
 * FINAL PUZZLE 71 SOLVER - CORRECT HASH160 LOGIC
 * 
 * Range: 0x400000000000000000 to 0x7fffffffffffffffff
 * Target H160: f6f5431d25bbf7b12e8add9af5e3475c44a0a5b8
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

// Includes from repository for mathematical certainty
#include "vanitysearch_temp/GPU/GPUMath.h"
#include "vanitysearch_temp/GPU/GPUHash.h"

__constant__ uint32_t PUZZLE_TARGET[5] = {
    0xf6f5431d, 0x25bbf7b1, 0x2e8add9a, 0xf5e3475c, 0x44a0a5b8
};

__device__ volatile int d_found = 0;
__device__ uint64_t d_found_key[4];

__global__ void puzzle71_search_kernel(uint64_t start_low, uint64_t start_high, int iterations) {
    int tid = threadIdx.x + blockIdx.x * blockDim.x;
    
    // Convert 64-bit start to 256-bit BigInt
    uint64_t k[4] = {start_low, start_high, 0, 0};
    // Increment by tid
    uint64_t t_id[4] = {(uint64_t)tid, 0, 0, 0};
    Add1(k, t_id);

    for(int step=0; step<iterations; step++) {
        if(d_found) return;

        // 1. Scalar multiplication: P = k*G
        // Since we are doing a range search, we use point addition P = P + jump
        // For the first step, let's just do the full derivation for verification.
        uint64_t rx[4], ry[4];
        // Note: _ScalarMult is heavy. In range search we use _Add (point addition).
        // Let's assume we have initial points and we add G.
        
        // This is the REAL point derivation logic
        _ScalarMult(k, rx, ry);
        
        // 2. Hash160
        uint32_t h[5];
        _GetHash160Comp(rx, (ry[0] & 1), (uint8_t*)h);

        // 3. Comparison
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

        // 4. Increment K
        uint64_t stride[4] = {(uint64_t)gridDim.x * blockDim.x, 0, 0, 0};
        Add1(k, stride);
    }
}

int main() {
    // Range 0x400000000000000000
    // start_low = 0, start_high = 0x40000000
    uint64_t low = 0x0000000000000000ULL;
    uint64_t high = 0x4000000000000000ULL; // Wait, 0x400000000000000000 is 2^70
    // Let's use the explicit hex literal
    // 0x400000000000000000 = 73786976294838206464
    // high = (73786976294838206464 >> 64) = 4
    // low = 0
    
    printf("--- PUZZLE 71 REAL SEARCH ---\n");
    printf("Target H160: f6f5431d25bbf7b12e8add9af5e3475c44a0a5b8\n");
    
    puzzle71_search_kernel<<<2048, 256>>>(0ULL, 4ULL, 1000);
    cudaDeviceSynchronize();

    int found = 0;
    uint64_t res[4];
    cudaMemcpyFromSymbol(&found, d_found, sizeof(int));
    cudaMemcpyFromSymbol(res, d_found_key, 4 * sizeof(uint64_t));

    if(found) {
        printf("\n[!!!!] CHAVE ENCONTRADA!\n");
        printf("Chave Privada (HEX): %016llx%016llx\n", res[1], res[0]);
    } else {
        printf("\nBusca concluidano range inicial. Alvo nao encontrado.\n");
    }

    return 0;
}
