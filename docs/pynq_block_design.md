# PYNQ-Z2 Block Design — Vivado

Board: PYNQ-Z2, XC7Z020CLG400-1. The implementation results quoted in
the README were produced with Vivado 2022.2.

Status: the AXI-Lite MMIO path is verified in simulation
(`tb/tb_pynq_axilite.v`, all 6 golden frames). The design has **not
yet been board-validated** — bitstream generation and on-board
testing are still to be done.

## Block Design
1. Add `ZYNQ7 Processing System`
   - PS-PL Configuration → Clock Configuration → FCLK_CLK0 = 100 MHz
   - Enable `M_AXI_GP0` (for AXI-Lite control)
   - Enable `S_AXI_HP0` only if DMA is used (optional for the MMIO demo)
2. Add `mlp_top_pynq` (Add Module, select `rtl/mlp_top_pynq.v` + `mlp_core.v` + `pe_q88.v` + `dds_tone.v`)
   - Connect `aclk` to `FCLK_CLK0`, `aresetn` to `peripheral_aresetn`
   - Connect the AXI-Lite slave to `M_AXI_GP0` via AXI Interconnect
   - Address Editor: set the `mlp_top_pynq_0` base to `0x43C00000` (or record the address it assigns and update `BASE` in `scripts/pynq_driver.py`)
   - AXI4-Stream ports: leave unconnected for the MMIO demo, or connect to AxiDMA for DMA mode (the MMIO and DMA paths are alternatives; do not drive both at once)
   - `led`, `audio_sample`, `audio_valid`: leave unconnected, or route to board IO with pin assignments from the PYNQ-Z2 master XDC
3. Add `Processor System Reset` if not auto-added
4. Validate, Generate Bitstream, Export Hardware (.xsa), then in PYNQ:
   - Copy `.bit` + `.hwh` to the board, `Overlay('mlp.bit')`

## PYNQ Python (MMIO demo)
```python
from pynq import Overlay, MMIO
ol = Overlay('mlp.bit')
mmio = MMIO(0x43C00000, 0x1000)  # must match the Address Editor
# write 63 Q8.8 inputs to 0x100..0x1F8, write 1 to 0x000 (START),
# poll 0x004 bit0 (DONE), read class at 0x008 — see scripts/pynq_driver.py
```

## Notes and open items
- DDS audio: `dds_tone.v` generates a sine tone (440 + class×110 Hz) from a quarter-wave LUT. To hear it, `audio_sample` still needs wiring to an audio Pmod / PWM output with board pin constraints; this has not been done or tested on hardware.
- DMA mode: `m_axis_tready` is honoured when the DMA path is in use, but the DMA path itself has not been exercised in simulation or on hardware — the verified path is AXI-Lite MMIO.
- Synthesis reference: the README figures (6,253 Slice LUTs, 16 DSPs, 0 Block RAM, WNS +1.099 ns at 100 MHz) are from the 30 Nov 2026 placed implementation of the standalone `mlp_top`. A `mlp_top_pynq` block-design build will differ (AXI-Lite wrapper, DDS, PS interface logic).
- Weights: the committed `tb/*.mem` files come from an earlier trained model and serve as simulation test fixtures. Regenerate them from the final model's `model.pkl` with `scripts/gen_mem.py` before a board build (see "Weights" in the README).
