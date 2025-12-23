#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>
#include "secp256k1_ptx.cuh"

// Helper to print uint256
__device__ void print_u256(const char* name, const uint32_t* v) {
    printf("%s: ", name);
    for(int i=7; i>=0; i--) printf("%08x", v[i]);
    printf("\n");
}

__global__ void test_batch_inversion() {
    int idx = threadIdx.x;
    if (idx > 0) return; // Single thread test is sufficient for checking math correctness

    printf("Starting Batch Inversion Test...\n");

    const int N = 16; // Test with a batch of 16 numbers
    uint32_t values[N * 8];
    uint32_t original[N * 8];
    uint32_t scratch[N * 8];

    // Initialize values with diverse numbers to stress test
    // We'll use: 1, 2, 3... and some large numbers
    for(int i=0; i<N; i++) {
        for(int j=0; j<8; j++) values[i*8 + j] = 0;
        
        // Set first word to i+1
        values[i*8] = i + 1; 
        
        // Add some high bits for later indices to ensure we test full 256-bit math
        if (i > 5) {
            values[i*8 + 7] = 0xDEADBEEF;
            values[i*8 + 1] = 0xC0FFEE;
        }
        
        // Copy to keep original for verification
        for(int j=0; j<8; j++) original[i*8 + j] = values[i*8 + j];
    }

    // printf("Input values initialized.\n");

    // Perform batch inversion
    // This will replace 'values' with their modular inverses
    field_batch_invert(values, N, scratch);

    // printf("Batch inversion completed.\n");

    // Verify results: original * inverse == 1 (mod P)
    bool all_ok = true;
    for(int i=0; i<N; i++) {
        uint32_t res[8];
        field_mul(res, &original[i*8], &values[i*8]); // res = original * inverse

        // Check if res == 1 (1, 0, 0, 0...)
        bool ok = (res[0] == 1);
        for(int j=1; j<8; j++) if(res[j] != 0) ok = false;

        if(!ok) {
            printf("FAIL at index %d\n", i);
            print_u256("Original", &original[i*8]);
            print_u256("Inverse ", &values[i*8]);
            print_u256("Product ", res);
            all_ok = false;
        } else {
             // printf("Index %d OK\n", i);
        }
    }

    if(all_ok) {
        printf("SUCCESS: All %d inversions correct! The Unwinding Method works.\n", N);
    } else {
        printf("FAILURE: Checks failed.\n");
    }
}

int main() {
    test_batch_inversion<<<1, 1>>>();
    cudaError_t err = cudaDeviceSynchronize();
    if(err != cudaSuccess) {
        printf("CUDA Error: %s\n", cudaGetErrorString(err));
    }
    return 0;
}
