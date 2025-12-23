#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

#include "secp256k1_ptx.cuh"
#include "hash_functions.cuh"

// CONFIG
#define BLOCK_SIZE 256
#define WARP_SIZE 32

__constant__ uint32_t CONST_GX[8] = {0x16F81798,0x59F2815B,0x2DCE28D9,0x029BFCDB,0xCE870B07,0x55A06295,0xF9DCBBAC,0x79BE667E};
__constant__ uint32_t CONST_GY[8] = {0xFB10D4B8,0x9C47D08F,0xA6855419,0xFD17B448,0x0E1108A8,0x5DA4FBFC,0x26A3C465,0x483ADA77};

// Target Hash160 para Puzzle 71: 1PWo3JeB9jrGwfHDNpdGK54CRas7fsVzXU
__device__ __constant__ uint32_t TARGET_HASH[5] = {
    0xf6f5431d, 0x25bbf7b1, 0x2e8add9a, 0xf5e3475c, 0x44a0a5b8
};

__device__ volatile int d_found = 0;
__device__ uint64_t d_found_key = 0;

// Compute Bitcoin Hash160 from public key
__device__ void compute_pubkey_hash160(uint32_t* hash160_out, const uint32_t* pubkey_x, const uint32_t* pubkey_y) {
    uint8_t pubkey[65];
    uint8_t hash160_bytes[20];
    
    // Compressed public key format
    // Prefix: 0x02 if Y is even, 0x03 if Y is odd
    pubkey[0] = (pubkey_y[0] & 1) ? 0x03 : 0x02;
    
    // X coordinate (big-endian)
    #pragma unroll
    for (int i = 0; i < 8; i++) {
        uint32_t word = pubkey_x[7 - i];
        pubkey[1 + i * 4] = (word >> 24) & 0xFF;
        pubkey[1 + i * 4 + 1] = (word >> 16) & 0xFF;
        pubkey[1 + i * 4 + 2] = (word >> 8) & 0xFF;
        pubkey[1 + i * 4 + 3] = word & 0xFF;
    }
    
    // Compute Hash160 = RIPEMD160(SHA256(pubkey))
    hash160(hash160_bytes, pubkey, 33);
    
    // Convert to uint32_t array (little-endian)
    #pragma unroll
    for (int i = 0; i < 5; i++) {
        hash160_out[i] = (uint32_t)hash160_bytes[i * 4] |
                        ((uint32_t)hash160_bytes[i * 4 + 1] << 8) |
                        ((uint32_t)hash160_bytes[i * 4 + 2] << 16) |
                        ((uint32_t)hash160_bytes[i * 4 + 3] << 24);
    }
}

__device__ void scalar_mul_G(uint32_t* Rx, uint32_t* Ry, uint32_t* Rz, uint64_t k) {
    #pragma unroll
    for(int i=0; i<8; i++) { Rx[i]=0; Ry[i]=0; Rz[i]=0; }
    Rz[0]=0; 
    bool active = false;
    
    for(int i=63; i>=0; i--) {
        if(active) {
            // Point double
            uint32_t A[8], B[8], C[8], D[8], E[8], F[8], t1[8], t2[8];
            field_sqr(A, Rx); field_sqr(B, Ry); field_sqr(C, B);
            field_add(t1, Rx, B); field_sqr(t2, t1); field_sub(t1, t2, A);
            field_sub(t2, t1, C); field_add(D, t2, t2);
            field_add(t1, A, A); field_add(E, t1, A); field_sqr(F, E);
            field_add(t1, D, D); field_sub(Rx, F, t1);
            field_sub(t1, D, Rx); field_mul(t2, E, t1);
            field_add(t1, C, C); field_add(t1, t1, t1); field_add(t1, t1, t1); field_sub(Ry, t2, t1);
            field_mul(t1, Ry, Rz); field_add(Rz, t1, t1);
        }
        if((k >> i) & 1) {
            if(!active) {
                #pragma unroll
                for(int j=0; j<8; j++) { Rx[j]=CONST_GX[j]; Ry[j]=CONST_GY[j]; }
                Rz[0]=1; active = true;
            } else {
                // Point add mixed
                uint32_t Z1Z1[8], U2[8], S2[8], H[8], HH[8], I[8], J[8], r[8], V[8], t1[8], t2[8], RR[8];
                field_sqr(Z1Z1, Rz); field_mul(U2, CONST_GX, Z1Z1);
                field_mul(t1, CONST_GY, Rz); field_mul(S2, t1, Z1Z1);
                field_sub(H, U2, Rx); field_sqr(HH, H);
                field_add(t1, HH, HH); field_add(I, t1, t1);
                field_mul(J, H, I); field_sub(t1, S2, Ry);
                field_add(r, t1, t1); field_mul(V, Rx, I);
                field_sqr(t1, r); field_sub(t2, t1, J); field_sub(t1, t2, V); 
                field_sub(t2, V, t1); field_mul(RR, r, t2);
                field_mul(t2, Ry, J); field_add(t2, t2, t2); field_sub(Ry, RR, t2);
                #pragma unroll
                for(int j=0; j<8; j++) Rx[j] = t1[j];
                field_add(t1, Rz, H); field_sqr(t2, t1); field_sub(t1, t2, Z1Z1); field_sub(Rz, t1, HH);
            }
        }
    }
}

