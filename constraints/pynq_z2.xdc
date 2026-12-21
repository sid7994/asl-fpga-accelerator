# pynq_z2.xdc — PYNQ-Z2 constraints (XC7Z020CLG400-1)
# PYNQ-Z2: Zynq-7000, 512MB DDR3, 125 MHz PL clock from PS in typical PYNQ designs
# Our core targets 100 MHz — use PS FCLK_CLK0 at 100 MHz, or the 125 MHz onboard clock divided.
# Add your actual PS clock in Vivado Block Design (ZYNQ7 Processing System, FCLK_CLK0 = 100 MHz).
# No board pins are used by mlp_top yet (AXI-Stream only, PS-PL via DMA).
# When you add LEDs / audio out for the demo, uncomment and map them:
#   set_property PACKAGE_PIN R14 [get_ports {led[0]}]  ;# LD0, etc. per PYNQ-Z2 master XDC
#   set_property IOSTANDARD LVCMOS33 [get_ports {led[0]}]

# Clock constraint for the PL inference clock (aclk, 100 MHz)
create_clock -period 10.000 -name aclk [get_ports aclk]

# Keep this file as a starting point — add PYNQ-Z2 pin assignments only when you add top-level IO.
