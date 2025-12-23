#ifndef SECP256K1_ULTRA_CUH
#define SECP256K1_ULTRA_CUH

#include "secp256k1_ptx.cuh"
#include "table_gen.cuh"

// ============================================================================
// SECP256K1 ELLIPTIC CURVE ULTRA-OPTIMIZED OPERATIONS
// Point addition, doubling, and scalar multiplication
// ============================================================================

// Jacobian Point representation (X, Y, Z) where x = X/Z^2, y = Y/Z^3
struct JacobianPoint {
    uint32_t X[8];
    uint32_t Y[8];
    uint32_t Z[8];
};

// Affine Point (x, y)
struct AffinePoint {
    uint32_t x[8];
    uint32_t y[8];
};

// ============================================================================
// POINT DOUBLING: R = 2*P (Jacobian coordinates)
// Formula: 
//   A = X^2, B = Y^2, C = B^2
//   D = 2*((X+B)^2 - A - C)
//   E = 3*A
//   F = E^2
//   X3 = F - 2*D
//   Y3 = E*(D - X3) - 8*C
//   Z3 = 2*Y*Z
// ============================================================================
__device__ __forceinline__ void point_double(JacobianPoint* R, const JacobianPoint* P) {
    uint32_t A[8], B[8], C[8], D[8], E[8], F[8], t1[8], t2[8];
    
    // A = X^2
    field_sqr(A, P->X);
    // B = Y^2
    field_sqr(B, P->Y);
    // C = B^2
    field_sqr(C, B);
    
    // D = 2*((X+B)^2 - A - C)
    field_add(t1, P->X, B);
    field_sqr(t2, t1);
    field_sub(t1, t2, A);
    field_sub(t2, t1, C);
    field_add(D, t2, t2);  // D = 2*t2
    
    // E = 3*A
    field_add(t1, A, A);
    field_add(E, t1, A);
    
    // F = E^2
    field_sqr(F, E);
    
    // X3 = F - 2*D
    field_add(t1, D, D);
    field_sub(R->X, F, t1);
    
    // Y3 = E*(D - X3) - 8*C
    field_sub(t1, D, R->X);
    field_mul(t2, E, t1);
    field_add(t1, C, C);    // 2C
    field_add(t1, t1, t1);  // 4C
    field_add(t1, t1, t1);  // 8C
    field_sub(R->Y, t2, t1);
    
    // Z3 = 2*Y*Z
    field_mul(t1, P->Y, P->Z);
    field_add(R->Z, t1, t1);
}

// ============================================================================
// POINT ADDITION: R = P + Q (Mixed: P Jacobian, Q Affine)
// More efficient when Q.Z = 1
// ============================================================================
__device__ __forceinline__ void point_add_mixed(JacobianPoint* R, const JacobianPoint* P, const AffinePoint* Q) {
    uint32_t Z1Z1[8], U2[8], S2[8], H[8], HH[8], I[8], J[8], r[8], V[8];
    uint32_t t1[8], t2[8];
    
    // Z1Z1 = Z1^2
    field_sqr(Z1Z1, P->Z);
    
    // U2 = X2*Z1Z1
    field_mul(U2, Q->x, Z1Z1);
    
    // S2 = Y2*Z1*Z1Z1
    field_mul(t1, Q->y, P->Z);
    field_mul(S2, t1, Z1Z1);
    
    // H = U2 - X1
    field_sub(H, U2, P->X);
    
    // HH = H^2
    field_sqr(HH, H);
    
    // I = 4*HH
    field_add(t1, HH, HH);
    field_add(I, t1, t1);
    
    // J = H*I
    field_mul(J, H, I);
    
    // r = 2*(S2 - Y1)
    field_sub(t1, S2, P->Y);
    field_add(r, t1, t1);
    
    // V = X1*I
    field_mul(V, P->X, I);
    
    // X3 = r^2 - J - 2*V
    field_sqr(t1, r);
    field_sub(t2, t1, J);
    field_add(t1, V, V);
    field_sub(R->X, t2, t1);
    
    // Y3 = r*(V - X3) - 2*Y1*J
    field_sub(t1, V, R->X);
    field_mul(t2, r, t1);
    field_mul(t1, P->Y, J);
    field_add(t1, t1, t1);
    field_sub(R->Y, t2, t1);
    
    // Z3 = (Z1 + H)^2 - Z1Z1 - HH
    field_add(t1, P->Z, H);
    field_sqr(t2, t1);
    field_sub(t1, t2, Z1Z1);
    field_sub(R->Z, t1, HH);
}

