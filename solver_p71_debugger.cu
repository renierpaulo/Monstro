/**
 * PUZZLE 71 DEBUGGER - LIVE SAMPLE
 * Este programa mostra a chave privada e o Hash160 real calculado pela GPU.
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

// Includes originais e verificados
#include "GPUGroup.h"
#include "GPUMath.h"
#include "GPUHash.h"

// Estrutura para capturar amostras da GPU
struct Sample {
    uint64_t priv[4];
    uint32_t hash[5];
};

__global__ void debug_hash_kernel(uint64_t low, uint64_t mid, Sample* samples) {
    int tid = threadIdx.x; // Usaremos apenas os primeiros threads para o sample
    
    // k = Range Start + tid
    uint64_t k[5] = {low + tid, mid, 0, 0, 0};
    
    // 1. Derivação de Ponto (k * G)
    uint64_t rx[5], ry[5];
    _ScalarMult(k, rx, ry);
    
    // 2. Cálculo do Hash160 (Chave Pública Comprimida)
    uint32_t h[5];
    _GetHash160Comp(rx, (uint8_t)(ry[0] & 1), (uint8_t*)h);
    
    // Salva a amostra para o CPU ler
    if(tid < 5) {
        for(int i=0; i<4; i++) samples[tid].priv[i] = k[i];
        for(int i=0; i<5; i++) samples[tid].hash[i] = h[i];
    }
}

int main() {
    // Puzzle 71 Start: 0x400000000000000000
    uint64_t start_low = 0x0ULL;
    uint64_t start_mid = 0x40ULL; 

    printf("--- PUZZLE 71 DEBUGGER: AMOSTRAGEM DE BUSCA ---\n");
    printf("Range Inicial: %llx%016llx\n\n", start_mid, start_low);

    Sample* d_samples;
    cudaMalloc(&d_samples, 5 * sizeof(Sample));
    
    debug_hash_kernel<<<1, 32>>>(start_low, start_mid, d_samples);
    cudaDeviceSynchronize();
    
    Sample h_samples[5];
    cudaMemcpy(h_samples, d_samples, 5 * sizeof(Sample), cudaMemcpyDeviceToHost);

    for(int i=0; i<5; i++) {
        printf("AMOSTRA #%d:\n", i+1);
        printf("  Chave Privada: %llx%016llx\n", h_samples[i].priv[1], h_samples[i].priv[0]);
        printf("  Hash160 Gerado: ");
        for(int j=0; j<5; j++) printf("%08x", h_samples[i].hash[j]);
        printf("\n\n");
    }

    printf("----------------------------------------------\n");
    printf("Verifique se o Hash160 gerado acima coincide com o esperado para estas chaves.\n");

    return 0;
}
