# 4-Port Packet Switch IP (SystemVerilog & cocotb)

4x4 Packet Switch IP core implemented in synthesizable SystemVerilog with synchronous input FIFOs, round-robin arbitration, and an automated Python (`cocotb`) verification environment.

## Prerequisites (macOS)

```bash
brew install verilator python git
```

## Setup & Installation

```bash
# Clone the repository
git clone <YOUR_REPO_URL>
cd sv-packet-switch-dv

# Create and activate virtual environment
python3 -m venv .venv
source .venv/bin/activate

# Install verification dependencies
pip install --upgrade pip cocotb pytest
```

## Running Simulations

```bash
# Activate virtual environment (if not already active)
source .venv/bin/activate

# Run FIFO testbench
cd tb
make
```

## Lint Check

```bash
verilator --Wall --lint-only rtl/sync_fifo.sv
```
