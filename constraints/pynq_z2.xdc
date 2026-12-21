# pynq_z2.xdc — PYNQ-Z2 constraints (XC7Z020CLG400-1)
# The core targets 100 MHz from the PS FCLK_CLK0 (configured in the
# Vivado Block Design, ZYNQ7 Processing System); in a block-design
# build the clock constraint comes from the PS configuration, and
# this file is for standalone synthesis of mlp_top / mlp_top_pynq.
# No board pins are constrained here: the standalone tops expose only
# AXI interfaces to the PS. If led / audio_sample are routed to board
# IO in a future build, add PACKAGE_PIN / IOSTANDARD assignments from
# the PYNQ-Z2 master XDC.

# Clock constraint for the PL inference clock (aclk, 100 MHz)
create_clock -period 10.000 -name aclk [get_ports aclk]