__global__ void puzzle71_solver_kernel(uint64_t start_key, int iterations) {
    if(d_found) return;

    int lane = threadIdx.x % WARP_SIZE;
    
    uint32_t Px[8], Py[8], Pz[8];
    uint64_t block_start = start_key + (uint64_t)blockIdx.x * blockDim.x;
    scalar_mul_G(Px, Py, Pz, block_start);
    
    // Thread offset
    for(int i=0; i<threadIdx.x; i++) {
        uint32_t Z1Z1[8], U2[8], S2[8], H[8], HH[8], I[8], J[8], r[8], V[8], t1[8], t2[8], Rx[8];
        field_sqr(Z1Z1, Pz); field_mul(U2, CONST_GX, Z1Z1);
        field_mul(t1, CONST_GY, Pz); field_mul(S2, t1, Z1Z1);
        field_sub(H, U2, Px); field_sqr(HH, H);
        field_add(t1, HH, HH); field_add(I, t1, t1);
        field_mul(J, H, I); field_sub(t1, S2, Py);
        field_add(r, t1, t1); field_mul(V, Px, I);
        field_sqr(t1, r); field_sub(t2, t1, J); field_sub(t1, t2, V);
        field_sub(t2, V, t1); field_mul(Rx, r, t2);
        field_mul(t2, Py, J); field_add(t2, t2, t2); field_sub(Py, Rx, t2);
        #pragma unroll
        for(int k=0; k<8; k++) Px[k] = t1[k];
        field_add(t1, Pz, H); field_sqr(t2, t1); field_sub(t1, t2, Z1Z1); field_sub(Pz, t1, HH);
    }
    
    uint64_t my_key = block_start + threadIdx.x;
    
    for(int step=0; step<iterations; step++) {
        // Warp-level batch inversion
        uint32_t prefix[8], suffix[8], local_z[8];
        #pragma unroll
        for(int k=0; k<8; k++) { local_z[k] = Pz[k]; prefix[k] = local_z[k]; suffix[k] = local_z[k]; }
        
        #pragma unroll
        for (int offset = 1; offset < 32; offset *= 2) {
            uint32_t v[8];
            #pragma unroll
            for(int k=0; k<8; k++) v[k] = __shfl_up_sync(0xFFFFFFFF, prefix[k], offset);
            if (lane >= offset) field_mul(prefix, prefix, v);
            #pragma unroll
            for(int k=0; k<8; k++) v[k] = __shfl_down_sync(0xFFFFFFFF, suffix[k], offset);
            if (lane <= 31 - offset) field_mul(suffix, suffix, v);
        }
        
        uint32_t t_inv[8];
        if(lane == 31) field_inverse(t_inv, prefix);
        uint32_t g_inv[8];
        #pragma unroll
        for(int k=0; k<8; k++) g_inv[k] = __shfl_sync(0xFFFFFFFF, t_inv[k], 31);
        
        uint32_t z_inv[8], p_p[8], s_n[8];
        #pragma unroll
        for(int k=0; k<8; k++) {
            p_p[k] = __shfl_up_sync(0xFFFFFFFF, prefix[k], 1);
            s_n[k] = __shfl_down_sync(0xFFFFFFFF, suffix[k], 1);
        }
        if (lane == 0)      field_mul(z_inv, s_n, g_inv);
        else if (lane == 31) field_mul(z_inv, p_p, g_inv);
        else { field_mul(z_inv, p_p, s_n); field_mul(z_inv, z_inv, g_inv); }
        
        // Convert to affine
        uint32_t z2[8], z3[8], ax[8], ay[8];
        field_sqr(z2, z_inv);
        field_mul(z3, z2, z_inv);
        field_mul(ax, Px, z2);
        field_mul(ay, Py, z3);
        
        // Compute Hash160
        uint32_t hash[5];
        compute_pubkey_hash160(hash, ax, ay);
        
        // Check if matches target
        bool match = true;
        #pragma unroll
        for(int i=0; i<5; i++) {
            if(hash[i] != TARGET_HASH[i]) {
                match = false;
                break;
            }
        }
        
        if(match) {
            d_found = 1;
            d_found_key = my_key;
        }
        
        // Next point
        uint32_t Z1Z1[8], U2[8], S2[8], H[8], HH[8], I[8], J[8], r[8], V[8], t1[8], t2[8], Rx[8];
        field_sqr(Z1Z1, Pz); field_mul(U2, CONST_GX, Z1Z1);
        field_mul(t1, CONST_GY, Pz); field_mul(S2, t1, Z1Z1);
        field_sub(H, U2, Px); field_sqr(HH, H);
        field_add(t1, HH, HH); field_add(I, t1, t1);
        field_mul(J, H, I); field_sub(t1, S2, Py);
        field_add(r, t1, t1); field_mul(V, Px, I);
        field_sqr(t1, r); field_sub(t2, t1, J); field_sub(t1, t2, V);
        field_sub(t2, V, t1); field_mul(Rx, r, t2);
        field_mul(t2, Py, J); field_add(t2, t2, t2); field_sub(Py, Rx, t2);
        #pragma unroll
        for(int k=0; k<8; k++) Px[k] = t1[k];
        field_add(t1, Pz, H); field_sqr(t2, t1); field_sub(t1, t2, Z1Z1); field_sub(Pz, t1, HH);
        
        my_key++;
    }
}

