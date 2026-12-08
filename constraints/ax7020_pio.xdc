# AX7020 J10 PL expansion header, Bank 34 at 3.3 V.
# SPI convention matches the existing AX7020 wiring.
set_property -dict {PACKAGE_PIN Y16 IOSTANDARD LVCMOS33} [get_ports {pio_gpio[0]}] ;# J10-8 SCK
set_property -dict {PACKAGE_PIN W18 IOSTANDARD LVCMOS33} [get_ports {pio_gpio[1]}] ;# J10-4 MOSI
set_property -dict {PACKAGE_PIN P14 IOSTANDARD LVCMOS33} [get_ports {pio_gpio[2]}] ;# J10-6 MISO
set_property -dict {PACKAGE_PIN V15 IOSTANDARD LVCMOS33} [get_ports {pio_gpio[3]}] ;# J10-10 CSn
