import hashlib
from ecdsa import SECP256k1

# SECP256K1
G = SECP256k1.generator

def to_uint256_parts(val):
    # Little Endian (8 x uint32)
    return [(val >> (32 * i)) & 0xFFFFFFFF for i in range(8)]

def generate():
    # Puzzle 71 Start
    start_k = 0x400000000000000000
    
    table_code = "#ifndef TABLE_GEN_CUH\n#define TABLE_GEN_CUH\n\n"
    
    # 1. Base Points (G, 2^9G, etc.)
    table_code += "__constant__ uint256 h_G_Table[8][2] = {\n"
    for i in range(8):
        p = (2**(9*i)) * G
        x = to_uint256_parts(p.x())
        y = to_uint256_parts(p.y())
        table_code += f"    {{{{{', '.join(hex(v) for v in x)}}}, {{{', '.join(hex(v) for v in y)}}}}},\n"
    table_code = table_code.rstrip(',\n') + "\n};\n\n"

    # 2. Thread Offsets (Start + tid)
    table_code += "__constant__ uint256 h_ThreadOffsets[256][2] = {\n"
    for tid in range(256):
        p = (start_k + tid) * G
        x = to_uint256_parts(p.x())
        y = to_uint256_parts(p.y())
        table_code += f"    {{{{{', '.join(hex(v) for v in x)}}}, {{{', '.join(hex(v) for v in y)}}}}},\n"
    table_code = table_code.rstrip(',\n') + "\n};\n\n"

    # 3. Alvo Real (1PWo3JeB9jrGwfHDNpdGK54CRas7fsVzXU)
    # Target Hash160: f6f5431d25bbf7b12e8add9af5e3475c44a0a5b8
    target = "f6f5431d25bbf7b12e8add9af5e3475c44a0a5b8"
    words = [int(target[i:i+8], 16) for i in range(0, 40, 8)]
    table_code += "__constant__ uint32_t c_TargetHash[5] = {" + ", ".join(hex(w) for w in words) + "};\n"
    
    table_code += "\n#endif\n"
    with open("table_gen.cuh", "w") as f:
        f.write(table_code)

if __name__ == "__main__":
    generate()
    print("table_gen.cuh pronto para busca massiva no range Puzzle 71.")
