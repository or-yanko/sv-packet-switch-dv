# 4-Port Input-Queued Packet Switch (SystemVerilog RTL)

![Language](https://img.shields.io/badge/HDL-SystemVerilog%20(IEEE%201800)-blue)
![Architecture](https://img.shields.io/badge/Architecture-4x4%20Input--Queued-teal)
![Clock Domain](https://img.shields.io/badge/Clock%20Domains-Single%20Synchronous-informational)
![Lint](https://img.shields.io/badge/Verilator%20Lint-Clean%20(-Wall)-brightgreen)
![Stage](https://img.shields.io/badge/Status-Stage%201%20RTL%20Complete-orange)

A parameterized, synthesizable **4×4 Input-Queued (IQ) Packet Switch** implemented in SystemVerilog (`rtl/`). The design routes fixed-width words across four independent input ports and four independent output ports within a single synchronous clock domain, using per-input First-Word Fall-Through (FWFT) FIFOs, per-output Round-Robin arbiters, a purely combinational crossbar, and end-to-end `valid`/`ready` backpressure flow control.

> **Current Repository Scope (Stage 1 RTL):** This document covers the complete **Stage 1 SystemVerilog RTL** implementation (`sync_fifo.sv`, `rr_arbiter.sv`, `crossbar.sv`, and `packet_switch_top.sv`), targeting single-word arbitration with a forward-compatible 33-bit word format (including a reserved `last` bit). Stage 2 RTL extensions (multi-word packet grant-locking and `en_i`-gated pointer advancement) and Stage 3 Design Verification (`cocotb` + Verilator scoreboard and coverage) are documented in the [Roadmap](#9-known-stage-1-limitations--engineering-roadmap).

---

## Table of Contents

1. [Executive Overview & Key Specifications](#1-executive-overview--key-specifications)
2. [System Architecture](#2-system-architecture)
   - [2.1 Top-Level Block Diagram](#21-top-level-block-diagram)
   - [2.2 Data Path vs. Control Path](#22-data-path-vs-control-path)
   - [2.3 Architectural Choice: Input-Queued (IQ) Switching](#23-architectural-choice-input-queued-iq-switching)
3. [Word Format & Flattened Bus Conventions](#3-word-format--flattened-bus-conventions)
   - [3.1 33-Bit Word Bit-Field Layout](#31-33-bit-word-bit-field-layout)
   - [3.2 Flattened Data Bus Mapping (`132-bit`)](#32-flattened-data-bus-mapping-132-bit)
   - [3.3 Flattened Request & Grant Matrix Mapping (`16-bit`)](#33-flattened-request--grant-matrix-mapping-16-bit)
4. [Interface Protocol, Timing & Flow Control](#4-interface-protocol-timing--flow-control)
   - [4.1 `valid` / `ready` Handshake Semantics](#41-valid--ready-handshake-semantics)
   - [4.2 Latency & Cycle Timing Diagrams](#42-latency--cycle-timing-diagrams)
   - [4.3 Formal Combinational Loop Analysis](#43-formal-combinational-loop-analysis)
   - [4.4 Clocking & Reset Strategy](#44-clocking--reset-strategy)
5. [Detailed RTL Module Reference](#5-detailed-rtl-module-reference)
   - [5.1 `rtl/packet_switch_top.sv`](#51-rtlpacket_switch_topsv)
   - [5.2 `rtl/sync_fifo.sv`](#52-rtlsync_fifosv)
   - [5.3 `rtl/rr_arbiter.sv`](#53-rtlrr_arbitersv)
   - [5.4 `rtl/crossbar.sv`](#54-rtlcrossbarsv)
6. [Cycle-by-Cycle Operational Trace](#6-cycle-by-cycle-operational-trace)
7. [Repository Structure](#7-repository-structure)
8. [Static Analysis & Verilator Linting](#8-static-analysis--verilator-linting)
9. [Known Stage 1 Limitations & Engineering Roadmap](#9-known-stage-1-limitations--engineering-roadmap)
10. [Author](#10-author)
11. [תיעוד טכני בעברית (Hebrew Technical Documentation)](#11-תיעוד-טכני-בעברית-hebrew-technical-documentation)

---

## 1. Executive Overview & Key Specifications

The switch accepts incoming 33-bit words on up to four input ports simultaneously, buffers them in dedicated per-port synchronous FIFOs, decodes the 2-bit destination port embedded in each FIFO head word, resolves output port contention using independent round-robin arbiters, and switches both forward data/valid signals and reverse `ready` backpressure signals through a combinational crossbar.

| Specification | Value / Configuration | Notes |
|---|---|---|
| **Switch Topology** | 4 × 4 Input-Queued (Parameterized `NUM_PORTS`) | Fully parameterized via `NUM_PORTS`, `DATA_WIDTH`, `FIFO_DEPTH` |
| **Word Width** | `33` bits (`DATA_WIDTH = 33`) | `[32]` `last`, `[31:30]` `dest`, `[29:0]` `payload` |
| **Input Buffering** | 4 × `sync_fifo` (FWFT, `DEPTH = 8` each) | Total internal buffering: `4 × 8 = 32` words (`1,056` bits) |
| **Arbitration Policy** | Per-Output Round-Robin (`4 × rr_arbiter`) | Combinational one-hot `grant_o`, registered circular `ptr` |
| **Switching Fabric** | Purely Combinational `N × N` Crossbar | Bidirectional routing: forward (`data`, `valid`), reverse (`ready`) |
| **Flow Control** | `valid` / `ready` Handshake (Input & Output) | Zero-drop under backpressure; stalls propagate back to inputs |
| **Minimum Latency** | `1` clock cycle (input acceptance to output visibility) | Enabled by FWFT FIFO + combinational decode/arbiter/crossbar |
| **Peak Throughput** | Up to `4` words / clock cycle (`1` per output port) | Achieved when all 4 FIFO heads target distinct outputs |
| **Clocking** | Single synchronous clock domain (`clk`) | No internal clock multiplication or multi-port RAM required |
| **Reset** | Asynchronous active-high (`rst`) | Uniform across all sequential blocks (`sync_fifo`, `rr_arbiter`) |
| **Simulation Timescale** | `` `timescale 1ns / 1ps `` | Consistent across all RTL source files |

---

## 2. System Architecture

### 2.1 Top-Level Block Diagram

```text
+---------------------------------------------------------------------------------------------------+
|                                   packet_switch_top (4x4 IQ Switch)                               |
|                                                                                                   |
|  in_data_i[32:0],  in_valid_i[0]       fifo_data_o[32:0],  fifo_valid_o[0]    out_data_o[32:0],   |
|  ==============================> +----------+ ==============================> +--------+ ========>| Out 0
|  <------------------------------ |  FIFO 0  | <------------------------------ |        | <--------| (out_ready_i[0])
|            in_ready_o[0]         | sync_fifo|   |      fifo_ready_i[0]        |        |          |
|                                  +----------+   |                             |        |          |
|  in_data_i, in_valid_i[1]                |  fifo_data_o, valid  |        | out_data |
|  ==============================> +----------+ ==|===========================> |        | ========>| Out 1
|  <------------------------------ |  FIFO 1  | <-|---------------------------- |        | <--------| (out_ready_i[1])
|            in_ready_o[1]         | sync_fifo|   |  |   fifo_ready_i[1]        |crossbar|          |
|                                  +----------+   |  |                          | (Comb. |          |
|  in_data_i, in_valid_i[2]                |  |  fifo_data_o, val |  4x4)  | out_data |
|  ==============================> +----------+ ==|==|========================> |        | ========>| Out 2
|  <------------------------------ |  FIFO 2  | <-|--|------------------------- |        | <--------| (out_ready_i[2])
|            in_ready_o[2]         | sync_fifo|   |  |  |  fifo_ready_i[2]      |        |          |
|                                  +----------+   |  |  |                       |        |          |
|  in_data_i,in_valid_i[3]                |  |  |  fifo_data_o  |        | out_data |
|  ==============================> +----------+ ==|==|==|=====================> |        | ========>| Out 3
|  <------------------------------ |  FIFO 3  | <-|--|--|---------------------- |        | <--------| (out_ready_i[3])
|            in_ready_o[3]         | sync_fifo|   |  |  |  | fifo_ready_i[3]    +--------+          |
|                                  +----------+   |  |  |  |                         ^              |
|                                                 v  v  v  v                         |              |
|                                  +---------------------------------------+         |              |
|                                  |  Destination Decode (Combinational)   |         | grant[15:0]  |
|                                  |  Extracts + fifo_valid_o[0:3] |         |              |
|                                  +---------------------------------------+         |              |
|                                     |          |          |          |             |              |
|                                 req[3:0]   req[7:4]   req[11:8]  req        |              |
|                                     v          v          v          v             |              |
|                                 +-------+  +-------+  +-------+  +-------+         |              |
|                                 |rr_arb |  |rr_arb |  |rr_arb |  |rr_arb |         |              |
|                                 |   0   |  |   1   |  |   2   |  |   3   |         |              |
|                                 +-------+  +-------+  +-------+  +-------+         |              |
|                                     |          |          |          |             |              |
|                                 grant[3:0] grant[7:4] grant[11:8] grant     |              |
|                                     +----------+----------+----------+-------------+              |
+---------------------------------------------------------------------------------------------------+
```

### 2.2 Data Path vs. Control Path

The RTL cleanly partitions the hardware into two distinct structural paths:

1. **Data Path (Forward Storage & Switching):**
   - External input ports `In 0..3` never connect directly to the crossbar. Every incoming word is first written into its dedicated `sync_fifo` instance (`u_fifo[0..3]`) on a rising clock edge when `in_valid_i[i] && in_ready_o[i]` is asserted.
   - Because `sync_fifo` operates in **First-Word Fall-Through (FWFT)** mode, the oldest stored word is immediately presented on `fifo_data_o` with `fifo_valid_o[i] = 1` without requiring an explicit read-enable strobe prior to inspection.
   - The combinational `crossbar` multiplexes `fifo_data_o` and `fifo_valid_o` from each granted input FIFO to the corresponding output port (`out_data_o`, `out_valid_o`).

2. **Control Path (Destination Decode, Arbitration & Reverse Backpressure):**
   - A combinational decoder inspects `fifo_valid_o[j]` and the 2-bit destination field `[31:30]` of every FIFO head word to generate a 16-bit flattened request matrix `req[15:0]`.
   - Four independent `rr_arbiter` instances (`u_arbiter[0..3]`), one assigned to each output port, evaluate their respective 4-bit request slices and assert one-hot 4-bit grant vectors (`grant[15:0]`).
   - Inside `crossbar`, the grant vector simultaneously routes each output port's external `out_ready_i[j]` signal backward to `fifo_ready_i[i]`, which drives `sync_fifo.ready_i`. A FIFO pops its head word on the next rising edge **if and only if** both:
     - It has a valid word (`fifo_valid_o[i] == 1`), **and**
     - An output arbiter granted it **and** that output port asserted `out_ready_i[j] == 1` (`fifo_ready_i[i] == 1`).

### 2.3 Architectural Choice: Input-Queued (IQ) Switching

This switch implements an **Input-Queued (IQ)** topology rather than an Output-Queued (OQ) or Shared-Memory topology for the following hardware engineering reasons:

| Property | Input-Queued (This Design) | Output-Queued (OQ) |
|---|---|---|
| **Memory Bandwidth per Port** | `1` write + `1` read per clock cycle (`1×` line rate) | Up to `N` writes + `1` read per clock cycle (`N×` speedup or multi-port RAM) |
| **Clock Domain Requirement** | Single clock domain (`clk`) | Often requires `N×` internal clock frequency |
| **Hardware Complexity** | Low: `N` standard 1R1W FIFOs + `N` arbiters + `N×N` crossbar | High: `N` multi-write-port memories or `N×` speedup fabric |
| **Primary Trade-Off** | Subject to **Head-of-Line (HoL) Blocking** | Immune to HoL blocking |

#### Concrete Head-of-Line (HoL) Blocking Example
Suppose `FIFO 0` contains two words in sequence:
- Head word `W0`: `dest = Out 1`
- Second word `W1`: `dest = Out 2`

If `Out 1` is stalled (`out_ready_i[1] == 0`) or busy serving another input, `W0` remains at the head of `FIFO 0`. Even if `Out 2` is completely idle (`out_ready_i[2] == 1` and no other FIFO targets `Out 2`), `W1` cannot be decoded or forwarded until `W0` is popped. Under uniform i.i.d. random traffic with infinitely large $N$, IQ switches saturate at $(2 - \sqrt{2}) \approx 58.6\%$ throughput (and $\approx 65.5\%$ for $N = 4$). Avoiding HoL blocking without memory speedup requires Virtual Output Queues (VOQs — $N^2$ FIFOs), which is intentionally outside the scope of this compact 4-FIFO architecture.

---

## 3. Word Format & Flattened Bus Conventions

### 3.1 33-Bit Word Bit-Field Layout

Every word entering, buffered inside, and exiting the switch follows a uniform 33-bit structure (`DATA_WIDTH = 33`):

```text
  Bit:    32     31   30   29                                               0
        +------+---------+---------------------------------------------------+
        | last |  dest   |                      payload                      |
        +------+---------+---------------------------------------------------+
         1 bit    2 bits                        30 bits
```

| Field | Bit Range | Width | Encoding / Values | Role in Stage 1 (Current RTL) | Role in Stage 2 (Planned) |
|---|---|---|---|---|---|
| **`last`** | `[32]` | `1` bit | `1'b0` = intermediate word<br>`1'b1` = final word of packet | Stored in `sync_fifo` and forwarded intact through `crossbar`; not inspected by arbiters (set to `1'b1` for single-word packets). | Releases the per-output grant lock when `out_valid_o[j] && out_ready_i[j] && out_last[j]` is high. |
| **`dest`** | `[31:30]` | `2` bits (`$clog2(NUM_PORTS)`) | `2'b00` → `Out 0`<br>`2'b01` → `Out 1`<br>`2'b10` → `Out 2`<br>`2'b11` → `Out 3` | Decoded combinationally from the head of each input FIFO to drive `req[15:0]`. | Decoded on packet start (first word) to select the target output port; subsequent words follow the locked grant. |
| **`payload`** | `[29:0]` | `30` bits | Arbitrary user data | Stored and forwarded bit-for-bit without modification. | Stored and forwarded bit-for-bit without modification. |

The destination bit offset is computed parametrically inside `packet_switch_top.sv`:
```systemverilog
localparam int DEST_PORT_W = $clog2(NUM_PORTS);            // 2 for NUM_PORTS = 4
localparam int DEST_LSB    = DATA_WIDTH - 1 - DEST_PORT_W; // 30 for DATA_WIDTH = 33 -> bits
```

### 3.2 Flattened Data Bus Mapping (`132-bit`)

Rather than exposing 2D unpacked arrays on module ports (which have uneven support across SystemVerilog simulators, linters, and synthesis tools), multi-port buses are flattened into 1D packed vectors. Individual port slices are accessed using **indexed part-select** (`[port * DATA_WIDTH +: DATA_WIDTH]`).

For `NUM_PORTS = 4` and `DATA_WIDTH = 33`, the flattened buses `in_data_i`, `fifo_data_o`, and `out_data_o` are `132` bits wide (`[131:0]`):

| Port Index (`p`) | Indexed Part-Select Expression | Full Word Bit Range | `last` Bit | `dest` Bits (`[p*33 + 30 +: 2]`) | `payload` Bits |
|---|---|---|---|---|---|
| **Port 0** | `[0 * 33 +: 33]` | `[32:0]` | `[32]` | `[31:30]` | `[29:0]` |
| **Port 1** | `[1 * 33 +: 33]` | `[65:33]` | `[65]` | `[64:63]` | `[62:33]` |
| **Port 2** | `[2 * 33 +: 33]` | `[98:66]` | `[98]` | `[97:96]` | `[95:66]` |
| **Port 3** | `[3 * 33 +: 33]` | `[131:99]` | `[131]` | `[130:129]` | `[128:99]` |

Vector concatenation order (MSB to LSB): `{port_3, port_2, port_1, port_0}`.

### 3.3 Flattened Request & Grant Matrix Mapping (`16-bit`)

Both `req[15:0]` and `grant[15:0]` encode a $4 \times 4$ binary matrix packed in **output-major order**:

$$\text{bit\_index}(\text{out\_port } j,\ \text{in\_fifo } i) = j \times \text{NUM\_PORTS} + i$$

Because there is one `rr_arbiter` per output port `j`, this layout allows each arbiter to connect directly to a contiguous 4-bit slice (`[j*4 +: 4]`) without bit-shuffling or transposition logic:

| Output Port (`j`) | Contiguous Slice | Bit `i=0` (`FIFO 0`) | Bit `i=1` (`FIFO 1`) | Bit `i=2` (`FIFO 2`) | Bit `i=3` (`FIFO 3`) | Driven By |
|---|---|---|---|---|---|---|
| **Out 0 (`j = 0`)** | `[3:0]` | bit `0` | bit `1` | bit `2` | bit `3` | `u_arbiter[0]` |
| **Out 1 (`j = 1`)** | `[7:4]` | bit `4` | bit `5` | bit `6` | bit `7` | `u_arbiter[1]` |
| **Out 2 (`j = 2`)** | `[11:8]` | bit `8` | bit `9` | bit `10` | bit `11` | `u_arbiter[2]` |
| **Out 3 (`j = 3`)** | `[15:12]` | bit `12` | bit `13` | bit `14` | bit `15` | `u_arbiter[3]` |

**Matrix Invariants:**
- **Row invariant (per output `j`):** For every output `j`, `grant[j*4 +: 4]` is guaranteed **one-hot or zero** (`$onehot0`) by `rr_arbiter`. At most one input FIFO drives any output port in a given cycle.
- **Column invariant (per input `i`):** For every input FIFO `i`, its head word has a single 2-bit `dest` value, so at most one bit among `{req[0*4+i], req[1*4+i], req[2*4+i], req[3*4+i]}` can be `1`. Consequently, at most one output arbiter can grant FIFO `i` in a given cycle.

---

## Prerequisites & Setup (macOS / Linux)

### 1. Install Tools
**macOS (Homebrew):**
```bash
brew install verilator python git
```

#### Scenario B: Output Contention (`In 0` and `In 1` both target `Out 0`, `ptr` starts at `0`)

```text
Cycle:               |   T0   |   T1   |   T2   |   T3   |
clk:             ____/‾‾‾‾\___/‾‾‾‾\___/‾‾‾‾\___/‾‾‾‾\___

FIFO 0 valid:    _____________/‾‾‾‾‾‾‾‾\_________________  (holds A -> Out 0)
FIFO 1 valid:    _____________/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\________  (holds B -> Out 0)

arb0.ptr:            |   0    |   0    |   1    |   2    |
arb0.req_i[3:0]:     |  0000  |  0011  |  0010  |  0000  |
arb0.grant_o[3:0]:   |  0000  |  0001  |  0010  |  0000  |

out_valid_o[0]:  _____________/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\________
out_ready_i[0]:  ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾
out_data_o[0]:   xxxxxxxxxxxxx|   A    |   B    |xxxxxxxx
fifo_ready_i[0]: _____________/‾‾‾‾‾‾‾‾\_________________  (pops A at Edge T2)
fifo_ready_i[1]: ______________________/‾‾‾‾‾‾‾‾\________  (pops B at Edge T3)
```

#### Scenario C: Downstream Backpressure Propagation (`out_ready_i[2] = 0`)

```text
1. Downstream receiver deasserts out_ready_i[2] = 0.
2. crossbar routes out_ready_i[2] (= 0) to fifo_ready_i[i] (= 0) for whichever FIFO i targets Out 2.
3. sync_fifo[i] sees do_rd = valid_o && ready_i = 0 -> rd_ptr holds, head word stays stable on data_o.
4. Incoming words continue to write into sync_fifo[i] until count == FIFO_DEPTH (8).
5. sync_fifo[i] asserts full_o = 1 -> deasserts ready_o = 0 -> in_ready_o[i] = 0.
6. Upstream transmitter stalls without dropping words.
7. Once out_ready_i[2] returns to 1, do_rd = 1 pops the head word on the next rising clock edge,
   count decrements to 7, and in_ready_o[i] reasserts to 1 on the following cycle.
```

### 4.3 Formal Combinational Loop Analysis

Because destination decoding, `rr_arbiter.grant_o`, and `crossbar` are all combinational, verifying the absence of combinational loops is mandatory. Every signal path across `packet_switch_top` starts at a flip-flop output or primary input and terminates at a flip-flop input or primary output:

| Path | Starting Registers / Inputs | Combinational Logic Traversed | Terminating Registers / Outputs |
|---|---|---|---|
| **Forward Data/Valid** | `sync_fifo.mem`, `sync_fifo.rd_ptr`, `sync_fifo.count`, `rr_arbiter.ptr` | Destination Decode → `rr_arbiter.grant_o` → `crossbar` | Primary outputs `out_data_o`, `out_valid_o` |
| **Reverse Ready (Backpressure)** | Primary input `out_ready_i` + `rr_arbiter.grant_o` | `crossbar` → `fifo_ready_i` → `sync_fifo.do_rd` | `sync_fifo.rd_ptr` (D), `sync_fifo.count` (D) |
| **Input Ready** | `sync_fifo.count` | `full_o = (count == DEPTH)` → `ready_o = !full_o` | Primary output `in_ready_o` |
| **Input Write** | Primary input `in_valid_i`, `in_data_i` + `sync_fifo.count` | `do_wr = valid_i && ready_o` | `sync_fifo.mem` (D), `sync_fifo.wr_ptr` (D), `sync_fifo.count` (D) |
| **Arbiter Next-State** | `sync_fifo.mem`, `sync_fifo.rd_ptr`, `sync_fifo.count`, `rr_arbiter.ptr` | Destination Decode → `rr_arbiter.next_ptr` | `rr_arbiter.ptr` (D) |

Notice that `fifo_ready_i` feeds **only** the next-state D-inputs of `sync_fifo` (`rd_ptr`, `count`), and never feeds back combinationally into `fifo_valid_o`, `fifo_data_o`, `in_ready_o`, or `req`. Therefore, the circuit is strictly acyclic (a valid DAG between clock edges).

### 4.4 Clocking & Reset Strategy

- **Single Clock Domain:** All sequential logic (`4 × sync_fifo`, `4 × rr_arbiter`) triggers on `posedge clk`. No CDC synchronizers are needed inside the switch.
- **Asynchronous Active-High Reset (`rst`):** Every `always_ff` block uses `always_ff @(posedge clk, posedge rst)` with `if (rst)` clearing all state registers immediately upon reset assertion:
  - `sync_fifo`: `wr_ptr <= '0`, `rd_ptr <= '0`, `count <= '0` (resulting in `empty_o = 1`, `valid_o = 0`, `full_o = 0`, `ready_o = 1`).
  - `rr_arbiter`: `ptr <= '0` (priority starts at `FIFO 0` after reset release).
  - `sync_fifo.mem` is intentionally not reset to avoid synthesizing unnecessary reset trees across storage arrays; `mem[rd_ptr]` is gated by `valid_o = !empty_o = 0` until a valid write occurs.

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