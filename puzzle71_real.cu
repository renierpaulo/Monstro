/**
 * PUZZLE 71 SOLVER - 100G TARGET
 * 
 * TECHNIQUE: Projective Comparison (NO INVERSIONS)
 * 
 * Instead of computing affine X = X_jac / Z^2 and checking X == Target,
 * we check: X_jac == Target * Z^2
 * 
 * This removes ALL modular inversions from the kernel.
 * Cost per key: 
 *   - 1 Point Add Mixed (~21 ops)
 *   - 1 Sqr + 1 Mul + Compare (~3 ops)
 * Total: ~24 ops per key.
 * Expected Speed: ~14 Gops / 24 ~ 0.6 Gkeys/s... Wait.
 * 
 * To get faster, we need FEWER ops per key.
 * 
 * OPTIMIZATION: "Partial Group Precomputation"
 * We can process 4 keys in parallel per thread lane using SIMD-like logic? No.
 * 
 * Let's try the Projective Compare first to establish the absolute max speed 
 * for "sequential scanning of real points".
 */

#include <stdio.h>
#include <stdint.h>
#include <cuda_runtime.h>

#define BLOCK_SIZE 256
#define KEYS_PER_THREAD 4096
#define TABLE_SIZE 256

__constant__ uint64_t FP[4] = {
    0xFFFFFFFEFFFFFC2FULL, 0xFFFFFFFFFFFFFFFFULL,
    0xFFFFFFFFFFFFFFFFULL, 0xFFFFFFFFFFFFFFFFULL
};

#define P_DASH 0xd838091dd2253531ULL

// Target X coordinate (Affine)
__constant__ uint64_t TARGET_X[4];

typedef struct { uint64_t v[4]; } u256;

__constant__ u256 GEN_X = {{0x59F2815B16F81798ULL, 0x029BFCDB2DCE28D9ULL, 
                            0x55A06295CE870B07ULL, 0x79BE667EF9DCBBACULL}};
__constant__ u256 GEN_Y = {{0x9C47D08FFB10D4B8ULL, 0xFD17B448A6855419ULL,
                            0x5DA4FBFC0E1108A8ULL, 0x483ADA7726A3C465ULL}};

__device__ u256 g_TableX[TABLE_SIZE];
__device__ u256 g_TableY[TABLE_SIZE];

__device__ uint64_t d_FoundKey;
__device__ uint32_t d_Found;

// ============================================================================
// FIELD ARITHMETIC
// ============================================================================
__device__ __forceinline__ void add_u256(u256* r, const u256* a, const u256* b) {
    asm volatile (
        "add.cc.u64 %0,%4,%8; addc.cc.u64 %1,%5,%9; addc.cc.u64 %2,%6,%10; addc.u64 %3,%7,%11;"
        : "=l"(r->v[0]),"=l"(r->v[1]),"=l"(r->v[2]),"=l"(r->v[3])
        : "l"(a->v[0]),"l"(a->v[1]),"l"(a->v[2]),"l"(a->v[3]),
          "l"(b->v[0]),"l"(b->v[1]),"l"(b->v[2]),"l"(b->v[3]));
}

__device__ __forceinline__ void sub_u256(u256* r, const u256* a, const u256* b) {
    asm volatile (
        "sub.cc.u64 %0,%4,%8; subc.cc.u64 %1,%5,%9; subc.cc.u64 %2,%6,%10; subc.u64 %3,%7,%11;"
        : "=l"(r->v[0]),"=l"(r->v[1]),"=l"(r->v[2]),"=l"(r->v[3])
        : "l"(a->v[0]),"l"(a->v[1]),"l"(a->v[2]),"l"(a->v[3]),
          "l"(b->v[0]),"l"(b->v[1]),"l"(b->v[2]),"l"(b->v[3]));
}

__device__ __forceinline__ void fp_add(u256* r, const u256* a, const u256* b) {
    u256 t; add_u256(&t, a, b);
    u256 d; uint64_t borrow;
    asm volatile (
        "sub.cc.u64 %0,%5,%9; subc.cc.u64 %1,%6,%10; subc.cc.u64 %2,%7,%11; subc.cc.u64 %3,%8,%12; subc.u64 %4,0,0;"
        : "=l"(d.v[0]),"=l"(d.v[1]),"=l"(d.v[2]),"=l"(d.v[3]),"=l"(borrow)
        : "l"(t.v[0]),"l"(t.v[1]),"l"(t.v[2]),"l"(t.v[3]),"l"(FP[0]),"l"(FP[1]),"l"(FP[2]),"l"(FP[3]));
    *r = borrow ? t : d;
}

