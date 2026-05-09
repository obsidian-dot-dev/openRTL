import os
import subprocess
import re

CONFIGS = {
    "Heterogeneous": "{128, 64, 32, 16}",
    "Homogeneous 128-bit": "{128, 128, 128, 128}",
}

PORT_FREQS = [20, 48, 96, 133]
SDRAM_FREQ = 133

PKG_FILE = "src/sdram_pkg.sv"
TEST_FILE = "tb/verilator_stresstest.cpp"

def update_pkg(widths_str):
    with open(PKG_FILE, "r") as f:
        content = f.read()
    
    content = re.sub(
        r"localparam port_widths_t PORT_WIDTHS = '\{.*?\};",
        f"localparam port_widths_t PORT_WIDTHS = '{widths_str};",
        content
    )
    
    # Ensure SDRAM frequency matches in package
    content = re.sub(
        r"localparam int CLOCK_SPEED_MHZ     = \d+;",
        f"localparam int CLOCK_SPEED_MHZ     = {SDRAM_FREQ};",
        content
    )
    
    with open(PKG_FILE, "w") as f:
        f.write(content)

def update_cpp(widths_str):
    nums = widths_str.strip("{}").replace(" ", "").split(",")
    arr_str = "{" + ", ".join(nums) + "}"
    
    with open(TEST_FILE, "r") as f:
        content = f.read()
        
    content = re.sub(
        r"std::vector<int> widths = \{.*?\};",
        f"std::vector<int> widths = {arr_str};",
        content
    )
    
    with open(TEST_FILE, "w") as f:
        f.write(content)

def run_test(name, widths_str, port_freq):
    print(f"\n==========================================================")
    print(f" Config: {name} {widths_str} | Port Clks: {port_freq}MHz")
    print(f"==========================================================\n")
    update_pkg(widths_str)
    update_cpp(widths_str)
    
    # Pass SIMULATION=1 via EXTRA_FLAGS
    env = os.environ.copy()
    env["SDRAM_MHZ"] = str(SDRAM_FREQ)
    env["PORT_MHZ"] = str(port_freq)

    build = subprocess.run(["make", "Vtb_sdram_stresstest", "EXTRA_FLAGS=-GSIMULATION=1"], 
                           capture_output=True, text=True)
    if build.returncode != 0:
        print("BUILD FAILED!")
        print(build.stdout)
        print(build.stderr)
        return
    
    try:
        run = subprocess.run(["./Vtb_sdram_stresstest"], env=env, capture_output=True, text=True, timeout=30)
    except subprocess.TimeoutExpired:
        print("RUN TIMEOUT!")
        return

    if run.returncode != 0:
        print("RUN FAILED!")
        print(run.stdout)
        print(run.stderr)
        return
        
    lines = run.stdout.split('\n')
    for line in lines:
        if ">>>" in line or "BW" in line or "Port" in line or re.match(r"^\d\s+\d", line):
            print(line)

for name, widths in CONFIGS.items():
    for freq in PORT_FREQS:
        run_test(name, widths, freq)
