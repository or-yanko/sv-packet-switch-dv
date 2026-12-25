# 4-Port Input-Queued Packet Switch (SystemVerilog RTL)

![Language](https://img.shields.io/badge/HDL-SystemVerilog%20(IEEE%201800)-blue)
![Architecture](https://img.shields.io/badge/Architecture-4x4%20Input--Queued-teal)
![Clock Domain](https://img.shields.io/badge/Clock%20Domains-Single%20Synchronous-informational)
![Lint](https://img.shields.io/badge/Verilator%20Lint-Clean%20(-Wall)-brightgreen)
![Stage](https://img.shields.io/badge/Status-Stage%201%20RTL%20Complete-orange)

![Status](https://img.shields.io/badge/status-in%20development-blue)
![Language](https://img.shields.io/badge/RTL-SystemVerilog-0f2942)
![Verification](https://img.shields.io/badge/DV-Python%20%7C%20cocotb-0369a1)
![Simulator](https://img.shields.io/badge/simulator-Verilator-success)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

---

## Project Goals

This project demonstrates end-to-end **Digital Design (RTL)** and **Design Verification (DV)** workflows commonly used in networking silicon and SoC development:
- Clean, lint-free synthesizable SystemVerilog (`verilator --Wall --lint-only`).
- Standardized `valid / ready` streaming interfaces with full downstream backpressure support.
- Fair multi-port arbitration preventing starvation under heavy 4-to-1 contention.
- Self-checking Python verification environment (`cocotb`) with randomized traffic and a multi-port scoreboard.

---

## Architecture Overview

The switch routes 32-bit streaming packets across **4 input ports** and **4 output ports**.

### Packet Format
| Field | Bits | Description |
| :--- | :---: | :--- |
| **Header — Destination Port** | `[1:0]` | Target output port index (`0` to `3`) |
| **Header — Payload Length** | `[7:2]` | Number of payload words following the header |
| **Header — Packet ID** | `[31:8]` | Unique identifier used by the scoreboard for tracking |
| **Payload Beats** | `[31:0]` | Data words; final word asserts `last = 1` |

*(Placeholder: add block diagram image at `docs/architecture.png` once completed)*

### Core Modules (`rtl/`)
| File | Description |
| :--- | :--- |
| `sync_fifo.sv` | Parameterized synchronous FWFT FIFO (`WIDTH=32`, `DEPTH=8/16`) with `valid/ready` interface, simultaneous R/W support, and `full`/`empty` flags. |
| `rr_arbiter.sv` | Per-output Round-Robin arbiter ensuring fairness (no starvation) with packet-level locking until the `last` beat handshake completes. |
| `crossbar.sv` | Purely combinational 4x4 routing matrix connecting granted inputs to outputs and propagating downstream `ready` backpressure. |
| `packet_switch_top.sv` | Top-level wrapper integrating 4 input FIFOs, header destination decoding, 4 arbiters, and the crossbar. |

---

## Repository Structure

```text
sv-packet-switch-dv/
├── rtl/                        # Synthesizable SystemVerilog RTL
│   ├── sync_fifo.sv
│   ├── rr_arbiter.sv
│   ├── crossbar.sv
│   └── packet_switch_top.sv
├── tb/                         # cocotb Verification Environment
│   ├── Makefile
│   ├── test_fifo.py
│   ├── test_arbiter.py
│   └── test_switch.py
├── docs/                       # Architecture diagrams & waveform captures
├── .gitignore
├── LICENSE
└── README.md
```

---

## Verification Roadmap (`tb/`)

- [x] **FIFO Basic Tests (`test_fifo.py`):** Reset behavior, write/read ordering, FWFT visibility.
- [ ] **FIFO Corner Cases:** Full/empty boundaries, simultaneous read/write, sustained backpressure stability.
- [ ] **Arbiter Unit Tests (`test_arbiter.py`):** Fairness under constant 4-port contention, packet-level grant locking.
- [ ] **Full-Switch Directed Tests (`test_switch.py`):** Point-to-point routing across all input/output port pairs.
- [ ] **Randomized Stress & Scoreboard:** 1,000+ concurrent random packets, 4-to-1 contention, random downstream `ready=0` injection, zero data loss verification.

---

## Prerequisites & Setup (macOS / Linux)

### 1. Install Tools
**macOS (Homebrew):**
```bash
brew install verilator python git
```

**Ubuntu / WSL2:**
```bash
sudo apt update
sudo apt install -y verilator gtkwave python3 python3-pip python3-venv make git
```

### 2. Clone & Configure Virtual Environment
```bash
git clone <YOUR_REPO_URL>
cd sv-packet-switch-dv

python3 -m venv .venv
source .venv/bin/activate
pip install --upgrade pip cocotb pytest
```

---

## Running Lint & Simulations

### Syntax & Lint Check
```bash
verilator --Wall --lint-only rtl/sync_fifo.sv
```

### Run Testbench
```bash
source .venv/bin/activate
cd tb
make
```

### Inspect Waveforms
Waveform files (`dump.fst` / `dump.vcd`) are automatically generated inside `tb/sim_build/` when `WAVES=1`. Open them directly in VS Code using **VaporView** or **WaveTrace**, or externally via **GTKWave**.

---

## Waveform Highlights
*(Placeholder: add screenshots from `docs/` after completing full-switch verification)*

---

## License
Distributed under the MIT License. See `LICENSE` for more information.