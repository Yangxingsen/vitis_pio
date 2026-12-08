proc sync_sources {source_dir target_dir} {
    file mkdir $target_dir
    foreach source [glob -directory $source_dir -nocomplain *] {
        set target [file join $target_dir [file tail $source]]
        if {[file isdirectory $source]} {
            sync_sources $source $target
        } else {
            file copy -force -- $source $target
        }
    }
}

proc build_app {vitis_dir mode} {
    if {$mode ni {gpio spi w25q64}} {
        error {Usage: xsct vitis/build_app.tcl ?gpio|spi|w25q64?}
    }

    set root [file dirname $vitis_dir]
    set xsa [file join $root build pio_zynq pio_zynq.xsa]
    if {![file isfile $xsa]} { error "Missing hardware platform $xsa" }

    set workspace [file join $root build vitis_ws]
    if {$mode eq "w25q64"} {
        set workspace [file join $root build vitis_w25q64]
        set generated_dir [file join $root build pio_generated]
        set generated_header [file join $generated_dir spi_flash_mode0_generated.h]
        if {![file isfile $generated_header]} {
            error "Missing pioasm export $generated_header"
        }
    }
    set platform_name ax7020_pio
    set domain_name standalone_a9
    set app_name pio_$mode
    setws $workspace

    if {![file isfile [file join $workspace $platform_name platform.spr]]} {
        platform create -name $platform_name -hw $xsa -no-boot-bsp
    }
    platform active $platform_name
    if {[catch {domain active $domain_name}]} {
        domain create -name $domain_name -proc ps7_cortexa9_0 -os standalone
    }
    set bsp_lib [file join $workspace $platform_name export $platform_name \
                 sw $platform_name $domain_name bsplib lib libxil.a]
    if {![file isfile $bsp_lib]} {
        bsp config stdin ps7_uart_1
        bsp config stdout ps7_uart_1
        platform write
        platform generate
    }

    if {![file isfile [file join $workspace $app_name .project]]} {
        app create -name $app_name -platform $platform_name -domain $domain_name -template {Empty Application}
    }
    if {$mode ne "gpio"} {
        set symbol PIO_DEMO_[string toupper $mode]
        set symbols [app config -name $app_name -get define-compiler-symbols]
        if {![regexp "\\m${symbol}\\M" $symbols]} {
            app config -name $app_name -add define-compiler-symbols $symbol
        }
    }
    if {$mode eq "w25q64"} {
        set includes [app config -name $app_name -get include-path]
        if {$generated_dir ni $includes} {
            app config -name $app_name -add include-path $generated_dir
        }
    }
    sync_sources [file join $vitis_dir src] [file join $workspace $app_name src]
    app build -name $app_name

    set elf [file join $workspace $app_name Debug ${app_name}.elf]
    if {![file isfile $elf]} { error "Vitis did not produce $elf" }
    puts "Built $elf"
}

set mode [expr {$argc == 0 ? "gpio" : [lindex $argv 0]}]
if {$argc > 1} { set mode "" }
set vitis_dir [file dirname [file normalize [info script]]]
if {[catch {build_app $vitis_dir $mode} message]} {
    puts stderr $message
    exit 1
}
