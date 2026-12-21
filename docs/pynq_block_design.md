# PYNQ-Z2 Block Design — Vivado

Board: PYNQ-Z2, XC7Z020CLG400-1, Vivado 2023.x+ (use your lab version)

## Block Design
1. Add `ZYNQ7 Processing System`
   - PS-PL Configuration → Clock Configuration → FCLK_CLK0 = 100 MHz
   - Enable `M_AXI_GP0` (for AXI-Lite control)
   - Enable `S_AXI_HP0` only if you use DMA (optional for MMIO demo)
2. Add `mlp_top_pynq` (Add Module, select `rtl/mlp_top_pynq.v` + `mlp_core.v` + `pe_q88.v` + `dds_tone.v`)
   - Connect `aclk` to `FCLK_CLK0`, `aresetn` to `peripheral_aresetn`
   - Connect AXI-Lite slave to `M_AXI_GP0` via AXI Interconnect
   - Address Editor: set `mlp_top_pynq_0` base to `0x43C00000` (or note the address it assigns — update `BASE` in `scripts/pynq_driver.py`)
   - AXI4-Stream ports: leave unconnected for MMIO demo, or connect to AxiDMA for DMA mode
3. Add `Processor System Reset` if not auto-added
4. Validate, Generate Bitstream, Export Hardware (.xsa), then in PYNQ:
   - Copy `.bit` + `.hwh` to board, `Overlay('mlp.bit')`

## PYNQ Python (MMIO demo)
```python
from pynq import Overlay, MMIO
ol = Overlay('mlp.bit')
mmio = MMIO(0x43C00000, 0x1000)  # check Address Editor!
# write 63 Q8.8, start, poll done, read class — see scripts/pynq_driver.py
```

## What still needs work
- DDS audio: `dds_tone.v` is a triangle approx for now — swap in a sine LUT / CORDIC for a clean tone, and wire `audio_sample` to your audio Pmod / PWM.
- DMA mode: `m_axis_tready` is tied to 1 in the core for MMIO simplicity — for AxiDMA, connect it properly.
- Synthesis: run Vivado synthesis at 100 MHz, check LUT/BRAM/DSP vs your 3782 LUTs reference and 6 KB BRAM target.
- Weights: regenerate `.mem` files from your CURRENT model.pkl with `scripts/gen_mem.py` — the `tb/*.mem` files now are from the outdated model, test-only.
