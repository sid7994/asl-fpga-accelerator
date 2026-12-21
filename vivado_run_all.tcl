# vivado_run_all.tcl — Test all 6 letters in one Vivado run
# Run from the asl_fpga_rtl folder. This version auto-opens the project
# if none is open, so you don't get "No open project".
# In Tcl Console:
#   cd C:/Users/User/Downloads/asl_fpga_rtl/asl_fpga_rtl
#   source vivado_run_all.tcl
# Expected output:
#   TB_ALL: frame 0 letter a -> class 0 logit 1702 PASS
#   TB_ALL: frame 1 letter b -> class 1 logit 1229 PASS
#   TB_ALL: frame 2 letter c -> class 2 logit 1387 PASS
#   TB_ALL: frame 3 letter g -> class 3 logit 2062 PASS
#   TB_ALL: frame 4 letter l -> class 4 logit 1763 PASS
#   TB_ALL: frame 5 letter y -> class 5 logit 1946 PASS
#   TB_ALL: 6/6 PASS
#   TB_ALL: ALL PASS

# --- Auto-open project if none is open ---
if {[llength [get_projects -quiet]] == 0} {
    set xpr "./vivado_proj/asl_fpga_rtl.xpr"
    if {[file exists $xpr]} {
        puts "No project open — opening $xpr"
        open_project $xpr
    } else {
        puts "No project found — creating it with vivado_create_project.tcl"
        source vivado_create_project.tcl
        # vivado_create_project.tcl already launches a sim for mlp_tb;
        # close it so we can run the all-letters sim below
        catch { close_sim -force }
    }
}

# Close any running sim first (ignore error if none running)
catch { close_sim -force }

# Add the all-letters testbench if not already in sim_1
if {[llength [get_files -of_objects [get_filesets sim_1] *mlp_tb_all.v]] == 0} {
    add_files -fileset sim_1 -norecurse tb/mlp_tb_all.v
    puts "Added tb/mlp_tb_all.v to sim_1"
}

# Set top to the all-letters testbench
set_property top mlp_tb_all [get_filesets sim_1]

# Clear any old +exp plusarg — mlp_tb_all checks all 6 internally, no plusarg needed
set_property -name {xsim.simulate.xsim.more_options} -value {} -objects [get_filesets sim_1]

# Copy golden_all.mem + weights to the sim dir so $readmemh finds them
set xsim_dir "./vivado_proj/asl_fpga_rtl.sim/sim_1/behav/xsim"
file mkdir $xsim_dir
foreach f [glob tb/*.mem] {
    file copy -force $f $xsim_dir/
    puts "Copied $f"
}

update_compile_order -fileset sim_1
launch_simulation
run 20us

puts ""
puts "Check Tcl Console for TB_ALL: 6/6 PASS"
