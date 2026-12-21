Test the other letters in Vivado:
- a: golden_a.mem, exp=0, csv row 0
- b: golden_b.mem, exp=1, csv row 300
- c: golden_c.mem, exp=2, csv row 600
- g: golden_g.mem, exp=3, csv row 1501
- l: golden_l.mem, exp=4, csv row 901
- y: golden_y.mem, exp=5, csv row 1201

Expected logits (from Icarus, Q8.8):
a 1702, b 1229, c 1387, g 2062, l 1763, y 1946

How to test one in Vivado:
1. Copy golden_X.mem to golden_in.mem in tb/ AND in the Vivado sim xsim dir
   (vivado_proj/asl_fpga_rtl.sim/sim_1/behav/xsim/golden_in.mem)
2. In Tcl Console:
   close_sim -force
   set_property -name {xsim.simulate.xsim.more_options} -value {-testplusarg exp=N} -objects [get_filesets sim_1]
   launch_simulation
   run 3us
   (N = exp for that letter)
3. Look for TB: PASS
