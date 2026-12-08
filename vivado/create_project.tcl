# Run with Vivado 2019.2 from the project directory.
# Add "-tclargs build" to generate the bitstream and Vitis hardware platform.
set root [file normalize [file join [file dirname [info script]] ..]]
set project_dir [file join $root build pio_zynq]
set project_file [file join $project_dir pio_zynq.xpr]
set platform_file [file join $project_dir pio_zynq.xsa]
set bd_name pio_system
set top pio_system_wrapper
set generate_outputs 0

if {[file exists $project_file]} {
    open_project $project_file
} else {
    create_project pio_zynq $project_dir -part xc7z020clg400-2
    set_property target_language Verilog [current_project]
}

set manifest [open [file join $root rtl pio_core.f] r]
set core_sources [split [string trim [read $manifest]] "\n"]
close $manifest
foreach source [concat $core_sources rtl/pio_axi_lite.v] {
    set path [file join $root [string trim $source]]
    if {[llength [get_files -quiet $path]] == 0} {
        add_files -norecurse $path
    }
}
set xdc [file join $root constraints ax7020_pio.xdc]
if {[llength [get_files -quiet $xdc]] == 0} {
    add_files -fileset constrs_1 -norecurse $xdc
}

if {[llength [get_files -quiet $bd_name.bd]] > 0} {
    open_bd_design [get_files $bd_name.bd]
} else {
    create_bd_design $bd_name
}

if {[llength [get_bd_cells -quiet pio_axi_0]] == 0} {
    set_property top pio_axi_lite [get_filesets sources_1]
    update_compile_order -fileset sources_1
    set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps7]
    source [file join $root vivado ax7020_ps.tcl]
    configure_ax7020_ps $ps

    set axi [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 pio_axi_bus]
    set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] $axi
    create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 pio_reset
    set lock [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 fclk_locked]
    set_property CONFIG.CONST_VAL {1} $lock
    create_bd_cell -type module -reference pio_axi_lite pio_axi_0

    create_bd_intf_port -mode Master -vlnv xilinx.com:interface:ddrx_rtl:1.0 DDR
    create_bd_intf_port -mode Master -vlnv xilinx.com:display_processing_system7:fixedio_rtl:1.0 FIXED_IO
    connect_bd_intf_net [get_bd_intf_ports DDR] [get_bd_intf_pins ps7/DDR]
    connect_bd_intf_net [get_bd_intf_ports FIXED_IO] [get_bd_intf_pins ps7/FIXED_IO]
    connect_bd_intf_net [get_bd_intf_pins ps7/M_AXI_GP0] [get_bd_intf_pins pio_axi_bus/S00_AXI]
    connect_bd_intf_net [get_bd_intf_pins pio_axi_bus/M00_AXI] [get_bd_intf_pins pio_axi_0/S_AXI]

    connect_bd_net [get_bd_pins ps7/FCLK_CLK0] [get_bd_pins ps7/M_AXI_GP0_ACLK] \
        [get_bd_pins pio_axi_bus/ACLK] [get_bd_pins pio_axi_bus/S00_ACLK] \
        [get_bd_pins pio_axi_bus/M00_ACLK] [get_bd_pins pio_axi_0/s_axi_aclk] \
        [get_bd_pins pio_reset/slowest_sync_clk]
    connect_bd_net [get_bd_pins ps7/FCLK_RESET0_N] [get_bd_pins pio_reset/ext_reset_in]
    connect_bd_net [get_bd_pins fclk_locked/dout] [get_bd_pins pio_reset/dcm_locked]
    connect_bd_net [get_bd_pins pio_reset/interconnect_aresetn] [get_bd_pins pio_axi_bus/ARESETN]
    connect_bd_net [get_bd_pins pio_reset/peripheral_aresetn] \
        [get_bd_pins pio_axi_bus/S00_ARESETN] [get_bd_pins pio_axi_bus/M00_ARESETN] \
        [get_bd_pins pio_axi_0/s_axi_aresetn]

    create_bd_port -dir IO -from 3 -to 0 pio_gpio
    connect_bd_net [get_bd_ports pio_gpio] [get_bd_pins pio_axi_0/pio_gpio]
    connect_bd_net [get_bd_pins pio_axi_0/irq] [get_bd_pins ps7/IRQ_F2P]

    set pio_segment [get_bd_addr_segs -quiet pio_axi_0/S_AXI/*]
    if {[llength $pio_segment] != 1} {
        error "Expected one address segment for pio_axi_0/S_AXI, got '$pio_segment'"
    }
    assign_bd_address -offset 0x43C00000 -range 0x00001000 \
        -target_address_space [get_bd_addr_spaces ps7/Data] $pio_segment -force

    validate_bd_design
    save_bd_design
    set wrapper [make_wrapper -files [get_files $bd_name.bd] -top]
    add_files -norecurse $wrapper
    set_property top $top [get_filesets sources_1]
    set generate_outputs 1
}

set bd_file [get_files $bd_name.bd]
if {![string equal -nocase [get_property SYNTH_CHECKPOINT_MODE $bd_file] None]} {
    set_property SYNTH_CHECKPOINT_MODE None $bd_file
    set generate_outputs 1
}
if {[lsearch -exact $argv build] >= 0 && ![file exists $platform_file]} {
    set generate_outputs 1
}
if {$generate_outputs || [get_property NEEDS_REFRESH [get_runs synth_1]]} {
    update_compile_order -fileset sources_1
    update_module_reference [get_ips ${bd_name}_pio_axi_0_0]
    set generate_outputs 1
}
validate_bd_design
save_bd_design
if {$generate_outputs} {
    generate_target all $bd_file
    update_compile_order -fileset sources_1
}
set address_report [open [file join $project_dir address_map.rpt] w]
foreach seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces ps7/Data]] {
    puts $address_report "$seg [get_property OFFSET $seg] [get_property RANGE $seg]"
}
close $address_report

if {[lsearch -exact $argv build] >= 0} {
    if {$generate_outputs || [get_property NEEDS_REFRESH [get_runs synth_1]]} {
        reset_run synth_1
    }
    set_property STEPS.SYNTH_DESIGN.ARGS.DIRECTIVE RuntimeOptimized [get_runs synth_1]
    if {[get_property PROGRESS [get_runs impl_1]] != "100%" ||
        [get_property NEEDS_REFRESH [get_runs impl_1]]} {
        launch_runs impl_1 -to_step write_bitstream -jobs 2
        wait_on_run impl_1
    }
    if {[get_property PROGRESS [get_runs impl_1]] != "100%" ||
        ![file exists [file join [get_property DIRECTORY [get_runs impl_1]] $top.bit]]} {
        error "Bitstream generation failed. Check the synthesis and implementation run logs."
    }
    open_run impl_1
    report_timing_summary -file [file join $project_dir timing_summary.rpt]
    report_drc -file [file join $project_dir drc.rpt]
    report_io -file [file join $project_dir io.rpt]
    report_utilization -file [file join $project_dir utilization.rpt]
    foreach check {-setup -hold} {
        set worst [get_timing_paths $check -max_paths 1]
        if {[llength $worst] == 0 || [get_property SLACK $worst] < 0} {
            error "Timing check $check failed. See timing_summary.rpt."
        }
    }
    write_hw_platform -fixed -include_bit -force -file $platform_file
}