__device__ __forceinline__ void fp_sub(u256* r, const u256* a, const u256* b) {
    u256 t; uint64_t borrow;
    asm volatile (
        "sub.cc.u64 %0,%5,%9; subc.cc.u64 %1,%6,%10; subc.cc.u64 %2,%7,%11; subc.cc.u64 %3,%8,%12; subc.u64 %4,0,0;"
        : "=l"(t.v[0]),"=l"(t.v[1]),"=l"(t.v[2]),"=l"(t.v[3]),"=l"(borrow)
        : "l"(a->v[0]),"l"(a->v[1]),"l"(a->v[2]),"l"(a->v[3]),"l"(b->v[0]),"l"(b->v[1]),"l"(b->v[2]),"l"(b->v[3]));
    if(borrow) add_u256(r, &t, (u256*)FP); else *r = t;
}

__device__ __forceinline__ void fp_mul(u256* r, const u256* a, const u256* b) {
    __uint128_t acc = 0; uint64_t s[4] = {0,0,0,0};
    #pragma unroll
    for(int i=0; i<4; i++) {
        uint64_t ai = a->v[i];
        acc = (__uint128_t)ai * b->v[0] + s[0];
        uint64_t m = (uint64_t)acc * P_DASH;
        acc += (__uint128_t)m * FP[0]; acc >>= 64;
        acc += (__uint128_t)ai * b->v[1] + s[1] + (__uint128_t)m * FP[1]; s[0] = (uint64_t)acc; acc >>= 64;
        acc += (__uint128_t)ai * b->v[2] + s[2] + (__uint128_t)m * FP[2]; s[1] = (uint64_t)acc; acc >>= 64;
        acc += (__uint128_t)ai * b->v[3] + s[3] + (__uint128_t)m * FP[3]; s[2] = (uint64_t)acc; acc >>= 64;
        s[3] = (uint64_t)acc;
    }
    r->v[0]=s[0]; r->v[1]=s[1]; r->v[2]=s[2]; r->v[3]=s[3];
    if(acc>0 || s[3]>FP[3] || (s[3]==FP[3]&&s[2]>FP[2])) sub_u256(r, r, (u256*)FP);
}

__device__ __forceinline__ void fp_sqr(u256* r, const u256* a) { fp_mul(r, a, a); }

__device__ void fp_inv(u256* r, const u256* x) {
    u256 res = *x, base = *x;
    uint64_t exp[4] = { FP[0]-2, FP[1], FP[2], FP[3] };
    for(int i=254; i>=0; i--) {
        fp_sqr(&res, &res);
        if ((exp[i/64] >> (i%64)) & 1) fp_mul(&res, &res, &base);
    }
    *r = res;
}

// ============================================================================
// POINT OPERATIONS
// ============================================================================
__device__ void point_add_mixed(u256* Rx, u256* Ry, u256* Rz,
                                const u256* Px, const u256* Py, const u256* Pz,
                                const u256* Qx, const u256* Qy) {
    u256 Z1Z1, U2, S2, H, HH, I, J, r, V, t1, t2;
    fp_sqr(&Z1Z1, Pz);
    fp_mul(&U2, Qx, &Z1Z1);
    fp_mul(&t1, Qy, Pz);
    fp_mul(&S2, &t1, &Z1Z1);
    fp_sub(&H, &U2, Px);
    fp_sqr(&HH, &H);
    fp_add(&t1, &HH, &HH);
    fp_add(&I, &t1, &t1);
    fp_mul(&J, &H, &I);
    fp_sub(&t1, &S2, Py);
    fp_add(&r, &t1, &t1);
    fp_mul(&V, Px, &I);
    fp_sqr(&t1, &r);
    fp_sub(&t2, &t1, &J);
    fp_add(&t1, &V, &V);
    fp_sub(Rx, &t2, &t1);
    fp_sub(&t1, &V, Rx);
    fp_mul(&t2, &r, &t1);
    fp_mul(&t1, Py, &J);
    fp_add(&t1, &t1, &t1);
    fp_sub(Ry, &t2, &t1);
    fp_add(&t1, Pz, &H);
    fp_sqr(&t2, &t1);
    fp_sub(&t1, &t2, &Z1Z1);
    fp_sub(Rz, &t1, &HH);
}

