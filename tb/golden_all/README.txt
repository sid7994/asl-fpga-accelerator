Golden input vectors, one 63-value Q8.8 frame per class:
- a: golden_a.mem, expected class 0, dataset row 0
- b: golden_b.mem, expected class 1, dataset row 300
- c: golden_c.mem, expected class 2, dataset row 600
- g: golden_g.mem, expected class 3, dataset row 1501
- l: golden_l.mem, expected class 4, dataset row 901
- y: golden_y.mem, expected class 5, dataset row 1201

Expected logits with the committed tb/*.mem weights (Q8.8):
a 1702, b 1229, c 1387, g 2062, l 1763, y 1946

tb/golden_all.mem holds the same six frames concatenated (a..y) and
is what tb/mlp_tb_all.v and tb/tb_pynq_axilite.v load. To run a
single frame with tb/mlp_tb.v instead, copy the chosen golden_X.mem
over tb/golden_in.mem (and into the Vivado xsim run directory when
simulating in Vivado) and pass +exp=<expected class>.
