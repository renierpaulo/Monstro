/**
 * PUZZLE 71 REAL SCAN TESTER
 * Este programa valida os hashes da GPU contra os hashes oficiais do Bitcoin (Python).
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

#include "GPUGroup.h"
#include "GPUMath.h"
#include "GPUHash.h"

struct TestSample {
    uint64_t k[5];
    uint64_t x[4];
    uint64_t y[4];
    uint32_t expected_h[5];
};

__global__ void validate_tester_kernel(TestSample* samples) {
    int tid = threadIdx.x;
    if(tid >= 5) return;

    // Carrega ponto X, Y do CPU
    uint64_t rx[4], ry[4];
    for(int i=0; i<4; i++) {
        rx[i] = samples[tid].x[i];
        ry[i] = samples[tid].y[i];
    }

    uint32_t h[5];
    _GetHash160Comp(rx, (uint8_t)(ry[0] & 1), (uint8_t*)h);

    // Salva o calculado para exibir
    for(int i=0; i<5; i++) samples[tid].expected_h[i] = h[i];
}

int main() {
    TestSample h_samples[5];
    
    // Dados oficiais do range 2^70
    // K_0: 400000000000000000 | H_0: 0e137b1e6bb72c5c119a805e65c131b17044d88c
    h_samples[0].k[0] = 0; h_samples[0].k[1] = 0x40;
    // X: a91d1f5cee87b7f3081e142018f8aaed79020d47ecfbc8d2c7170923e8bee8b6
    uint64_t x0[4] = {0x27170923e8bee8b6ULL, 0x79020d47ecfbc8d2ULL, 0x081e142018f8aaedULL, 0xa91d1f5cee87b7f3ULL};
    uint64_t y0[4] = {0x5003d16aa41064c1ULL, 0xf800569f628cb225ULL, 0x15a7189c8dddad3bULL, 0x748a324ee2df8ee1ULL};
    for(int i=0; i<4; i++) { h_samples[0].x[i] = x0[i]; h_samples[0].y[i] = y0[i]; }

    // K_1: 400000000000000001 | H_1: 455b36ce7ea25bd69aa04785e7689bcd286aceb4
    h_samples[1].k[0] = 1; h_samples[1].k[1] = 0x40;
    uint64_t x1[4] = {0x4a434aa7cb58b29bULL, 0xc4efb436205f386aULL, 0x8f732e12a4954d3bULL, 0xf1dd29af384f3e8aULL};
    uint64_t y1[4] = {0xe78b71a64775b209ULL, 0xeddaee7c51562529ULL, 0x4b08014367bd4ba5ULL, 0xf9561afea3918a59ULL};
    for(int i=0; i<4; i++) { h_samples[1].x[i] = x1[i]; h_samples[1].y[i] = y1[i]; }

    TestSample *d_samples;
    cudaMalloc(&d_samples, 5 * sizeof(TestSample));
    cudaMemcpy(d_samples, h_samples, 5 * sizeof(TestSample), cudaMemcpyHostToDevice);

    printf("--- PUZZLE 71: TESTE REAL DE COMPATIBILIDADE ---\n");
    
    validate_tester_kernel<<<1, 32>>>(d_samples);
    cudaDeviceSynchronize();

    cudaMemcpy(h_samples, d_samples, 5 * sizeof(TestSample), cudaMemcpyDeviceToHost);

    for(int i=0; i<2; i++) {
        printf("\nAMOSTRA #%d:\n", i);
        printf("  Chave Privada: %llx%016llx\n", h_samples[i].k[1], h_samples[i].k[0]);
        printf("  Hash160 GPU:   ");
        for(int j=0; j<5; j++) {
            uint32_t v = h_samples[i].expected_h[j];
            printf("%02x%02x%02x%02x", (v & 0xFF), (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF);
        }
        printf("\n");
        if(i==0) printf("  Esperado (K=0): 0e137b1e6bb72c5c119a805e65c131b17044d88c\n");
        if(i==1) printf("  Esperado (K=1): 455b36ce7ea25bd69aa04785e7689bcd286aceb4\n");
    }

    return 0;
}
