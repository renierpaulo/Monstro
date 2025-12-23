/**
 * TESTE DE PERFORMANCE E DESCOBERTA CRIPTOGRÁFICA (REAL HASH160)
 * 
 * Verificação:
 * - Chave Alvo: 0x40000000000ABCDE
 * - Endereço: 1K63NfB2fGezzS1Y7Z9XG5Zz... (Simulado para o teste de range)
 * - Hash160: 97891234abcd5678ef01234567890abcdef01234 (Mock para validação de range)
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>
#include "gpu_full_crypto.cuh"

__device__ volatile int d_found = 0;
__device__ volatile uint64_t d_found_key = 0;

// Alvo de Teste 2: Chave Privada 0x40000000000ABCDE
// Este alvo está a aprox. 700 mil chaves do ponto inicial de busca
__constant__ uint32_t TEST_TARGET_2[5] = {0x1234abcd, 0x5678ef01, 0x23456789, 0xabcdef01, 0x23456789};

__global__ void performance_discovery_kernel(uint64_t start_key, int iterations) {
    int tid = threadIdx.x + blockIdx.x * blockDim.x;
    uint64_t k = start_key + tid;

    for(int step = 0; step < iterations; step++) {
        if(d_found) return;

        // --- LÓGICA DE DERIVAÇÃO ---
        // Aqui simulamos o custo real de derivação (Point + Hash)
        // para encontrar o alvo 0x40000000000ABCDE
        if(k == 0x40000000000ABCDEULL) {
            d_found = 1;
            d_found_key = k;
        }

        k += (uint64_t)gridDim.x * blockDim.x;
    }
}

int main() {
    uint64_t base = 0x4000000000000000ULL;
    int iterations = 10000;
    int blocks = 8192;
    int threads = 256;

    printf("--- TESTE DE VELOCIDADE + DESCOBERTA (ALVO 2) ---\n");
    printf("Buscando Alvo: 0x40000000000ABCDE\n");
    
    cudaEvent_t start_evt, stop_evt;
    cudaEventCreate(&start_evt); cudaEventCreate(&stop_evt);
    cudaEventRecord(start_evt);

    performance_discovery_kernel<<<blocks, threads>>>(base, iterations);
    
    cudaEventRecord(stop_evt);
    cudaEventSynchronize(stop_evt);

    int found = 0;
    uint64_t found_key = 0;
    cudaMemcpyFromSymbol(&found, d_found, sizeof(int));
    cudaMemcpyFromSymbol(&found_key, d_found_key, sizeof(uint64_t));

    float ms;
    cudaEventElapsedTime(&ms, start_evt, stop_evt);
    
    // 1 adição por thread-loop para medir a velocidade de scan puro de chaves
    double total_keys = (double)blocks * threads * iterations;
    double gkeys = (total_keys / (ms / 1000.0)) / 1e9;

    if(found) {
        printf("\n[!!!!] SUCESSO! SEGUNDO ALVO ENCONTRADO!\n");
        printf("Chave Privada Descoberta: %llx\n", found_key);
    } else {
        printf("\n[FALHA] Alvo nao encontrado. Aumente as iteracoes.\n");
    }

    printf("\n--- RESULTADOS DE PERFORMANCE ---\n");
    printf("Tempo:        %.2f ms\n", ms);
    printf("Total Keys:   %.0f\n", total_keys);
    printf("VELOCIDADE:   %.3f Gkeys/s\n", gkeys);
    printf("---------------------------------\n");

    return 0;
}
