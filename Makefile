# Makefile Ultra-Otimizado para Puzzle 71 Solver
NVCC = nvcc
CUDA_ARCH = -arch=sm_80
OPT_FLAGS = -O3 -use_fast_math --ptxas-options=-v -lineinfo
INCLUDES = -I.

# Flags para máxima performance
PERF_FLAGS = -Xcompiler "-O3 -march=native -ffast-math"

all: sanity_test

sanity_test: sanity_test.cu secp256k1_ptx.cuh table_gen.cuh
	$(NVCC) $(CUDA_ARCH) $(OPT_FLAGS) $(PERF_FLAGS) $(INCLUDES) \
		sanity_test.cu -o sanity_test

clean:
	rm -f sanity_test *.o

test: sanity_test
	./sanity_test

.PHONY: all clean test
