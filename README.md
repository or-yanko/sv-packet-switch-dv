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

## 4. Interface Protocol, Timing & Flow Control

### 4.1 `valid` / `ready` Handshake Semantics

Both the ingress (`in_valid_i` / `in_ready_o`) and egress (`out_valid_o` / `out_ready_i`) interfaces adhere to standard synchronous `valid`/`ready` handshake rules:

- **Input transfer on port `i`:** Occurs on the rising edge of `clk` if and only if `in_valid_i[i] == 1 && in_ready_o[i] == 1`.
  - `in_ready_o[i]` is driven directly by `!fifo_full[i]`. It depends solely on the internal `count` register of `FIFO i` and does **not** depend combinationally on `in_valid_i[i]` or `out_ready_i`.
- **Output transfer on port `j`:** Occurs on the rising edge of `clk` if and only if `out_valid_o[j] == 1 && out_ready_i[j] == 1`.
  - `out_valid_o[j]` is driven from the granted FIFO's `valid_o` through the combinational crossbar. It does **not** depend combinationally on `out_ready_i[j]`.
- **Simultaneous read and write:** When `FIFO i` is partially full (`0 < count < DEPTH`), a simultaneous write (`do_wr = 1`) and read (`do_rd = 1`) on the same clock edge advances both `wr_ptr` and `rd_ptr` while keeping `count` unchanged. When `FIFO i` is completely full (`count == DEPTH`), `in_ready_o[i] = 0`, so `do_wr` is blocked until a read decrements `count` on a subsequent cycle (preventing combinational `out_ready_i -> in_ready_o` coupling).

### 4.2 Latency & Cycle Timing Diagrams

#### Scenario A: Uncontested Single-Word Transfer (`In 0 -> Out 2`, 1-Cycle Latency)