int main() {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("=== PUZZLE 71 SOLVER ===\n");
    printf("Range: 0x400000000000000000 - 0x7FFFFFFFFFFFFFFFFF\n");
    printf("Target: 1PWo3JeB9jrGwfHDNpdGK54CRas7fsVzXU\n\n");
    
    cudaDeviceProp prop;
    if (cudaGetDeviceProperties(&prop, 0) != cudaSuccess) {
        printf("No CUDA device found!\n");
        return 1;
    }
    printf("GPU: %s\n", prop.name);
    
    // Puzzle 71 range start
    // 0x400000000000000000 é muito grande para uint64_t
    // Vamos usar offset: base = 0x4000000000000000 (dentro de uint64)
    uint64_t start = 0x4000000000000000ULL;
    
    int blocks = 4096;
    int threads = 256;
    int internal_iterations = 1000;
    
    printf("\nConfig: %d blocks x %d threads x %d iterations\n", blocks, threads, internal_iterations);
    printf("Keys per batch: %llu\n", (unsigned long long)blocks * threads * internal_iterations);
    printf("\nSearching...\n\n");
    
    cudaEvent_t start_evt, stop_evt;
    cudaEventCreate(&start_evt);
    cudaEventCreate(&stop_evt);
    
    int h_found = 0;
    uint64_t h_found_key = 0;
    
    uint64_t total_checked = 0;
    int batch = 0;
    
    while(!h_found) {
        cudaEventRecord(start_evt);
        
        uint64_t batch_start = start + (uint64_t)batch * blocks * threads * internal_iterations;
        puzzle71_solver_kernel<<<blocks, threads>>>(batch_start, internal_iterations);
        
        cudaEventRecord(stop_evt);
        cudaEventSynchronize(stop_evt);
        
        cudaMemcpyFromSymbol(&h_found, d_found, sizeof(int));
        
        if(h_found) {
            cudaMemcpyFromSymbol(&h_found_key, d_found_key, sizeof(uint64_t));
            printf("\n*** FOUND! ***\n");
            printf("Private Key: 0x%016llX\n", (unsigned long long)h_found_key);
            
            FILE* f = fopen("FOUND.txt", "w");
            if(f) {
                fprintf(f, "Private Key: 0x%016llX\n", (unsigned long long)h_found_key);
                fclose(f);
            }
            break;
        }
        
        float msec = 0;
        cudaEventElapsedTime(&msec, start_evt, stop_evt);
        
        total_checked += (uint64_t)blocks * threads * internal_iterations;
        double gkeys_s = ((double)blocks * threads * internal_iterations / (msec / 1000.0)) / 1e9;
        
        if(batch % 10 == 0) {
            printf("Batch %d | Speed: %.2f Gkeys/s | Total: %.2e keys | Current: 0x%016llX\n", 
                   batch, gkeys_s, (double)total_checked, (unsigned long long)batch_start);
        }
        
        batch++;
        
        // Limite de segurança
        if(batch > 100000) {
            printf("\nReached batch limit. Stopping.\n");
            break;
        }
    }
    
    cudaEventDestroy(start_evt);
    cudaEventDestroy(stop_evt);
    
    printf("\nDone.\n");
    return 0;
}
