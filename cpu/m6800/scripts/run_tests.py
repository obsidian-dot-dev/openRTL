import os
import sys
import glob
import subprocess
import argparse
import json

# Configuration
TEST_DIR = 'generated_tests'
REF_DIR = 'processed_tests'
LOG_DIR = 'logs'
SIM_BIN = 'tb/obj_dir/Vm6800_core'
CONVERTER = 'scripts/convert_tests.py'

def run_command(cmd, verbose=False):
    try:
        result = subprocess.run(cmd, shell=True, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        return result.stdout
    except subprocess.CalledProcessError as e:
        if verbose:
            print(f"Error running command: {cmd}")
            print(e.stderr)
        return None

def main():
    parser = argparse.ArgumentParser(description='Run MC6800 Test Vectors')
    parser.add_argument('opcodes', metavar='OP', type=str, nargs='*', help='Opcodes to test (hex, e.g., 01 86), or "all"')
    args = parser.parse_args()

    if not os.path.exists(REF_DIR):
        os.makedirs(REF_DIR)
    if not os.path.exists(LOG_DIR):
        os.makedirs(LOG_DIR)
    
    # 1. Determine which tests to run
    if not args.opcodes or 'all' in args.opcodes:
        json_files = sorted(glob.glob(os.path.join(TEST_DIR, '*.json')))
    else:
        json_files = []
        for op in args.opcodes:
            op_clean = op.lower().replace('0x', '')
            f = os.path.join(TEST_DIR, f"{op_clean}.json")
            if os.path.exists(f):
                json_files.append(f)
            else:
                print(f"Warning: Test file {f} not found.")

    if not json_files:
        print("No tests found.")
        sys.exit(1)

    print(f"Found {len(json_files)} test files.")

    # 2. Compile the simulator
    print("Building simulator...")
    try:
        subprocess.run("make -C tb", shell=True, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except subprocess.CalledProcessError as e:
        print("Build failed:")
        print(e.stderr.decode())
        sys.exit(1)

    # 3. Run tests
    for json_file in json_files:
        base_name = os.path.basename(json_file)
        opcode_hex = base_name.replace('.json', '')
        ref_file = os.path.join(REF_DIR, base_name.replace('.json', '.ref'))
        log_file = os.path.join(LOG_DIR, f"{opcode_hex}.log")
        
        # Convert
        cmd = f"python3 {CONVERTER} {json_file} {REF_DIR}" 
        if run_command(cmd, verbose=True) is None:
             print(f"Conversion Failed for {base_name}.")
             sys.exit(1)
        
        # Run Simulation
        print(f"Testing {base_name}...", end=' ', flush=True)
        # Redirect both stdout and stderr to the log file
        sim_cmd = f"./{SIM_BIN} {ref_file} > {log_file} 2>&1"
        ret = os.system(sim_cmd)
        
        if ret == 0:
            print("PASS")
        else:
            print("FAIL")
            print("-" * 40)
            
            # Extract failing test index
            test_idx = None
            try:
                with open(log_file, 'r') as lf:
                    for line in lf:
                        if "FAIL Test" in line:
                            parts = line.split()
                            if len(parts) > 2:
                                test_idx = int(parts[2])
                                break
            except Exception:
                pass

            if test_idx is not None:
                print(f"Failed at Test Index: {test_idx}")
                try:
                    with open(json_file, 'r') as jf:
                        json_data = json.load(jf)
                        if test_idx < len(json_data):
                            print("Failing Test Vector:")
                            print(json.dumps(json_data[test_idx], indent=2))
                except Exception as e:
                    print(f"Could not load JSON vector: {e}")

            print("-" * 40)
            print(f"Last 20 lines of {log_file}:")
            subprocess.run(f"tail -n 20 {log_file}", shell=True)
            print("-" * 40)
            sys.exit(1) # Fail Fast

if __name__ == "__main__":
    main()
