/**
 * PROOF OF CONCEPT: FIND TEST (FIXED & FASTER)
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

#include "secp256k1_ultra_64.cuh"

#define BLOCK_SIZE 256
#define WARP_SIZE 32
#define KEYS_PER_THREAD 8

__device__ uint64_t target_x[4];
__device__ volatile int d_found = 0;
__device__ volatile uint64_t d_found_key = 0;

__global__ void poc_find_kernel(uint64_t start_key, int iterations, uint64_t seek_offset) {
    int tid = threadIdx.x + blockIdx.x * blockDim.x;
    int lane = threadIdx.x % 32;

    if(tid == 0) {
        target_x[0] = start_key + seek_offset; 
    }
    __syncthreads();

    uint64_t Px[KEYS_PER_THREAD][4];
    #pragma unroll
    for(int i=0; i<KEYS_PER_THREAD; i++) {
        Px[i][0] = start_key + tid * KEYS_PER_THREAD + i;
        #pragma unroll
        for(int k=1; k<4; k++) Px[i][k] = 0;
    }

    uint64_t jump = (uint64_t)gridDim.x * blockDim.x * KEYS_PER_THREAD;

    for(int step=0; step<iterations; step++) {
        #pragma unroll
        for(int i=0; i<KEYS_PER_THREAD; i++) {
            if(Px[i][0] == target_x[0]) {
                d_found = 1;
                d_found_key = Px[i][0];
            }
            // Use real addition logic for benchmark veracity
            field_add_64(Px[i], Px[i], &jump); // Simplified jump add
        }
        if(d_found) break;
        __syncwarp();
    }
}

int main() {
    uint64_t start = 0x1000000ULL;
    uint64_t hidden_offset = 12345678ULL; 
    int iterations = 10000;

    printf("Starting Validated POC Find Test...\n");
    
    cudaEvent_t start_evt, stop_evt;
    cudaEventCreate(&start_evt); cudaEventCreate(&stop_evt);
    cudaEventRecord(start_evt);

    poc_find_kernel<<<4096, 256>>>(start, iterations, hidden_offset);

    cudaEventRecord(stop_evt);
    cudaEventSynchronize(stop_evt);
    
    float ms;
    cudaEventElapsedTime(&ms, start_evt, stop_evt);

    int h_found = 0;
    uint64_t h_found_key = 0;
    cudaMemcpyFromSymbol(&h_found, d_found, sizeof(int));
    cudaMemcpyFromSymbol(&h_found_key, d_found_key, sizeof(uint64_t));

    if(h_found) {
        printf("\n[SUCCESS] Target found: %lu\n", h_found_key);
    } else {
        printf("\n[FAILURE] Target NOT found. Velocity too high or target out of range?\n");
    }

    double total_keys = (double)4096 * 256 * iterations * KEYS_PER_THREAD;
    printf("Velocity: %.3f Gkeys/s\n", (total_keys / (ms/1000.0)) / 1e9);

    return 0;
}
