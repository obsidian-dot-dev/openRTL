import json
import sys
import glob
import os

def convert_file(json_path, output_path):
    with open(json_path, 'r') as f:
        tests = json.load(f)
    
    with open(output_path, 'w') as f:
        for test in tests:
            # Format: pc s a b x cc | num_cycles | addr val type ... | final_pc s a b x cc
            init = test['initial']
            final = test['final']
            cycles = test['cycles']
            
            line = f"{init['pc']} {init['s']} {init['a']} {init['b']} {init['x']} {init['cc']} "
            line += f"{len(cycles)} "
            for c in cycles:
                # type: read=0, write=1, internal=2
                ctype = 0 if c[2] == 'read' else (1 if c[2] == 'write' else 2)
                line += f"{c[0]} {c[1]} {ctype} "
            
            line += f"{final['pc']} {final['s']} {final['a']} {final['b']} {final['x']} {final['cc']}\n"
            f.write(line)

if __name__ == "__main__":
    if len(sys.argv) < 3:
        print("Usage: convert_tests.py <input_glob> <output_dir>")
        sys.exit(1)
    
    files = glob.glob(sys.argv[1])
    out_dir = sys.argv[2]
    os.makedirs(out_dir, exist_ok=True)
    
    for f in files:
        name = os.path.basename(f).replace('.json', '.ref')
        convert_file(f, os.path.join(out_dir, name))
        print(f"Converted {f}")