```text
Cycle:               |   T0   |   T1   |   T2   |
clk:             ____/‾‾‾‾\___/‾‾‾‾\___/‾‾‾‾\___

in_valid_i[0]:   ____/‾‾‾‾‾‾‾‾\_________________
in_ready_o[0]:   ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾
in_data_i[0]:    xxxx|  W0(d=2) |xxxxxxxxxxxxxxx
                     ^-- Edge T1: W0 written into FIFO 0 (count: 0 -> 1)

fifo_valid_o[0]: _____________/‾‾‾‾‾‾‾‾\________
req[2*4 + 0]:    _____________/‾‾‾‾‾‾‾‾\________
grant[2*4 + 0]:  _____________/‾‾‾‾‾‾‾‾\________ (combinational)

out_valid_o[2]:  _____________/‾‾‾‾‾‾‾‾\________
out_ready_i[2]:  ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾
out_data_o[2]:   xxxxxxxxxxxxx| W0(d=2) |xxxxxxx
                              ^-- Edge T2: W0 popped from FIFO 0 (count: 1 -> 0)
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

## 5. Detailed RTL Module Reference

### 5.1 `rtl/packet_switch_top.sv`

Top-level structural integration module that instantiates the four input FIFOs, implements the combinational destination decoder, instantiates the four output round-robin arbiters, and connects them to the combinational crossbar.

#### Parameters & Localparams

| Name | Kind | Default / Formula | Description |
|---|---|---|---|
| `NUM_PORTS` | `parameter int` | `4` | Number of switch input and output ports ($N$) |
| `DATA_WIDTH` | `parameter int` | `33` | Bit width of each data word (`[32]=last`, `[31:30]=dest`, `[29:0]=payload`) |
| `FIFO_DEPTH` | `parameter int` | `8` | Storage depth (in words) of each input `sync_fifo` |
| `DEST_PORT_W` | `localparam int` | `$clog2(NUM_PORTS)` (`2`) | Bit width required to encode a destination port index |
| `DEST_LSB` | `localparam int` | `DATA_WIDTH - 1 - DEST_PORT_W` (`30`) | LSB index of the `dest` field within each word |

#### Port Interface

| Port Name | Direction | Width | Description |
|---|---|---|---|
| `clk` | `input` | `1` | System clock (rising-edge triggered) |
| `rst` | `input` | `1` | Asynchronous active-high reset |
| `in_data_i` | `input` | `NUM_PORTS * DATA_WIDTH` (`132`) | Flattened input words `{in3, in2, in1, in0}` |
| `in_valid_i` | `input` | `NUM_PORTS` (`4`) | Per-input valid flags |
| `out_ready_i` | `input` | `NUM_PORTS` (`4`) | Per-output downstream ready flags |
| `in_ready_o` | `output` | `NUM_PORTS` (`4`) | Per-input upstream ready flags (`!fifo_full`) |
| `out_data_o` | `output` | `NUM_PORTS * DATA_WIDTH` (`132`) | Flattened output words `{out3, out2, out1, out0}` |
| `out_valid_o` | `output` | `NUM_PORTS` (`4`) | Per-output valid flags |

#### Internal Implementation Details
- **Parameterized Generation:** Uses two `generate for (genvar i = 0; i < NUM_PORTS; i = i + 1)` loops to instantiate `NUM_PORTS` copies of `sync_fifo` (overriding `.WIDTH(DATA_WIDTH)` and `.DEPTH(FIFO_DEPTH)`) and `NUM_PORTS` copies of `rr_arbiter` (overriding `.NUM_OF_FIFO(NUM_PORTS)`).
- **Destination Decode Logic:**
  ```systemverilog
  always @(*) begin
      req = '0;
      for (int i = 0; i < NUM_PORTS; i = i + 1) begin
          for (int j = 0; j < NUM_PORTS; j = j + 1) begin
              req[i * NUM_PORTS + j] = fifo_valid_o[j] &&
                  (fifo_data_o[j * DATA_WIDTH + DEST_LSB +: DEST_PORT_W] == DEST_PORT_W'(i));
          end
      end
  end
  ```
  Here `i` iterates over output ports (`0..3`) and `j` iterates over input FIFOs (`0..3`). The explicit width cast `DEST_PORT_W'(i)` narrows the 32-bit loop integer `i` to 2 bits to match the extracted destination slice cleanly under `verilator --lint-only -Wall`.
- **Intentional Unconnected FIFO Flags:** `full_o` and `empty_o` on `u_fifo` are explicitly left unconnected because `ready_o` (`!full_o`) and `valid_o` (`!empty_o`) already convey the identical state. Scoped `/* verilator lint_off PINCONNECTEMPTY */` / `lint_on` directives document this explicitly without globally suppressing the lint check.

---

### 5.2 `rtl/sync_fifo.sv`

Parameterized synchronous **First-Word Fall-Through (FWFT)** circular FIFO with a `valid`/`ready` interface and full support for simultaneous read and write on the same clock cycle.

#### Parameters & Localparams

| Name | Kind | Default / Formula | Description |
|---|---|---|---|
| `WIDTH` | `parameter int` | `32` (overridden to `33` in `top`) | Word width in bits |
| `DEPTH` | `parameter int` | `8` | Number of storable words (must be $\ge 2$) |
| `ADDR_W` | `localparam int` | `$clog2(DEPTH)` (`3`) | Address bit width for `wr_ptr` and `rd_ptr` |
| `COUNT_W` | `localparam int` | `$clog2(DEPTH + 1)` (`4`) | Occupancy counter width (represents `0` through `DEPTH` inclusive) |

#### Port Interface

| Port Name | Direction | Width | Description |
|---|---|---|---|
| `clk` | `input` | `1` | System clock |
| `rst` | `input` | `1` | Asynchronous active-high reset |
| `valid_i` | `input` | `1` | Write request valid |
| `data_i` | `input` | `WIDTH` | Incoming word to enqueue |
| `ready_i` | `input` | `1` | Downstream read ready (pop enable when `valid_o == 1`) |
| `ready_o` | `output` | `1` | Write ready (`!full_o`) |
| `data_o` | `output` | `WIDTH` | Head word (FWFT: `mem[rd_ptr]`) |
| `valid_o` | `output` | `1` | Read valid (`!empty_o`) |
| `full_o` | `output` | `1` | High when `count == DEPTH` |
| `empty_o` | `output` | `1` | High when `count == 0` |

#### Microarchitectural Mechanics
- **100% Slot Utilization & Non-Power-of-Two Support:** Instead of sacrificing one slot or relying on MSB wrap-bit comparison (which requires `DEPTH` to be a power of 2), occupancy is tracked explicitly via `count` (`0..DEPTH`), and both pointers wrap explicitly against `DEPTH - 1`:
  ```systemverilog
  wr_ptr <= (ADDR_W'(DEPTH - 1) == wr_ptr) ? '0 : (wr_ptr + ADDR_W'(1));
  rd_ptr <= (ADDR_W'(DEPTH - 1) == rd_ptr) ? '0 : (rd_ptr + ADDR_W'(1));
  ```
  This allows arbitrary depths (e.g., `DEPTH = 5, 8, 16`) with zero wasted storage slots.
- **First-Word Fall-Through (FWFT):** `assign data_o = mem[rd_ptr];` drives the head word continuously. This eliminates an extra read-latency cycle and lets `packet_switch_top` inspect `dest` before committing a pop.
- **Simultaneous Read/Write Occupancy Update:**
  ```systemverilog
  case ({do_wr, do_rd})
      2'b10:   count <= count + COUNT_W'(1); // Write only
      2'b01:   count <= count - COUNT_W'(1); // Read only
      default: ;                             // Both (2'b11) or neither (2'b00): hold count
  endcase
  ```
- **Guard Against Overflow & Underflow:** `do_wr = valid_i && ready_o` and `do_rd = valid_o && ready_i` guarantee that writes are ignored when full and reads are ignored when empty.

---

### 5.3 `rtl/rr_arbiter.sv`

Single-output-port **Round-Robin Arbiter** with a combinational one-hot grant output and a registered circular priority pointer.

#### Parameters & Localparams

| Name | Kind | Default / Formula | Description |
|---|---|---|---|
| `NUM_OF_FIFO` | `parameter int` | `4` | Number of competing input channels |
| `PTR_WIDTH` | `localparam int` | `(NUM_OF_FIFO > 1) ? $clog2(NUM_OF_FIFO) : 1` (`2`) | Bit width of priority pointer `ptr` |

#### Port Interface

| Port Name | Direction | Width | Description |
|---|---|---|---|
| `clk` | `input` | `1` | System clock |
| `rst` | `input` | `1` | Asynchronous active-high reset (`ptr <= '0`) |
| `req_i` | `input` | `NUM_OF_FIFO` (`4`) | Active request bitmask from input FIFOs (`req_i[k]` = FIFO `k`) |
| `grant_o` | `output` | `NUM_OF_FIFO` (`4`) | One-hot (or zero) combinational grant bitmask |

#### Priority Scan Algorithm
On every evaluation of `always_comb`:
1. Initialize `grant_o = '0`, `next_ptr = ptr`, and scan index `p = ptr`.
2. Iterate `NUM_OF_FIFO` times around the ring `p -> (p + 1) mod NUM_OF_FIFO`.
3. The first index `p` where `req_i[p] == 1'b1` (and no earlier index has been granted, `grant_o == '0`) receives `grant_o[p] = 1'b1`, and `next_ptr` is set to `(p + 1) mod NUM_OF_FIFO` so the granted channel drops to lowest priority on the next clock cycle.
4. If `req_i == '0`, `grant_o` remains `'0` and `next_ptr` holds `ptr`.
5. On `posedge clk`, `always_ff` updates `ptr <= next_ptr`.

#### Example Priority Progression (`NUM_OF_FIFO = 4`)

| Cycle | Current `ptr` | `req_i[3:0]` (MSB→LSB: F3..F0) | Scan Order | `grant_o[3:0]` | Winner | `next_ptr` |
|---|---|---|---|---|---|---|
| 0 | `0` | `4'b1111` (all request) | `0, 1, 2, 3` | `4'b0001` | FIFO 0 | `1` |
| 1 | `1` | `4'b1111` (all request) | `1, 2, 3, 0` | `4'b0010` | FIFO 1 | `2` |
| 2 | `2` | `4'b1001` (F0, F3 request) | `2, 3, 0, 1` | `4'b1000` | FIFO 3 | `0` |
| 3 | `0` | `4'b0000` (no requests) | `0, 1, 2, 3` | `4'b0000` | None | `0` (held) |
| 4 | `0` | `4'b0110` (F1, F2 request) | `0, 1, 2, 3` | `4'b0010` | FIFO 1 | `2` |

#### Why `grant_o` Must Be Combinational (Stale-Grant Misrouting Prevention)
In an FWFT-buffered switch where `crossbar` directly wires `fifo_data_o` to `out_data_o`, registering `grant_o` inside `rr_arbiter` introduces a critical 1-cycle misrouting hazard:
- Suppose `FIFO 0` holds word `A` (`dest = Out 0`) followed by word `B` (`dest = Out 1`).
- If `grant_o` is registered, `u_arbiter[0]` latches `grant_o[0] = 1` at edge $T$. At edge $T+1$, word `A` is popped from `FIFO 0` — **simultaneously**, `u_arbiter[0]` still samples `req_i[0] == 1` (from word `A` just before the clock edge) and latches `grant_o[0] = 1` again for cycle $T+2$.
- During cycle $T+2$, `FIFO 0` now exposes word `B` (`dest = Out 1`) on `fifo_data_o`, while the stale `grant_o[0] = 1` routes word `B` straight out of **`Out 0`**.
- Making `grant_o` combinational eliminates this hazard completely: as soon as `FIFO 0` advances `rd_ptr` at edge $T+1$, `fifo_data_o` updates to word `B`, `req` updates immediately to request `Out 1`, and `u_arbiter[0]` immediately deasserts `grant_o[0]`.

---

### 5.4 `rtl/crossbar.sv`

Purely combinational `N × N` bidirectional switching fabric implemented as a parameterized multiplexer array.

#### Parameters

| Name | Kind | Default | Description |
|---|---|---|---|
| `NUM_PORTS` | `parameter int` | `4` | Number of input FIFOs and output ports |
| `DATA_WIDTH` | `parameter int` | `33` (overridden by `top`) | Word width in bits |

#### Port Interface

| Port Name | Direction | Width | Description |
|---|---|---|---|
| `in_data_i` | `input` | `NUM_PORTS * DATA_WIDTH` (`132`) | Flattened head words from input FIFOs `{fifo3, fifo2, fifo1, fifo0}` |
| `in_valid_i` | `input` | `NUM_PORTS` (`4`) | `valid_o` flags from input FIFOs |
| `out_ready_i` | `input` | `NUM_PORTS` (`4`) | External `ready` flags from output ports |
| `grant_i` | `input` | `NUM_PORTS * NUM_PORTS` (`16`) | Flattened grant matrix `{arb3, arb2, arb1, arb0}` |
| `out_data_o` | `output` | `NUM_PORTS * DATA_WIDTH` (`132`) | Flattened switch output words `{out3, out2, out1, out0}` |
| `out_valid_o` | `output` | `NUM_PORTS` (`4`) | Switch output valid flags |
| `in_ready_o` | `output` | `NUM_PORTS` (`4`) | Backpressure `ready` flags routed back to input FIFOs |

#### Microarchitectural Mechanics
```systemverilog
always @(*) begin
    out_data_o  = '0;
    out_valid_o = '0;
    in_ready_o  = '0;

    for (int i = 0; i < NUM_PORTS; i = i + 1) begin
        for (int j = 0; j < NUM_PORTS; j = j + 1) begin
            if (grant_i[j * NUM_PORTS + i]) begin
                out_data_o[j * DATA_WIDTH +: DATA_WIDTH] = in_data_i[i * DATA_WIDTH +: DATA_WIDTH];
                out_valid_o[j] = in_valid_i[i];
                in_ready_o[i]  = out_ready_i[j];
            end
        end
    end
end
```
- **Zero-Latch Guarantee:** All three outputs (`out_data_o`, `out_valid_o`, `in_ready_o`) are assigned `'0` unconditionally at the top of `always @(*)`. Any output port with no grant outputs `data = 0, valid = 0`; any input FIFO with no grant receives `ready = 0` and retains its head word.
- **Indexed Part-Select (`+:`):** Standard range selection `[msb:lsb]` requires compile-time constants on both bounds. Using `[start +: width]` permits a loop-variable start index (`i * DATA_WIDTH` or `j * DATA_WIDTH`) with a constant compile-time slice width (`DATA_WIDTH`), synthesizing directly into clean 4:1 multiplexers per output bit.
- **Bidirectional Routing:** Forward signals (`data`, `valid`) flow from index `i` (FIFO) to index `j` (output port); reverse flow control (`ready`) flows from index `j` (output port) back to index `i` (FIFO).
- **Precondition on `grant_i`:** Relies on the row and column mutual-exclusion invariants established in [Section 3.3](#33-flattened-request--grant-matrix-mapping-16-bit) so that no two iterations write conflicting values to the same `out_data_o[j]` or `in_ready_o[i]`.

---

## 6. Cycle-by-Cycle Operational Trace

Consider a 4-cycle sequence starting immediately after reset (`rst = 0`, all FIFOs empty, all arbiter pointers `ptr = 0`), with `out_ready_i = 4'b1011` (meaning **`Out 2` is stalled** with `ready = 0`, while `Out 0`, `Out 1`, and `Out 3` are ready):

- **Cycle 0 (Ingress):**
  - `In 0` writes word `W0` (`dest = 0`)
  - `In 1` writes word `W1` (`dest = 0`) — *contends with `W0` for `Out 0`*
  - `In 2` writes word `W2` (`dest = 2`) — *targets stalled `Out 2`*
  - `In 3` writes word `W3` (`dest = 3`) — *uncontested*
  - All 4 FIFOs have `count = 0 < 8`, so `in_ready_o = 4'b1111`. All 4 words are stored at rising edge `T1`.

| Signal / State | Cycle 1 (after Edge `T1`) | Cycle 2 (after Edge `T2`) | Cycle 3 (after Edge `T3`, assume `out_ready_i` becomes `4'b1111`) |
|---|---|---|---|
| **FIFO Heads** | F0=`W0(d0)`, F1=`W1(d0)`, F2=`W2(d2)`, F3=`W3(d3)` | F0=`empty`, F1=`W1(d0)`, F2=`W2(d2)`, F3=`empty` | F0=`empty`, F1=`empty`, F2=`W2(d2)`, F3=`empty` |
| **`fifo_valid_o[3:0]`** | `4'b1111` | `4'b0110` | `4'b0100` |
| **`req[3:0]` (for Out 0)** | `4'b0011` (F0, F1) | `4'b0010` (F1) | `4'b0000` |
| **`req[7:4]` (for Out 1)** | `4'b0000` | `4'b0000` | `4'b0000` |
| **`req[11:8]` (for Out 2)** | `4'b0100` (F2) | `4'b0100` (F2) | `4'b0100` (F2) |
| **`req[15:12]` (for Out 3)** | `4'b1000` (F3) | `4'b0000` | `4'b0000` |
| **Arbiter `ptr` `[3:0]`** | `arb0=0, arb1=0, arb2=0, arb3=0` | `arb0=1, arb1=0, arb2=3, arb3=0` | `arb0=2, arb1=0, arb2=3, arb3=0` |
| **`grant[3:0]` (Out 0)** | `4'b0001` (F0 wins) | `4'b0010` (F1 wins) | `4'b0000` |
| **`grant[11:8]` (Out 2)** | `4'b0100` (F2 wins) | `4'b0100` (F2 wins) | `4'b0100` (F2 wins) |
| **`grant[15:12]` (Out 3)** | `4'b1000` (F3 wins) | `4'b0000` | `4'b0000` |
| **`out_valid_o[3:0]`** | `4'b1101` (Out 0=`W0`, Out 2=`W2`, Out 3=`W3`) | `4'b0101` (Out 0=`W1`, Out 2=`W2`) | `4'b0100` (Out 2=`W2`) |
| **`out_ready_i[3:0]`** | `4'b1011` (`Out 2` stalled) | `4'b1011` (`Out 2` stalled) | `4'b1111` (all ready) |
| **`fifo_ready_i[3:0]`** | `4'b1001` (F0 & F3 pop; F1 & F2 hold) | `4'b0010` (F1 pops; F2 holds) | `4'b0100` (F2 pops) |
| **Words Transferred** | `W0` → Out 0, `W3` → Out 3 | `W1` → Out 0 | `W2` → Out 2 |

At rising edge `T4`, all four FIFOs are empty and every word has reached its target output port with zero loss and exact ordering.

---

## 7. Repository Structure

```text
sv-packet-switch-dv/
├── rtl/
│   ├── sync_fifo.sv            # Parameterized synchronous FWFT FIFO (valid/ready)
│   ├── rr_arbiter.sv           # Per-output round-robin arbiter (comb grant, reg ptr)
│   ├── crossbar.sv             # Purely combinational bidirectional NxN crossbar
│   └── packet_switch_top.sv    # Top-level 4x4 input-queued packet switch integration
├── tb/                         # [Planned - Stage 3] cocotb + Verilator verification suite
└── README.md                   # Project architecture & RTL specification
```

---

## 8. Static Analysis & Verilator Linting

All four RTL source files are validated using **Verilator** with strict warning checks enabled (`-Wall`):

```bash
verilator --lint-only -Wall --top-module packet_switch_top \
    rtl/sync_fifo.sv \
    rtl/rr_arbiter.sv \
    rtl/crossbar.sv \
    rtl/packet_switch_top.sv
```

### Static Checks Enforced Across the Codebase
- **Zero inferred latches:** All combinational blocks (`always_comb` / `always @(*)`) assign unconditional defaults (`'0`) prior to conditional branches and loops.
- **Explicit bit-width alignment:** Arithmetic and comparison expressions use explicit SystemVerilog static casts (`ADDR_W'(1)`, `COUNT_W'(DEPTH)`, `DEST_PORT_W'(i)`, `PTR_WIDTH'(NUM_OF_FIFO - 1)`) to eliminate `WIDTHEXPAND` and `WIDTHTRUNC` warnings.
- **Zero undriven or unused nets:** Every internal bus (`fifo_data_o`, `fifo_valid_o`, `fifo_ready_i`, `req`, `grant`) is fully connected end-to-end.
- **Scoped lint waiver:** Only `PINCONNECTEMPTY` on `.full_o()` and `.empty_o()` in `packet_switch_top.sv` is locally waived, preserving strict checking everywhere else.
- **Uniform timescale:** All modules declare `` `timescale 1ns / 1ps `` to prevent `TIMESCALEMOD` warnings.

---

## 9. Known Stage 1 Limitations & Engineering Roadmap

### Known Limitations in Current Stage 1 RTL
1. **Single-Word Arbitration (No Multi-Word Packet Locking):**
   - `rr_arbiter` re-evaluates grants every clock cycle without checking the `last` bit (`[32]`). If two inputs simultaneously transmit multi-word packets to the same output port, words from both packets will interleave on that output. Stage 1 therefore assumes 1-word packets (`last = 1'b1`).
2. **Arbiter Pointer Advancement During Output Stalls:**
   - In `rr_arbiter.sv`, `ptr` updates to `next_ptr` on every clock cycle where `req_i != '0`, even if the target output port has `out_ready_i[j] == 0` and no word was actually transferred. Under heavy backpressure, this can rotate priority away from a stalled winner before its word leaves the FIFO.
3. **Head-of-Line (HoL) Blocking:**
   - Inherent to the single-FIFO-per-input IQ architecture; a blocked head word stalls subsequent words in the same FIFO regardless of their destination ports.
4. **Minimum FIFO Depth Constraint (`DEPTH >= 2`):**
   - `sync_fifo.sv` computes `ADDR_W = $clog2(DEPTH)`. For `DEPTH = 1`, `$clog2(1)` evaluates to `0`, requiring a `(DEPTH > 1) ? $clog2(DEPTH) : 1` guard if single-entry FIFOs are needed.

### Engineering Roadmap

- **Stage 1 — Base 4×4 SystemVerilog RTL *(Completed)***
  - Parameterized FWFT `sync_fifo`, combinational-grant `rr_arbiter`, combinational `crossbar`, and `packet_switch_top` passing `verilator --lint-only -Wall`.
- **Stage 2 — Multi-Word Packet Support & Stall-Safe Arbitration *(Next RTL Iteration)***
  - Add `en_i` input to `rr_arbiter.sv` wired to `out_valid_o[j] && out_ready_i[j]` so `ptr` advances **only** upon completed handshakes.
  - Add per-output **grant-locking registers** (`locked[j]`, `locked_grant[j]`) inside `packet_switch_top.sv` (or an extended arbiter) that hold a granted input FIFO across consecutive cycles until `out_valid_o[j] && out_ready_i[j] && out_last[j]` is observed—preventing packet interleaving even if the granted FIFO temporarily empties mid-packet.
- **Stage 3 — Automated Verification Environment (`cocotb` + Verilator)**
  - Directed tests: uncontested routing, 4-to-1 round-robin fairness, full-FIFO backpressure, reset recovery, and mid-packet stalls.
  - Constrained-random stress testing with per-`(src, dest)` `deque` reference scoreboard checking ordering, data integrity, and zero packet drop/duplication.
  - Waveform inspection (`dump.fst` in GTKWave) and Verilator line/toggle/branch code coverage analysis (`verilator_coverage`).
- **Stage 4 — Synthesis & Architectural Exploration**
  - Open-source RTL synthesis check (Yosys) to verify gate-level netlist, LUT/FF utilization, and critical combinational path (`fifo -> decode -> arbiter -> crossbar -> fifo`).

---

## 10. Author

**Or Yanko**
B.Sc. Electrical and Computer Engineering, Ben-Gurion University of the Negev

- **GitHub:** [github.com/or-yanko](https://github.com/or-yanko)
- **LinkedIn:** [linkedin.com/in/oryanko](https://www.linkedin.com/in/oryanko)

---

## 11. תיעוד טכני בעברית (Hebrew Technical Documentation)

<div dir="rtl">

### סקירה כללית של הפרויקט
פרויקט זה מממש **מתג חבילות (Packet Switch) בגודל 4×4 בארכיטקטורת Input-Queued** בשפת **SystemVerilog**, בתחום שעון סינכרוני יחיד (`clk`) ועם איפוס א-סינכרוני פעיל-גבוה (`rst`).
התיעוד הנוכחי מתמקד ב-**שלב 1 של מימוש ה-RTL**: ארבעה מודולים סינתזביליים ופרמטריים שמעבירים מילות מידע ברוחב 33 ביט בין 4 כניסות ל-4 יציאות באמצעות פרוטוקול `valid`/`ready` מלא ומנגנון Backpressure שמונע איבוד מידע.

---

### ארכיטקטורת המערכת וארבעת מודולי ה-RTL

המתג מופרד בצורה ברורה לשני מסלולים — **מסלול נתונים (Data Path)** ו-**מסלול בקרה (Control Path)** — ומורכב מארבעה קבצים בתיקיית `rtl/`:

1. **`rtl/sync_fifo.sv` — תור כניסה סינכרוני במצב FWFT:**
   - לכל אחת מארבע הכניסות של המתג מוקצה `sync_fifo` ייעודי (`DEPTH = 8`, רוחב פרמטרי `WIDTH` שנדרס ל-`33` ביט מתוך ה-`top`).
   - המודול עובד במצב **First-Word Fall-Through (FWFT)**: המילה הראשונה בתור מוצגת מיד על `data_o` (`assign data_o = mem[rd_ptr]`) כל עוד התור אינו ריק (`valid_o = !empty_o`). כך ניתן לקרוא את יעד המילה לפני ביצוע הקריאה עצמה, ולהשיג השהיה מינימלית של מחזור שעון אחד בלבד מקצה לקצה.
   - ניהול התפוסה מבוסס על מונה `count` מפורש ועל חזרה מפורשת ל-`0` ב-`DEPTH - 1`, כך שכל תאי הזיכרון מנוצלים (100% ניצולת גם עבור עומק שאינו חזקה של 2), ומתאפשרת קריאה וכתיבה סימולטנית באותו מחזור שעון.

2. **`rtl/rr_arbiter.sv` — בורר Round-Robin לכל יציאה:**
   - קיימים 4 מופעים עצמאיים של המודול — אחד לכל פורט יציאה (`Out 0..3`).
   - כל בורר מקבל וקטור בקשות בן 4 ביטים (`req_i`), סורק במעגל החל ממצביע העדיפות הרשום `ptr`, ומוציא וקטור אישור `grant_o` בפורמט **One-Hot** (ביט אחד דלוק לכל היותר).
   - **נקודה תכנונית קריטית — `grant_o` צירופי לעומת רשום:** היציאה `grant_o` מחושבת באופן צירופי (`always_comb`) ורק המצביע `ptr` מתעדכן ב-`always_ff`. בשילוב עם `sync_fifo` במצב FWFT, רישום של `grant_o` בשעון היה גורם ל"אישור ישן" (Stale Grant) של מחזור אחד לאחר הוצאת מילה, מה שהיה מנתב את המילה הבאה בתור ליציאה של המילה הקודמת. חישוב צירופי של `grant_o` מונע את התקלה הזו לחלוטין.

3. **`rtl/crossbar.sv` — מטריצת מיתוג צירופית דו-כיוונית (4×4):**
   - מודול צירופי טהור (`always @(*)`) ללא שעון וללא זיכרון פנימי.
   - לפני הלולאות כל היציאות מתאפסות ל-`'0` כדי למנוע יצירת Latches וכדי להבטיח שיציאה ללא אישור מוציאה `valid = 0` ו-FIFO ללא אישור מקבל `ready = 0`.
   - המודול מבצע חיתוך ביטים באמצעות **Indexed Part-Select (`+:`)** ומעביר אותות בשני כיוונים במקביל עבור כל זוג `(FIFO i, Out j)` שקיבל `grant_i[j * NUM_PORTS + i] == 1`:
     - **קדימה:** מעביר את `data` ואת `valid` מ-`FIFO i` אל `Out j`.
     - **אחורה (Backpressure):** מעביר את `out_ready_i[j]` מ-`Out j` חזרה אל `fifo_ready_i[i]` (כניסת `ready_i` של `FIFO i`).

4. **`rtl/packet_switch_top.sv` — מודול האינטגרציה הראשי:**
   - מייצר באמצעות בלוקי `generate for` (`genvar`) ארבעה מופעי `sync_fifo` וארבעה מופעי `rr_arbiter`, ומחבר אותם אל `crossbar`.
   - מממש בלוק **Destination Decode** צירופי שקורא את ביטי היעד `[31:30]` של המילה בראש כל FIFO (בתנאי ש-`fifo_valid_o == 1`) ובונה את מטריצת הבקשות השטוחה `req[15:0]`.

---

### מבנה המילה (33 ביט) ומיפוי האוטובוסים

* **פורמט המילה (`DATA_WIDTH = 33`):**
  * ביט `[32]` — **`last`**: שמור עבור תמיכה בחבילות מרובות מילים בשלב 2 (בשלב 1 עובר דרך המתג ללא שינוי).
  * ביטים `[31:30]` — **`dest`**: כתובת פורט היציאה המבוקש (`0..3`).
  * ביטים `[29:0]` — **`payload`**: 30 ביטים של מידע.
* **מיפוי אוטובוסים שטוחים:**
  * אוטובוסי המידע (`in_data_i`, `fifo_data_o`, `out_data_o`) הם ברוחב `132` ביט (`4 × 33`), כאשר פורט `p` נמצא בטווח `[p*33 +: 33]`.
  * אוטובוסי הבקרה (`req`, `grant`) הם ברוחב `16` ביט (`4 × 4`), מסודרים לפי פורט יציאה: הבלוק `[j*4 +: 4]` שייך ליציאה `j`, ובתוכו ביט `i` מתייחס ל-`FIFO i`.

---

### מניעת לולאות צירופיות (Combinational Loop Freedom)
אף על פי שפענוח היעד, יציאת ה-`grant_o` וה-`crossbar` כולם צירופיים, אין במערכת אף לולאה צירופית:
* כל מסלול קדימה מתחיל ברגיסטרים של ה-FIFO ושל `rr_arbiter.ptr` ומסתיים ביציאות `out_data_o` / `out_valid_o`.
* מסלול ה-`ready` ההפוך מתחיל בכניסה החיצונית `out_ready_i`, עובר דרך ה-`crossbar`, ונכנס רק אל לוגיקת המצב הבא (כניסות ה-D של הפליפ-פלופים `rd_ptr` ו-`count`) ב-`sync_fifo` — מבלי להשפיע צירופית על `fifo_valid_o`, `fifo_data_o` או `in_ready_o`.

---

### בדיקת Lint סטטית ב-Verilator
כל קבצי ה-RTL נבדקים באמצעות Verilator עם כלל האזהרות מופעלות (`-Wall`):

```bash
verilator --lint-only -Wall --top-module packet_switch_top \
    rtl/sync_fifo.sv rtl/rr_arbiter.sv rtl/crossbar.sv rtl/packet_switch_top.sv
```

---

### מגבלות ידועות של שלב 1 והשלבים הבאים בפרויקט
1. **שלב 2 (שדרוג RTL לחבילות מרובות מילים):**
   - הוספת כניסת `en_i` ל-`rr_arbiter.sv` (מחוברת ל-`out_valid_o[j] && out_ready_i[j]`) כדי ש-`ptr` יתקדם רק בעת השלמת העברה בפועל ולא כשהיציאה ב-stall.
   - הוספת מנגנון **נעילת `grant` לפי ביט `last` (`[32]`)** כדי שחבילות מרובות מילים ממקורות שונים לא יתערבבו באותה יציאה.
2. **שלב 3 (סביבת אימות — Design Verification):**
   - בניית סביבת בדיקות ב-**`cocotb` + Verilator** הכוללת תרחישי בדיקה מכוונים (התנגשויות Round-Robin, מילוי FIFO ו-Backpressure), בדיקות אקראיות מול `scoreboard` מבוסס `deque` לכל זוג `(src, dest)`, בדיקת גלים ב-**GTKWave** (`dump.fst`) ומדידת כיסוי קוד (`verilator_coverage`).
3. **מגבלה ארכיטקטונית מובנית:**
   - ארכיטקטורת Input-Queued עם תור בודד לכל כניסה חשופה לחסימת ראש תור (**Head-of-Line Blocking**), כפשרה מודעת לשמירה על תחום שעון יחיד וזיכרונות פשוטים ללא הכפלת תדר.

</div>