# vivado_synth_pynq_z2.tcl — Vivado 2026 / 2022.2, PYNQ-Z2, synthesis only
# Run in the Vivado Tcl Console (bottom of the Vivado window):
#   cd C:/Users/User/Downloads/asl_fpga_rtl/asl_fpga_rtl
#   source vivado_synth_pynq_z2.tcl
#
# Or from a Windows command prompt, batch mode (no GUI):
#   vivado -mode batch -source vivado_synth_pynq_z2.tcl
#   (run it from the asl_fpga_rtl folder, so the relative paths below resolve)
#
# What it does:
#   - Creates a SEPARATE project (vivado_synth_proj) so it does NOT touch
#     your sim project (vivado_proj)
#   - Top = mlp_top_pynq, part xc7z020clg400-1 (PYNQ-Z2)
#   - Adds constraints/pynq_z2.xdc — 100 MHz clock on aclk
#   - Runs synthesis, then writes reports to synth_reports/
#   - Synthesis only: no implementation, no bitstream, NO BOARD NEEDED
#
# What to look for when it finishes (also printed in the Tcl Console):
#   - WNS (worst negative slack) >= 0 ns  -> meets 100 MHz (10 ns period)
#   - LUTs  -> compare with the 3,782 LUT reference in updated.tex / README
#   - BRAM  -> compare with the 6 KB target (2,678 params x 16-bit = ~5.2 KB
#              of weights, plus biases; expect a handful of 36Kb BRAMs)
#   - DSPs  -> the 16 PEs use multipliers; expect ~16 DSP48E1 slices
#   - If synthesis reports an error about w1.mem / $readmemh not found,
#     the utilisation numbers are still meaningful (BRAM size is fixed
#     by the array dimensions), but the BRAM contents would be zero —
#     just paste the error here and the .mem handling will be fixed.
#     The script already copies tb/*.mem into the project and adds them
#     as project files to cover the usual Vivado search paths.
#
# Expected runtime: a few minutes on a laptop. Do NOT close Vivado
# while synth_1 is running — wait for "Synthesis finished" in the log.

set proj_name "asl_fpga_synth"
set part "xc7z020clg400-1"
set proj_dir "./vivado_synth_proj"
set report_dir "./synth_reports"

# Clean old synthesis project if it exists (sim project is untouched)
if {[file exists $proj_dir]} {
    puts "Removing old $proj_dir"
    file delete -force $proj_dir
}
file mkdir $report_dir

create_project $proj_name $proj_dir -part $part -force
puts "Project created: $proj_name, part $part"

# Design sources — plain Verilog
add_files -norecurse [glob rtl/*.v]
set_property top mlp_top_pynq [get_filesets sources_1]

# Constraints: 100 MHz clock on aclk (see constraints/pynq_z2.xdc)
add_files -fileset constrs_1 -norecurse [glob constraints/*.xdc]

# Weight files for $readmemh in mlp_core.v — copy + add to the project
# so Vivado synthesis can find them for BRAM initialisation.
foreach mem [glob tb/*.mem] {
    file copy -force $mem $proj_dir/
    puts "Copied $mem to $proj_dir/"
}
add_files -norecurse [glob tb/*.mem]

update_compile_order -fileset sources_1

puts ""
puts "=== Running synthesis (top: mlp_top_pynq, 100 MHz) ==="
puts "This takes a few minutes. Reports will go to $report_dir/"
puts ""

launch_runs synth_1 -jobs 4
wait_on_run synth_1

set synth_status [get_property STATUS [get_runs synth_1]]
puts "Synthesis run status: $synth_status"
if {$synth_status ne "synth_design Complete!"} {
    puts "ERROR: synthesis did not complete cleanly (status: $synth_status)."
    puts "Check the log, or paste the error from the Tcl Console here."
    return -code error "Synthesis failed: $synth_status"
}

open_run synth_1 -name synth_1

report_utilization -file "$report_dir/utilization.txt"
report_timing_summary -file "$report_dir/timing_summary.txt" -max_paths 10
report_timing -file "$report_dir/timing.txt" -max_paths 10
check_timing -file "$report_dir/check_timing.txt"
report_power -file "$report_dir/power.txt"

# Print the headline numbers in the console so you can see them at a glance
puts ""
puts "=== Synthesis finished — headline numbers ==="
puts "Full reports in $report_dir/ :"
puts "  utilization.txt  (LUTs / FFs / BRAM / DSPs)"
puts "  timing_summary.txt  (WNS — must be >= 0 ns for 100 MHz)"
puts "  timing.txt, check_timing.txt, power.txt"
puts ""
puts "Compare with updated.tex: 3,782 LUTs, 6 KB BRAM, 285 cycles, 42 mW."
puts "If WNS is negative, paste timing_summary.txt here and the timing"
puts "failure will be fixed (usually a long combinational path in the"
puts "PE / argmax — fixable by registering, not by changing the maths)."
puts ""
puts "Next, when you want it: implementation + bitstream still needs the"
puts "ZYNQ7 PS block design (docs/pynq_block_design.md) — that is the"
puts "Jan-Feb FPGA integration step, and it needs the board. Synthesis"
puts "does not."
