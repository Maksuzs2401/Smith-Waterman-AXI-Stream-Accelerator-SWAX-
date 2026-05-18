# SMITH-WATERMAN HARDWARE ACCELERATOR FOR LOCAL SEQUENCE ALIGNMENT  

A 16×16 systolic array accelerator for local DNA sequence alignment, implementing the Smith-Waterman algorithm entirely in combinational + registered fabric on a Xilinx Artix UltraScale+. The design computes a full 16×16 scoring matrix with traceback pointers in **86 cycles end-to-end** (0.30 GCUPS sustained, 1.6 GCUPS peak), outputs the optimal alignment score and coordinates without software post-processing. 

> Built by adapting the systolic topology from my [2D Systolic Array TPU](https://github.com/Maksuzs2401/2D-Systolic-Array-TPU)

---

## Table of Contents
- [Performance & Implementation](#performance--implementation)
  - [Latency Breakdown](#latency-breakdown)
  - [Throughput (GCUPS)](#throughput-gcups)
  - [Resource Utilization](#resource-utilization)
  - [Timing Summary](#timing-summary)
- [Theory](#theory)
  - [Example](#example)
- [Architecture](#architecture)
  - [Design Decisions](#design-decisions)
  - [Module Breakdown](#module-breakdown)

## Performance & Implementation:
F_clk = 100 MHz
**Device:** Xilinx Artix UltraScale+ `xcau15p-ffvb676-2-e` 

### Latency Breakdown
| Phase | Cycles | Detail |
|---|---|---|
| Sequence Load | 1 | Both 16-base sequences via 64-bit parallel bus |
| Array Propagation | 31 | Anti-diagonal wavefront: cycles 0–30 |
| Pipeline Drain | 18 | N+2 cycles for wavefront to reach PE[15][15] |
| Max-Score Search | 20 | 3-stage pipelined binary tree (row mux → tree reduce → running max) |
| PISO Serialization | 16 | One 128-bit row per cycle |
| **Total End-to-End** | **~86** | **Per alignment** |

### Throughput (GCUPS)
| Metric | GCUPS | Derivation |
|---|---|---|
| **Sustained (end-to-end)** | **0.30** | 256 cells ÷ 86 cycles × 100 MHz |
| Active-phase average | 0.83 | 256 cells ÷ 31 active cycles × 100 MHz |
| Peak instantaneous | 1.6 | 16 cells/cycle (full anti-diagonal) × 100 MHz |  
> Future Improvements: Implement the double-buffering, wherein input sequences would overlap loading with computation, and pipelining the output stage to run concurrently with the next alignment's wavefront. 

### Resource Utilizaton
| Resource       | Used   | Available | Utilization |
|----------------|--------|-----------|-------------|
| CLB LUTs       | 15,154 | 77,760    | 19.49%      |
| CLB Registers  | 9,501  | 155,520   | 6.11%       |
| CARRY8         | 743    | 9,720     | 7.64%       |
| F7 Muxes       | 256    | 38,880    | 0.66%       |
| F8 Muxes       | 128    | 19,440    | 0.66%       |
| CLBs           | 2,897  | 9,720     | 29.80%      |
| Block RAM      | 0      | 144       | 0.00%       |
| DSPs           | 0      | 576       | 0.00%       |
| Bonded IOB     | 216    | 228       | 94.74%      |
| BUFGCE         | 3      | 84        | 3.57%       |

The wide-bus AXI interface trades pin count for load latency — both sequences are loaded in a single cycle through a 64-bit input bus rather than being serialized over multiple cycles. Hence, resulting in a 94.7% I/O. 


### Timing Summary
| Category | Metric | Value |
|----------|--------|-------|
| **Setup** | Worst Negative Slack (WNS) | 1.353 ns |
| | Total Negative Slack (TNS) | 0.000 ns |
| | Failing Endpoints | 0 / 19,802 |
| **Hold** | Worst Hold Slack (WHS) | 0.018 ns |
| | Total Hold Slack (THS) | 0.000 ns |
| | Failing Endpoints | 0 / 19,802 |
| **Pulse Width** | Worst Pulse Width Slack (WPWS) | 4.725 ns |
| | Total Pulse Width Negative Slack (TPWS) | 0.000 ns |
| | Failing Endpoints | 0 / 9,502 |

--- 

## Theory: 
Sequence alignment is a fundamental concept in bioinformatics used to identify regions of similarity that may indicate functional, 
structural, or evolutionary relationships between biological sequences (like DNA, RNA, or proteins). Unlike global alignment 
algorithms, the **Smith-Waterman algorithm** performs *local* sequence alignment. It is designed to find the most similar 
sub-regions between two strings, making it incredibly precise but computationally expensive.
The algorithm relies on dynamic programming. It builds a scoring matrix $H$ by comparing a query sequence $A$ of 
length $n$ and a reference sequence $B$ of length $m$.   
The score for each cell is calculated using the following recurrence relation: 
  
$$
H(i, j) = \max \begin{cases} 
H(i-1, j-1) + W(r_i, q_i) \\ 
H(i, j-1) - \text{gap} \\ 
H(i-1, j) - \text{gap} 
\end{cases}
$$  

Where:
* $W(a_i, b_j)$ is the substitution score (e.g., $+2$ for a match, $-1$ for a mismatch).
* The gap penalty $-1$.  

Because every cell $H(i,j)$ depends on its top, left, and diagonal neighbors, computing this in software takes $O(n \times m)$ time. 
This hardware accelerator maps this 2D dependency onto a physical **Systolic Array**, calculating entire anti-diagonals 
simultaneously and drastically reducing execution time.

# Example: 
Ref Sequence:   A C G T
Query Sequency: A C A T

## Data Loading:
<img width="466" height="334" alt="Untitled Diagram" src="https://github.com/user-attachments/assets/0cb187ec-8629-4003-a67b-a65b248f10ad" />

Highest Score Yeilding Cell: H(3,3) = 5  
Back tracing path:** (3,3) -> (2,2) -> (1,1) -> (0,0) -> STOP  **

```text
Ref:    A  C  G  T
        |  |  *  |
Query:  A  C  A  T
```

## Hardware Architecture: 
<img width="1121" height="542" alt="micro_arch_SWAX" src="https://github.com/user-attachments/assets/5c764090-4c39-46d8-b6d4-37e16c1971fe" />
> To learn more about the underlying hardware architecture, visit my [2D Systolic Array repository](https://github.com/Maksuzs2401/2D-Systolic-Array-TPU).  

### Design Decisions
 
| Decision | Choice | Rationale |
|---|---|---|
| Base encoding | 2-bit (`A=00, C=01, G=10, T=11`) | DNA has exactly 4 bases — 8-bit ASCII would waste 6 bits per PE × 256 PEs |
| Score width | 8-bit signed | Max possible score for 16-base alignment is +32 (all matches); 8 bits gives headroom to ±127 while keeping comparators and adders compact |
| Traceback pointers | 2-bit enum (`stop, diag, up, left`) | Stored per-PE and latched with the score matrix — enables full alignment reconstruction without re-computation |
| Max-score finder | 3-stage pipelined binary tree | Pipelining (row mux → tree reduce → running max) isolates the critical path into manageable stages |
| Drain counter | N+2 extra cycles after last input | The anti-diagonal wavefront needs additional cycles to propagate from PE[0][N-1] to PE[N-1][N-1] after the last input element is fed |
| No BRAM | All buffering in registers | Sequences are short (16 bases) — register-based storage avoids BRAM read latency and simplifies the control FSM |
| Wide-bus I/O | 64-bit in / 128-bit out | Trades pin count for latency — loads both 16-base sequences in 1 cycle instead of 16 |  

---

### Module Breakdown
 
#### 1. `comp_unit.sv` — Smith-Waterman PE
 
Replaces the MAC unit from the [GEMM array]([https://github.com/Maksuzs2401/2D-Systolic-Array-TPU](https://github.com/Maksuzs2401/2D-Systolic-Array-TPU/blob/main/srcs/mac_unit.sv)). Each PE computes:
 
```
sub_score  = (a == b) ? MATCH : MISMATCH
next_h     = max(h_diag + sub_score, h_top + gap, h_left + gap, 0)
```
 
- `a` passes horizontally (left → right), `b` passes vertically (top → bottom)
- `score_out` feeds right neighbor as `h_left` and bottom neighbor as `h_top`
- `h_diag_pass` carries the diagonal dependency downward
- 2-bit `ptr_out` records which path won (diag/up/left/stop)

#### 2. `array_PE.sv` — 16×16 Systolic Grid
- 256 `comp_unit` PEs via nested `generate`
- Three score channels: `H_left` (→), `H_top` (↓), `H_diag` (↓)
- All boundary edges initialized to zero (SW initial condition)

#### 3. `buffer_net.sv` — Sequence Buffer & Skew Network 
- Stores two **1D sequences** (not 2D matrices like GEMM version)
- Single-cycle parallel load via wide bus
- Staggered row activation: row `i` starts at cycle `i` → anti-diagonal wavefront
- Drain counter waits N+2 cycles for full propagation

#### 4. `output_stage.sv` — Pipelined Max-Score Finder 
- **Stage 1:** Row extraction mux (isolates mux from comparators)
- **Stage 2:** 4-level binary tree 16→8→4→2→1 (row-max + column index)
- **Stage 3:** Running max across all rows → `max_score`, `max_row`, `max_col`
- On completion: latches full score matrix + pointer matrix + score coordinates

#### 5. `array_PISO.sv` — Parallel-In Serial-Out 
- One 128-bit row/cycle over AXI, backpressure-safe
- `tlast` on Row 15 for DMA end-of-packet

#### 6. `axi_wrapp.sv` — AXI4-Stream Wrapper 
- **In:** `s_axis_tdata[63:0]` → bits [31:0] query, bits [63:32] reference
- **Out:** `m_axis_tdata[127:0]` → 16 scores × 8 bits/row
- **Score shortcut:** dedicated `max_score`/`max_row`/`max_col` ports — read optimal score without scanning the matrix

---
## Chip Floorplan
<p align ="center">
<img width="499" height="579" alt="image" src="https://github.com/user-attachments/assets/5495e008-efaa-439b-8d50-968b8decd9ba" />
</p>

