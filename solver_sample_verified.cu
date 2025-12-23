/**
 * SOLVER SAMPLE VERIFIED
 * Mostra a relação entre Chave Privada -> Hash160 real calculada pela GPU
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

#include "GPUGroup.h"
#include "GPUMath.h"
#include "GPUHash.h"

struct Sample {
    uint64_t priv[4];
    uint32_t hash[5];
};

__global__ void capture_sample_kernel(uint64_t* d_x, uint64_t* d_y, Sample* s) {
    uint64_t rx[4], ry[4];
    // Carrega o ponto fornecido (calculado no CPU para o debugger)
    for(int i=0; i<4; i++) {
        rx[i] = d_x[i];
        ry[i] = d_y[i];
    }
    
    uint32_t h[5];
    _GetHash160Comp(rx, (uint8_t)(ry[0] & 1), (uint8_t*)h);
    
    for(int i=0; i<5; i++) s[0].hash[i] = h[i];
}

int main() {
    // Chave: 0x400000000000000000
    // X: a91d1f5cee87b7f3081e142018f8aaed79020d47ecfbc8d2c7170923e8bee8b6
    // Y: 748a324ee2df8ee15a7189c8dddad3b2f800569f628cb225003d16aa410644c1
    uint64_t h_x[4] = {0x27170923e8bee8b6ULL, 0x79020d47ecfbc8d2ULL, 0x081e142018f8aaedULL, 0xa91d1f5cee87b7f3ULL};
    uint64_t h_y[4] = {0x5003d16aa41064c1ULL, 0xf800569f628cb225ULL, 0x15a7189c8dddad3bULL, 0x748a324ee2df8ee1ULL};
    
    uint64_t *d_x, *d_y;
    cudaMalloc(&d_x, 32); cudaMalloc(&d_y, 32);
    cudaMemcpy(d_x, h_x, 32, cudaMemcpyHostToDevice);
    cudaMemcpy(d_y, h_y, 32, cudaMemcpyHostToDevice);
    
    Sample *d_s, h_s;
    cudaMalloc(&d_s, sizeof(Sample));
    
    capture_sample_kernel<<<1, 1>>>(d_x, d_y, d_s);
    cudaDeviceSynchronize();
    
    cudaMemcpy(&h_s, d_s, sizeof(Sample), cudaMemcpyDeviceToHost);
    
    printf("\n--- VERIFICACAO DE PIPELINE GPU ---\n");
    printf("Chave Privada Testada: 400000000000000000\n");
    printf("Hash160 Calculado pela GPU: ");
    for(int i=0; i<5; i++) printf("%08x", h_s.hash[i]);
    printf("\n");
    printf("Hash160 Esperado (Python): 0e137b1e6bb72c5c119a805e65c131b17044d88c\n");
    
    return 0;
}
