import os
import subprocess
import sys

def run_command(cmd, desc):
    print(f"--- {desc} ---")
    ret = os.system(cmd)
    if ret != 0:
        print(f"FAILED: {desc}")
        return False
    return True

def main():
    success = True
    
    # 1. Linting
    # We suppress some warnings that are common in this style or known to be okay
    # -Wno-fatal is used to not stop on warnings during development, but for release we want -Wall
    success &= run_command("verilator --lint-only -Wall rtl/m6800_core.sv -Irtl/", "Linting")
    
    # 2. Build simulator
    success &= run_command("make -C tb", "Building Testbenches")
    
    # 3. Run Reset/Interrupt Test
    success &= run_command("./tb/obj_dir/Vm6800_reset_interrupts", "Reset/Interrupt Test")

    # 4. Run a representative set of tests
    # Running '01' (NOP) as a smoke test
    success &= run_command("python3 scripts/run_tests.py 01", "Instruction Smoke Test (NOP)")
    
    if not success:
        print("\nValidation FAILED")
        sys.exit(1)
    
    print("\nValidation SUCCESSFUL")

if __name__ == "__main__":
    main()
