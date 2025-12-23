/**
 * PUZZLE 71 TRANSPARENT SCANNER
 * Mostra exatamente o que a GPU está calculando chave a chave.
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

#include "GPUGroup.h"
#include "GPUMath.h"
#include "GPUHash.h"

// Amostra enviada da GPU para o CPU
struct DebugInfo {
    uint64_t k[5];     // Chave privada (256-bit)
    uint32_t h160[5];  // Hash160 (20 bytes)
};

__device__ volatile int d_found = 0;
__device__ uint64_t d_res_key[5];

__global__ void scan_and_sample_kernel(uint64_t* start_x, uint64_t* start_y, uint64_t* start_k, DebugInfo* samples) {
    int tid = threadIdx.x + blockIdx.x * blockDim.x;
    
    // Cada thread começa no seu ponto (Simplificado para este teste de amostragem)
    // No solver de 100G, usamos adição de pontos. Aqui faremos a derivação direta
    // para garantir que a amostragem seja 100% fiel à chave.
    
    uint64_t k[5];
    for(int i=0; i<5; i++) k[i] = start_k[i];
    uint64_t t_id[5] = {(uint64_t)tid, 0, 0, 0, 0};
    Add1(k, t_id);
    
    // Vamos tirar uma amostra dos primeiros 10 threads
    if(tid < 10) {
        uint64_t rx[5], ry[5];
        // Para o sampler, usamos ScalarMult para garantir que o X,Y bata com a chave k exibida
        _ScalarMult(k, rx, ry);
        
        uint32_t h[5];
        _GetHash160Comp(rx, (uint8_t)(ry[0] & 1), (uint8_t*)h);
        
        for(int i=0; i<5; i++) {
            samples[tid].k[i] = k[i];
            samples[tid].h160[i] = h[i];
        }
    }
}

int main() {
    // Chave Inicial Range 71: 0x400000000000000000
    uint64_t start_k[5] = {0, 0x40, 0, 0, 0}; 
    
    // Coordenadas calculadas no Python para 2^70
    uint64_t h_x[5] = {0x27170923e8bee8b6ULL, 0x79020d47ecfbc8d2ULL, 0x081e142018f8aaedULL, 0xa91d1f5cee87b7f3ULL, 0};
    uint64_t h_y[5] = {0x5003d16aa41064c1ULL, 0xf800569f628cb225ULL, 0x15a7189c8dddad3bULL, 0x748a324ee2df8ee1ULL, 0};

    uint64_t *d_x, *d_y, *d_k;
    cudaMalloc(&d_x, 40); cudaMalloc(&d_y, 40); cudaMalloc(&d_k, 40);
    cudaMemcpy(d_x, h_x, 40, cudaMemcpyHostToDevice);
    cudaMemcpy(d_y, h_y, 40, cudaMemcpyHostToDevice);
    cudaMemcpy(d_k, start_k, 40, cudaMemcpyHostToDevice);

    DebugInfo *d_samples;
    cudaMalloc(&d_samples, 10 * sizeof(DebugInfo));

    printf("--- SCANNER TRANSPARENTE PUZZLE 71 ---\n");
    printf("Iniciando em: 0x400000000000000000\n\n");

    scan_and_sample_kernel<<<1, 256>>>(d_x, d_y, d_k, d_samples);
    cudaDeviceSynchronize();

    DebugInfo h_samples[10];
    cudaMemcpy(h_samples, d_samples, 10 * sizeof(DebugInfo), cudaMemcpyDeviceToHost);

    for(int i=0; i<5; i++) {
        printf("STEP #%d:\n", i);
        printf("  CHAVE PRIVADA: %llx%016llx\n", h_samples[i].k[1], h_samples[i].k[0]);
        printf("  HASH160 GPU:   ");
        for(int j=0; j<5; j++) {
            uint32_t v = h_samples[i].h160[j];
            printf("%02x%02x%02x%02x", (v & 0xFF), (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF);
        }
        printf("\n\n");
    }

    return 0;
}