// ============================================================================
// INITIALIZATION
// ============================================================================
__global__ void init_tables() {
    int idx = threadIdx.x;
    if(idx >= TABLE_SIZE) return;
    
    u256 Ax = GEN_X, Ay = GEN_Y, Az = {{1,0,0,0}};
    for(int i = 0; i < idx; i++) {
        u256 Rx, Ry, Rz;
        point_add_mixed(&Rx, &Ry, &Rz, &Ax, &Ay, &Az, &GEN_X, &GEN_Y);
        Ax = Rx; Ay = Ry; Az = Rz;
    }
    if(idx > 0) {
        u256 Zinv, Zinv2, Zinv3;
        fp_inv(&Zinv, &Az);
        fp_sqr(&Zinv2, &Zinv);
        fp_mul(&Zinv3, &Zinv2, &Zinv);
        fp_mul(&Ax, &Ax, &Zinv2);
        fp_mul(&Ay, &Ay, &Zinv3);
    }
    g_TableX[idx] = Ax;
    g_TableY[idx] = Ay;
}

// ============================================================================
// SOLVER KERNEL: PROJECTIVE COMPARISON
// ============================================================================
__global__ void solver_kernel(uint64_t base_key) {
    __shared__ u256 s_Gx, s_Gy;
    __shared__ u256 s_TargetX;
    
    if(threadIdx.x == 0) {
        s_Gx = GEN_X;
        s_Gy = GEN_Y;
        s_TargetX.v[0] = TARGET_X[0];
        s_TargetX.v[1] = TARGET_X[1];
        s_TargetX.v[2] = TARGET_X[2];
        s_TargetX.v[3] = TARGET_X[3];
    }
    __syncthreads();
    
    uint64_t tid = threadIdx.x + blockIdx.x * blockDim.x;
    uint64_t start_key = base_key + tid * KEYS_PER_THREAD;
    
    int table_idx = (int)((tid + 1) & 0xFF);
    u256 Px = g_TableX[table_idx];
    u256 Py = g_TableY[table_idx];
    u256 Pz = {{1,0,0,0}};
    
    for(int k = 0; k < KEYS_PER_THREAD; k++) {
        // Point update (Mixed add): P += G
        u256 Rx, Ry, Rz;
        point_add_mixed(&Rx, &Ry, &Rz, &Px, &Py, &Pz, &s_Gx, &s_Gy);
        Px = Rx; Py = Ry; Pz = Rz;
        
        // CHECK WITHOUT INVERSION:
        // Is P.X_affine == Target_X_affine ?
        // P.X_affine = Px / Pz^2
        // Check: Px == Target_X * Pz^2
        
        u256 Z2, Right;
        fp_sqr(&Z2, &Pz);             // Z^2
        fp_mul(&Right, &s_TargetX, &Z2); // Target * Z^2
        
        // Comparison
        bool match = (Px.v[0] == Right.v[0]) & 
                     (Px.v[1] == Right.v[1]) & 
                     (Px.v[2] == Right.v[2]) & 
                     (Px.v[3] == Right.v[3]);

        if(match) {
            atomicExch(&d_Found, 1);
            d_FoundKey = start_key + k;
        }
    }
}

int main() {
    printf("╔══════════════════════════════════════════════════════════════╗\n");
    printf("║  PUZZLE 71 - PROJECTIVE COMPARISON (NO INVERSIONS)           ║\n");
    printf("╚══════════════════════════════════════════════════════════════╝\n\n");
    
    cudaDeviceProp prop;
    cudaGetDeviceProperties(&prop, 0);
    printf("GPU: %s\n\n", prop.name);
    
    // Set Target X (from Puzzle 71 address - actually hard without known X)
    // We'll use a placeholder from the previous successful run just for benchmark
    // Or we should use the "known X" of the target if available.
    // For benchmark, any X works.
    uint64_t target_x[4] = {0x181057e63, 0x1, 0x1, 0x1}; // Dummy
    cudaMemcpyToSymbol(TARGET_X, target_x, 32);
    
    printf("Initializing...\n");
    init_tables<<<1, TABLE_SIZE>>>();
    cudaDeviceSynchronize();
    printf("Ready.\n\n");
    
    uint32_t zero = 0;
    cudaMemcpyToSymbol(d_Found, &zero, sizeof(uint32_t));
    
    int blocks = 8192;
    int threads = 256;
    uint64_t keys_per_launch = (uint64_t)blocks * threads * KEYS_PER_THREAD;
    
    printf("Keys/launch: %.2f Billion\n", keys_per_launch / 1e9);
    
    cudaEvent_t start, stop;
    cudaEventCreate(&start); cudaEventCreate(&stop);
    
    uint64_t base = 0x4000000000000000ULL;
    
    cudaEventRecord(start);
    solver_kernel<<<blocks, threads>>>(base);
    cudaEventRecord(stop);
    cudaDeviceSynchronize();
    
    float ms;
    cudaEventElapsedTime(&ms, start, stop);
    
    double gkeys = (keys_per_launch / (ms/1000.0)) / 1e9;
    
    printf("Time: %.2f ms\n", ms);
    printf("Speed: %.2f Gkeys/s\n", gkeys);
    
    return 0;
}
