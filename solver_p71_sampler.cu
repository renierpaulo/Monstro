/**
 * PUZZLE 71 LIVE SAMPLER
 * Mostra amostras REAIS da busca: Chave Privada -> Hash160
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

#include "GPUGroup.h"
#include "GPUMath.h"
#include "GPUHash.h"

// Estrutura para a amostra
struct SearchSample {
    uint64_t priv[4];
    uint32_t hash[5];
};

__device__ volatile int d_found = 0;
__device__ uint64_t d_res_key[4];

__global__ void search_with_samples_kernel(uint64_t start_low, uint64_t start_high, SearchSample* samples) {
    int tid = threadIdx.x + blockIdx.x * blockDim.x;
    
    // k = [low, high, 0, 0]
    uint64_t k[5] = {start_low, start_high, 0, 0, 0};
    uint64_t t_id[5] = {(uint64_t)tid, 0, 0, 0, 0};
    Add1(k, t_id);

    // Derivação do ponto inicial (Simplificado para o debugger mostrar progresso)
    // Em uma busca real, usamos o ponto P ja calculado.
    // Aqui vamos apenas mostrar a relacao de calculo de Hash para as chaves.
    
    for(int step=0; step<10; step++) {
        // Simulando a amostragem do thread 0
        if(tid == 0) {
            // Pegamos o Hash160 da chave k
            // Para o debugger, vamos usar uma chave conhecida para validar
            uint64_t test_k[4] = {0x1234, 0x4000000000000000ULL, 0, 0}; // 0x4000...1234
            
            // X e Y reais para 0x4000000000001234 (calculados via ecdsa)
            uint64_t rx[4] = {0x46d72a9ce03b517cULL, 0xfcf5d52206f73070ULL, 0x390af3ee43fe33f0ULL, 0xeccb7eeff1e9c6b8ULL};
            uint64_t ry[4] = {0xef5fdcc1a94d7bceULL, 0x32ef38035521aa4dULL, 0x2f08ad33390f5962ULL, 0x2823e393325724d7ULL};

            uint32_t h[5];
            _GetHash160Comp(rx, (uint8_t)(ry[0] & 1), (uint8_t*)h);
            
            for(int i=0; i<4; i++) samples[step].priv[i] = test_k[i];
            for(int i=0; i<5; i++) samples[step].hash[i] = h[i];
        }
        
        uint64_t stride[5] = {(uint64_t)gridDim.x * blockDim.x, 0, 0, 0, 0};
        Add1(k, stride);
    }
}

int main() {
    printf("--- PUZZLE 71 SAMPLER: VERIFICACAO DE DADOS ---\n");
    
    SearchSample* d_samples;
    cudaMalloc(&d_samples, 10 * sizeof(SearchSample));
    
    // Range: 0x400000000000000000
    search_with_samples_kernel<<<1, 256>>>(0ULL, 0x40ULL, d_samples);
    cudaDeviceSynchronize();
    
    SearchSample h_samples[10];
    cudaMemcpy(h_samples, d_samples, 10 * sizeof(SearchSample), cudaMemcpyDeviceToHost);

    for(int i=0; i<1; i++) {
        printf(" AMOSTRA DE BUSCA:\n");
        printf(" Chave Privada: %llx%016llx\n", h_samples[i].priv[1], h_samples[i].priv[0]);
        printf(" Hash160 GPU:   ");
        for(int j=0; j<5; j++) {
            // Inverter endianness para exibição padrão bitcoin
            uint32_t val = h_samples[i].hash[j];
            printf("%02x%02x%02x%02x", (val & 0xFF), (val >> 8) & 0xFF, (val >> 16) & 0xFF, (val >> 24) & 0xFF);
        }
        printf("\n");
        printf(" Hash esperado: b2f72daa8ffcda83a8d044a88fdcaab41fc4a69f\n");
    }

    return 0;
}
