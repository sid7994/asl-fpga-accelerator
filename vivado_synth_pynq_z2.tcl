# vivado_synth_pynq_z2.tcl — Vivado 2022.2, PYNQ-Z2, synthesis only
# Run from the repository root, either in the Vivado Tcl Console:
#   cd <path-to-repository>
#   source vivado_synth_pynq_z2.tcl
# or in batch mode:
#   vivado -mode batch -source vivado_synth_pynq_z2.tcl
#
# What it does:
#   - Creates a separate project (vivado_synth_proj), leaving the
#     simulation project (vivado_proj) untouched
#   - Top = mlp_top_pynq, part xc7z020clg400-1 (PYNQ-Z2)
#   - Adds constraints/pynq_z2.xdc — 100 MHz clock on aclk
#   - Runs synthesis, then writes reports to synth_reports/
#   - Synthesis only: no implementation, no bitstream, no board needed
#
# Reference figures (30 Nov 2026 placed implementation of the
# standalone mlp_top, Vivado 2022.2 — this mlp_top_pynq synthesis
# will differ because of the AXI-Lite wrapper and DDS):
#   - Slice LUTs 6,253 / 53,200 (11.75%), Slice registers 3,110
#   - DSPs 16 / 220, Block RAM 0 (weights map to LUT logic)
#   - Routed WNS +1.099 ns, WHS +0.084 ns at 100 MHz
#   - Routed power estimate 0.172 W total (low confidence)
# WNS >= 0 ns in timing_summary.txt means the 100 MHz target is met.
# The script copies tb/*.mem into the project and adds them as
# project files so the $readmemh weight initialisation resolves;
# check the synthesis log for $readmemh warnings before trusting
# the result, since unresolved .mem files would leave the weight
# arrays uninitialised.
#
# Expected runtime: a few minutes. Do not close Vivado while
# synth_1 is running.

set proj_name "asl_fpga_synth"
set part "xc7z020clg400-1"
set proj_dir "./vivado_synth_proj"
set report_dir "./synth_reports"

# Remove any previous synthesis project (sim project is untouched)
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
# so Vivado synthesis can find them for weight-array initialisation.
foreach mem [glob tb/*.mem] {
    file copy -force $mem $proj_dir/
    puts "Copied $mem to $proj_dir/"
}
add_files -norecurse [glob tb/*.mem]

update_compile_order -fileset sources_1

puts ""
puts "=== Running synthesis (top: mlp_top_pynq, 100 MHz) ==="
puts "Reports will be written to $report_dir/"
puts ""

launch_runs synth_1 -jobs 4
wait_on_run synth_1

set synth_status [get_property STATUS [get_runs synth_1]]
puts "Synthesis run status: $synth_status"
if {$synth_status ne "synth_design Complete!"} {
    puts "ERROR: synthesis did not complete cleanly (status: $synth_status)."
    puts "See the synthesis log in $proj_dir for details."
    return -code error "Synthesis failed: $synth_status"
}

open_run synth_1 -name synth_1

report_utilization -file "$report_dir/utilization.txt"
report_timing_summary -file "$report_dir/timing_summary.txt" -max_paths 10
report_timing -file "$report_dir/timing.txt" -max_paths 10
check_timing -file "$report_dir/check_timing.txt"
report_power -file "$report_dir/power.txt"

# Print where the reports were written
puts ""
puts "=== Synthesis finished — headline numbers ==="
puts "Full reports in $report_dir/ :"
puts "  utilization.txt  (LUTs / FFs / BRAM / DSPs)"
puts "  timing_summary.txt  (WNS — must be >= 0 ns for 100 MHz)"
puts "  timing.txt, check_timing.txt, power.txt"
puts ""
puts "Reference (30 Nov 2026 placed mlp_top, see README): 6,253 LUTs,"
puts "3,110 registers, 16 DSPs, 0 Block RAM, WNS +1.099 ns at 100 MHz."
puts "This mlp_top_pynq synthesis includes the AXI-Lite wrapper and DDS,"
puts "so its numbers will differ. If WNS is negative, the failing paths"
puts "are listed in timing_summary.txt."
puts ""
puts "Implementation + bitstream require the ZYNQ7 PS block design"
puts "(docs/pynq_block_design.md) and, for on-board testing, the board."
puts "The design is not yet board-validated."