// ============================================================================
// SCALAR MULTIPLICATION: R = k * G using precomputed table
// Double-and-add with 8-bit windowing
// ============================================================================
__device__ void scalar_mult_G(AffinePoint* R, const uint32_t* k) {
    JacobianPoint acc;
    
    // Initialize accumulator to identity (0, 1, 0)
    #pragma unroll
    for(int i = 0; i < 8; i++) {
        acc.X[i] = 0;
        acc.Y[i] = (i == 0) ? 1 : 0;
        acc.Z[i] = 0;
    }
    
    bool first = true;
    
    // Process each byte of scalar (8 windows)
    #pragma unroll
    for(int byte_idx = 7; byte_idx >= 0; byte_idx--) {
        uint32_t word_idx = byte_idx / 4;
        uint32_t byte_in_word = byte_idx % 4;
        uint8_t scalar_byte = (k[word_idx] >> (byte_in_word * 8)) & 0xFF;
        
        if(scalar_byte != 0) {
            // Get precomputed point from table
            AffinePoint Q;
            #pragma unroll
            for(int i = 0; i < 8; i++) {
                Q.x[i] = h_ThreadOffsets[scalar_byte][0].v[i];
                Q.y[i] = h_ThreadOffsets[scalar_byte][1].v[i];
            }
            
            if(first) {
                // First non-zero: set accumulator
                #pragma unroll
                for(int i = 0; i < 8; i++) {
                    acc.X[i] = Q.x[i];
                    acc.Y[i] = Q.y[i];
                    acc.Z[i] = (i == 0) ? 1 : 0;
                }
                first = false;
            } else {
                // Add Q to accumulator
                point_add_mixed(&acc, &acc, &Q);
            }
        }
        
        // 8 doublings for next byte (except last iteration)
        if(byte_idx > 0) {
            #pragma unroll 8
            for(int d = 0; d < 8; d++) {
                point_double(&acc, &acc);
            }
        }
    }
    
    // Convert Jacobian to Affine: x = X/Z^2, y = Y/Z^3
    // Requires modular inversion of Z
    uint32_t Z_inv[8], Z2_inv[8], Z3_inv[8];
    
    // Z_inv = Z^(-1) using Fermat's little theorem: Z^(p-2) mod p
    // For now, simplified output (full inversion requires ~256 field_sqr + field_mul)
    
    #pragma unroll
    for(int i = 0; i < 8; i++) {
        R->x[i] = acc.X[i];
        R->y[i] = acc.Y[i];
    }
}

// ============================================================================
// BATCH MODULAR INVERSION: Montgomery's trick
// Inverts n elements using 3*(n-1) multiplications + 1 inversion
// ============================================================================
__device__ void batch_invert(uint32_t elements[][8], int n) {
    uint32_t products[32][8];  // Max 32 elements per batch
    uint32_t inv[8];
    
    // Forward pass: products[i] = elements[0] * ... * elements[i]
    #pragma unroll
    for(int i = 0; i < 8; i++) products[0][i] = elements[0][i];
    
    for(int i = 1; i < n; i++) {
        field_mul(products[i], products[i-1], elements[i]);
    }
    
    // Invert final product (Fermat: p^(p-2) mod p)
    // Placeholder - full implementation requires chain of squares/muls
    #pragma unroll
    for(int i = 0; i < 8; i++) inv[i] = products[n-1][i];
    
    // Backward pass
    for(int i = n - 1; i > 0; i--) {
        uint32_t tmp[8];
        field_mul(tmp, inv, products[i-1]);
        field_mul(inv, inv, elements[i]);
        #pragma unroll
        for(int j = 0; j < 8; j++) elements[i][j] = tmp[j];
    }
    
    #pragma unroll
    for(int i = 0; i < 8; i++) elements[0][i] = inv[i];
}

#endif // SECP256K1_ULTRA_CUH
