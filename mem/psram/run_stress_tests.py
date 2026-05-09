import os
import subprocess
import re

# We can test both Sync Burst and Async AD-MUX modes
MODES = {
    "Sync Burst (133MHz)": 1,
    "Async AD-MUX (100MHz)": 0
}

CONFIGS = {
    "Heterogeneous": "{128, 64, 32, 16}",
    "Homogeneous 128-bit": "{128, 128, 128, 128}",
}

PORT_FREQS = [20, 48, 96, 133]
PSRAM_FREQ = 133

PKG_FILE = "src/psram_pkg.sv"
TEST_FILE = "tb/verilator_stresstest.cpp"

def update_pkg(widths_str):
    with open(PKG_FILE, "r") as f:
        content = f.read()
    
    content = re.sub(
        r"localparam port_widths_t PORT_WIDTHS = '\{.*?\};",
        f"localparam port_widths_t PORT_WIDTHS = '{widths_str};",
        content
    )
    
    # Ensure PSRAM frequency matches in package
    content = re.sub(
        r"localparam int CLOCK_SPEED_MHZ = \d+;",
        f"localparam int CLOCK_SPEED_MHZ = {PSRAM_FREQ};",
        content
    )
    
    with open(PKG_FILE, "w") as f:
        f.write(content)

def update_cpp(widths_str):
    # Just extract the numbers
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

def run_test(mode_name, mode_val, cfg_name, widths_str, port_freq):
    print(f"\n==========================================================")
    print(f" Mode: {mode_name} | Config: {cfg_name} {widths_str} | Port Clks: {port_freq}MHz")
    print(f"==========================================================\n")
    update_pkg(widths_str)
    update_cpp(widths_str)
    
    env = os.environ.copy()
    env["PSRAM_MHZ"] = str(PSRAM_FREQ)
    env["PORT_MHZ"] = str(port_freq)

    # Build with specific SYNC_MODE
    cmd = [
        "make", "Vtb_psram_stresstest", 
        f"EXTRA_FLAGS=-GSYNC_MODE={mode_val} -GSIMULATION=1"
    ]
    build = subprocess.run(cmd, capture_output=True, text=True)
    if build.returncode != 0:
        print("BUILD FAILED!")
        print(build.stdout)
        print(build.stderr)
        return
    
    try:
        run = subprocess.run(["./Vtb_psram_stresstest"], env=env, capture_output=True, text=True, timeout=20)
    except subprocess.TimeoutExpired:
        print("RUN TIMEOUT!")
        return

    if run.returncode != 0:
        print("RUN FAILED!")
        print(run.stdout)
        print(run.stderr)
        return
        
    # Extract summary
    lines = run.stdout.split('\n')
    for i, line in enumerate(lines):
        if ">>>" in line or "BW" in line or "Port" in line or re.match(r"^\d\s+\d", line):
            print(line)

for m_name, m_val in MODES.items():
    for c_name, widths in CONFIGS.items():
        for freq in PORT_FREQS:
            run_test(m_name, m_val, c_name, widths, freq)
