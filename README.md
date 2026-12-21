# ASL Recognition FPGA Accelerator — Fixed-Point Neural Network in Verilog

Final-year project: **Design and VLSI Implementation of a Fixed-Point Neural Network Accelerator for Real-Time American Sign Language Recognition.**

A hand-written Verilog accelerator that classifies ASL letters from a 63-dimension hand-landmark vector, designed for the PYNQ-Z2 (Zynq-7000 XC7Z020) programmable logic at 100 MHz.

## Team

- Jensen Chacko Saji
- **Siddharth P.S** — wrote and verified the RTL, produced the Vivado synthesis/implementation reports
- Ishan A.J
- Richard S Joseph

Guide: Dr Tushara H P, Model Engineering College, Thrikkakara.

## Architecture

- MLP **63 → 32 → 16 → 6**, classes **A / B / C / G / L / Y**
- **Q8.8 fixed-point** (16-bit) throughout; 2,624 MACs and 2,678 parameters per inference
- **16 processing elements**, folded/time-multiplexed, 3-stage pipelined MAC (input registers → DSP → product register → accumulate, 1 MAC/cycle throughput)
- ReLU on hidden layers, bias added in the store state, split 2-cycle argmax on the output layer
- **294 cycles per inference = 2.94 µs at 100 MHz**
- Input: 63 wrist-normalised landmark values in Q8.8; output: predicted class (0–5) + logit
- AXI4-Stream wrapper (`mlp_top`), plus a PYNQ-Z2 top (`mlp_top_pynq`) with AXI-Lite control/status and MMIO input path

## Verified results

- Accuracy: **98.4% float vs 97.9% Q8.8 RTL** (1,801-vector dataset) — quantisation costs ~0.5%
- Simulation: self-checking testbenches pass **all 6 classes** with bit-identical logits to the Python Q8.8 reference model
- Vivado 2022.2 implementation, `mlp_top` on XC7Z020, 100 MHz (30 Nov 2026 placed run):
  - Slice LUTs **6,253 / 53,200 (11.75%)** — weights live in LUT logic
  - Slice registers **3,110 (2.92%)**, DSPs **16 / 220 (7.27%)**, Block RAM **0**
  - Routed timing: **WNS +1.099 ns, WHS +0.084 ns, 0 failing endpoints**
  - Routed power estimate 0.172 W total (low confidence, no activity file)

## Status — honest scope

**Simulation + Vivado implementation verified. Not yet board-validated** — bitstream generation and on-board PYNQ testing are the next phase (the standalone `mlp_top` has no pin constraints; board integration goes through the block design in `docs/`).

## Repository layout

- `rtl/` — `pe_q88.v` (pipelined Q8.8 MAC PE), `mlp_core.v` (folded 16-PE core + FSM), `mlp_top.v` (AXI4-Stream wrapper), `mlp_top_pynq.v` (PYNQ-Z2 top), `dds_tone.v`
- `tb/` — testbenches (`mlp_tb.v`, `mlp_tb_all.v`) and Q8.8 weight/golden `.mem` files
- `constraints/` — PYNQ-Z2 clock constraint
- `scripts/` — `gen_mem.py` (trained model → Q8.8 `.mem`), `pynq_driver.py`
- `docs/` — PYNQ block-design steps
- `vivado_*.tcl` — project creation / synthesis scripts

## Run the simulation (Icarus Verilog)

```bash
cd tb
iverilog -o mlp_tb.vvp ../rtl/pe_q88.v ../rtl/mlp_core.v ../rtl/mlp_top.v mlp_tb.v
vvp mlp_tb.vvp +exp=0
# expected: predicted class=0 (a), PASS
```
