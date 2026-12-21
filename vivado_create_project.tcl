# vivado_create_project.tcl — Vivado 2022.2, PYNQ-Z2
# Run in Vivado Tcl Console (bottom of your screenshot):
#   cd C:/path/to/asl_fpga_rtl
#   source vivado_create_project.tcl
#
# This creates the project, adds RTL + testbench, sets tops,
# copies .mem files so $readmemh finds them, and runs the sim.
# Expected: TB: predicted class=0 logit=1702 ... TB: PASS

set proj_name "asl_fpga_rtl"
set part "xc7z020clg400-1"
set proj_dir "./vivado_proj"

# Clean old project if it exists
if {[file exists $proj_dir]} {
    puts "Removing old $proj_dir"
    file delete -force $proj_dir
}

create_project $proj_name $proj_dir -part $part -force
puts "Project created: $proj_name, part $part"

# Design sources — plain Verilog, no IP yet
add_files -norecurse [glob rtl/*.v]
# For synthesis use mlp_top_pynq as top later; for sim, mlp_top is the DUT
set_property top mlp_top [get_filesets sources_1]

# Simulation sources
add_files -fileset sim_1 -norecurse [glob tb/*.v]
set_property top mlp_tb [get_filesets sim_1]

# .mem files must be in the sim run dir for $readmemh("w1.mem", ...)
# Copy them into the project sim dir — Vivado will also copy them on launch,
# this makes it explicit.
file mkdir "$proj_dir/$proj_name.sim/sim_1/behav/xsim"
foreach mem [glob tb/*.mem] {
    file copy -force $mem "$proj_dir/$proj_name.sim/sim_1/behav/xsim/"
    puts "Copied $mem"
}

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts ""
puts "=== Files added ==="
puts "RTL: pe_q88.v, mlp_core.v, mlp_top.v, mlp_top_pynq.v, dds_tone.v"
puts "TB: mlp_tb.v  (sim top)"
puts "MEM: w1/b1/w2/b2/w3/b3 + golden_in.mem (sample 0, label a, exp 0)"
puts ""
puts "=== Running simulation ==="
puts "If the sim does not auto-start, use: launch_simulation"
puts "In the sim, set: +exp=0  (Simulation Settings -> xsim.simulate.xsim.more_options, add: -testplusarg exp=0)"
puts "Or just run: launch_simulation -simset sim_1"

# Launch sim — comment this out if you want to run it manually from the GUI
launch_simulation
run 10us

puts ""
puts "Check the Tcl Console / Transcript for:"
puts "  TB: predicted class=0 logit=1702 (Q8.8 = 6.648438) valid=0 done=1"
puts "  TB: PASS"
puts ""
puts "To test other classes, regenerate golden_in.mem with:"
puts "  python scripts/gen_mem.py --model <model.pkl> --csv <landmarks.csv> --out tb --sample <N>"
puts "then re-copy tb/*.mem to the xsim dir and re-run."
puts ""
puts "For synthesis (not sim): set top to mlp_top_pynq, add constraints/pynq_z2.xdc, Run Synthesis."
