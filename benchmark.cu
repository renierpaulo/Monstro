/**
 * BENCHMARK - Teste de Velocidade do Solver Puzzle 71
 * Mede a taxa de chaves por segundo (Mkeys/s, Gkeys/s)
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>
#include <chrono>

#include "secp256k1_ptx.cuh"
#include "table_gen.cuh"

// ============================================================================
// CONSTANTES
// ============================================================================
#define THREADS_PER_BLOCK 256
#define BLOCKS 256
#define KEYS_PER_THREAD 1024
#define TOTAL_KEYS_PER_LAUNCH (THREADS_PER_BLOCK * BLOCKS * KEYS_PER_THREAD)

// Ponto Gerador G
__constant__ uint32_t d_Gx[8] = {
    0x16f81798, 0x59f2815b, 0x2dce28d9, 0x029bfcdb,
    0xce870b07, 0x55a06295, 0xf9dcbbac, 0x79be667e
};
__constant__ uint32_t d_Gy[8] = {
    0xfb10d4b8, 0x9c47d08f, 0xa6855419, 0xfd17b448,
    0x0e1108a8, 0x5da4fbfc, 0x26a3c465, 0x483ada77
};

// ============================================================================
// POINT OPERATIONS (Jacobian Coordinates)
// ============================================================================
__device__ void point_double(uint32_t* Rx, uint32_t* Ry, uint32_t* Rz,
                             const uint32_t* Px, const uint32_t* Py, const uint32_t* Pz) {
    uint32_t A[8], B[8], C[8], D[8], E[8], F[8], t1[8], t2[8];
    
    field_sqr(A, Px);       // A = X^2
    field_sqr(B, Py);       // B = Y^2
    field_sqr(C, B);        // C = B^2
    
    field_add(t1, Px, B);
    field_sqr(t2, t1);
    field_sub(t1, t2, A);
    field_sub(t2, t1, C);
    field_add(D, t2, t2);   // D = 2*((X+B)^2 - A - C)
    
    field_add(t1, A, A);
    field_add(E, t1, A);    // E = 3*A
    
    field_sqr(F, E);        // F = E^2
    
    field_add(t1, D, D);
    field_sub(Rx, F, t1);   // X3 = F - 2*D
    
    field_sub(t1, D, Rx);
    field_mul(t2, E, t1);
    field_add(t1, C, C);
    field_add(t1, t1, t1);
    field_add(t1, t1, t1);  // 8*C
    field_sub(Ry, t2, t1);  // Y3 = E*(D-X3) - 8*C
    
    field_mul(t1, Py, Pz);
    field_add(Rz, t1, t1);  // Z3 = 2*Y*Z
}

__device__ void point_add_mixed(uint32_t* Rx, uint32_t* Ry, uint32_t* Rz,
                                const uint32_t* Px, const uint32_t* Py, const uint32_t* Pz,
                                const uint32_t* Qx, const uint32_t* Qy) {
    uint32_t Z1Z1[8], U2[8], S2[8], H[8], HH[8], I[8], J[8], r[8], V[8];
    uint32_t t1[8], t2[8];
    
    field_sqr(Z1Z1, Pz);
    field_mul(U2, Qx, Z1Z1);
    field_mul(t1, Qy, Pz);
    field_mul(S2, t1, Z1Z1);
    field_sub(H, U2, Px);
    field_sqr(HH, H);
    field_add(t1, HH, HH);
    field_add(I, t1, t1);
    field_mul(J, H, I);
    field_sub(t1, S2, Py);
    field_add(r, t1, t1);
    field_mul(V, Px, I);
    
    field_sqr(t1, r);
    field_sub(t2, t1, J);
    field_add(t1, V, V);
    field_sub(Rx, t2, t1);
    
    field_sub(t1, V, Rx);
    field_mul(t2, r, t1);
    field_mul(t1, Py, J);
    field_add(t1, t1, t1);
    field_sub(Ry, t2, t1);
    
    field_add(t1, Pz, H);
    field_sqr(t2, t1);
    field_sub(t1, t2, Z1Z1);
    field_sub(Rz, t1, HH);
}

// ============================================================================
// BENCHMARK KERNEL - Simula busca de chaves
// ============================================================================
__global__ void benchmark_kernel(uint64_t start_key, uint32_t* dummy_result) {
    uint32_t tid = blockIdx.x * blockDim.x + threadIdx.x;
    uint64_t key = start_key + tid * KEYS_PER_THREAD;
    
    // Variáveis de ponto
    uint32_t Px[8], Py[8], Pz[8];
    uint32_t Rx[8], Ry[8], Rz[8];
    
    // Inicializa com ponto base da tabela
    #pragma unroll
    for(int i = 0; i < 8; i++) {
        Px[i] = h_ThreadOffsets[tid & 0xFF][0].v[i];
        Py[i] = h_ThreadOffsets[tid & 0xFF][1].v[i];
        Pz[i] = (i == 0) ? 1 : 0;
    }
    
    // Simula processamento de KEYS_PER_THREAD chaves
    #pragma unroll 4
    for(int k = 0; k < KEYS_PER_THREAD; k++) {
        // Point addition (simula incremento de chave)
        point_add_mixed(Rx, Ry, Rz, Px, Py, Pz, d_Gx, d_Gy);
        
        // Copia resultado para próxima iteração
        #pragma unroll
        for(int i = 0; i < 8; i++) {
            Px[i] = Rx[i];
            Py[i] = Ry[i];
            Pz[i] = Rz[i];
        }
    }
    
    // Evita otimização do compilador
    if(tid == 0) {
        atomicXor(dummy_result, Rx[0]);
    }
}

// ============================================================================
// MAIN
// ============================================================================
int main() {
    printf("\n");
    printf("╔══════════════════════════════════════════════════════════╗\n");
    printf("║        BENCHMARK - Puzzle 71 Solver Speed Test           ║\n");
    printf("╚══════════════════════════════════════════════════════════╝\n\n");
    
    // Info da GPU
    cudaDeviceProp prop;
    cudaGetDeviceProperties(&prop, 0);
    printf("GPU: %s\n", prop.name);
    printf("SMs: %d | Cores/SM: ~128 | Total Cores: ~%d\n", 
           prop.multiProcessorCount, prop.multiProcessorCount * 128);
    printf("Memory: %.1f GB\n", prop.totalGlobalMem / 1e9);
    printf("\n");
    
    // Configuração
    printf("Configuração do Benchmark:\n");
    printf("  Blocks: %d\n", BLOCKS);
    printf("  Threads/Block: %d\n", THREADS_PER_BLOCK);
    printf("  Keys/Thread: %d\n", KEYS_PER_THREAD);
    printf("  Total Keys/Launch: %llu\n", (unsigned long long)TOTAL_KEYS_PER_LAUNCH);
    printf("\n");
    
    // Alocação
    uint32_t* d_dummy;
    cudaMalloc(&d_dummy, sizeof(uint32_t));
    cudaMemset(d_dummy, 0, sizeof(uint32_t));
    
    // Warmup
    printf("Warmup...\n");
    benchmark_kernel<<<BLOCKS, THREADS_PER_BLOCK>>>(0x400000000000000000ULL, d_dummy);
    cudaDeviceSynchronize();
    
    // Benchmark
    printf("Executando benchmark...\n\n");
    
    int num_iterations = 10;
    double total_time = 0;
    uint64_t total_keys = 0;
    
    for(int iter = 0; iter < num_iterations; iter++) {
        uint64_t start_key = 0x400000000000000000ULL + iter * TOTAL_KEYS_PER_LAUNCH;
        
        auto t1 = std::chrono::high_resolution_clock::now();
        
        benchmark_kernel<<<BLOCKS, THREADS_PER_BLOCK>>>(start_key, d_dummy);
        cudaDeviceSynchronize();
        
        auto t2 = std::chrono::high_resolution_clock::now();
        double elapsed = std::chrono::duration<double>(t2 - t1).count();
        
        total_time += elapsed;
        total_keys += TOTAL_KEYS_PER_LAUNCH;
        
        double mkeys = TOTAL_KEYS_PER_LAUNCH / elapsed / 1e6;
        printf("  Iter %d: %.3f ms | %.2f Mkeys/s\n", iter + 1, elapsed * 1000, mkeys);
    }
    
    // Resultado final
    double avg_time = total_time / num_iterations;
    double avg_mkeys = TOTAL_KEYS_PER_LAUNCH / avg_time / 1e6;
    double avg_gkeys = avg_mkeys / 1000;
    
    printf("\n");
    printf("╔══════════════════════════════════════════════════════════╗\n");
    printf("║                    RESULTADOS                            ║\n");
    printf("╠══════════════════════════════════════════════════════════╣\n");
    printf("║  Total de chaves testadas: %15llu            ║\n", total_keys);
    printf("║  Tempo total:              %15.3f s           ║\n", total_time);
    printf("║  Tempo médio/launch:       %15.3f ms          ║\n", avg_time * 1000);
    printf("║                                                          ║\n");
    printf("║  ⚡ VELOCIDADE MÉDIA: %8.2f Mkeys/s               ║\n", avg_mkeys);
    printf("║  ⚡ VELOCIDADE MÉDIA: %8.4f Gkeys/s               ║\n", avg_gkeys);
    printf("╚══════════════════════════════════════════════════════════╝\n");
    printf("\n");
    
    // Estimativa para Puzzle 71
    uint64_t puzzle71_range = 0x7FFFFFFFFFFFFFFFULL - 0x400000000000000000ULL;
    double years_to_complete = puzzle71_range / (avg_mkeys * 1e6) / 3600 / 24 / 365;
    printf("Estimativa para varrer todo o range do Puzzle 71:\n");
    printf("  Range: 0x400000000000000000 - 0x7fffffffffffffff\n");
    printf("  Tamanho: ~%.2e chaves\n", (double)puzzle71_range);
    printf("  Tempo estimado: %.2f anos\n", years_to_complete);
    printf("\n");
    
    cudaFree(d_dummy);
    
    return 0;
}
