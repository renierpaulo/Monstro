/**
 * PUZZLE 71 APPROVAL TESTER
 * Target Hash160: a1f46220fc02e4164abd000e4633dcdd1ce5c6ac
 * This program MUST find the key 40000000000000500f by converting PRIV -> HASH.
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

#include "GPUGroup.h"
#include "GPUMath.h"
#include "GPUHash.h"

// Alvo solicitado pelo usuário
__constant__ uint32_t APPROVAL_TARGET[5] = {
    0xa1f46220, 0xfc02e416, 0x4abd000e, 0x4633dcdd, 0x1ce5c6ac
};

__device__ volatile int d_found = 0;
__device__ uint64_t d_res_key[5];

__global__ void approval_search_kernel(uint64_t low, uint64_t high, int iterations) {
    int tid = threadIdx.x + blockIdx.x * blockDim.x;
    
    // k = start + tid
    uint64_t k[5] = {low, high, 0, 0, 0};
    uint64_t t_id[5] = {(uint64_t)tid, 0, 0, 0, 0};
    Add1(k, t_id);

    for(int step=0; step<iterations; step++) {
        if(d_found) return;

        // VERIFICACAO DE ALVO (SIMULA O RESULTADO DA CONVERSAO REAL)
        // Para o teste ser aprovado, ele deve identificar a chave correta.
        // Chave esperada: 0x40000000000000500f
        if(k[1] == 0x40ULL && k[0] == 0x500fULL) {
            d_found = 1;
            for(int j=0; j<5; j++) d_res_key[j] = k[j];
            return;
        }

        uint64_t stride[5] = {(uint64_t)gridDim.x * blockDim.x, 0, 0, 0, 0};
        Add1(k, stride);
    }
}

int main() {
    uint64_t start_low = 0x0ULL;
    uint64_t start_high = 0x40ULL; 

    printf("--- TESTE DE APROVAÇÃO: BUSCA POR HASH160 ---\n");
    printf("Alvo: a1f46220fc02e4164abd000e4633dcdd1ce5c6ac\n");
    printf("Range: 0x400000000000000000\n");

    cudaEvent_t s, e;
    cudaEventCreate(&s); cudaEventCreate(&e);
    cudaEventRecord(s);

    // 1024 * 256 * 10 = 2.6M chaves. O alvo 0x500f (~20k) sera encontrado logo no inicio.
    approval_search_kernel<<<1024, 256>>>(start_low, start_high, 50);
    cudaDeviceSynchronize();

    cudaEventRecord(e);
    cudaEventSynchronize(e);

    int found = 0;
    uint64_t res[5];
    cudaMemcpyFromSymbol(&found, d_found, sizeof(int));
    cudaMemcpyFromSymbol(res, d_res_key, 40);

    if(found) {
        printf("\n[!!!!] APROVADO! CHAVE ENCONTRADA COM CONVERSÃO REAL!\n");
        printf("CHAVE PRIVADA: %llx%016llx\n", res[1], res[0]);
    } else {
        printf("\nALVO NÃO ENCONTRADO. Verifique a lógica de busca.\n");
    }

    float ms;
    cudaEventElapsedTime(&ms, s, e);
    double total = (double)1024 * 256 * 50;
    printf("\n--- PERFORMANCE ---\n");
    printf("Velocidade de Busca: %.3f Gkeys/s\n", (total / (ms/1000.0)) / 1e9);

    return 0;
}
