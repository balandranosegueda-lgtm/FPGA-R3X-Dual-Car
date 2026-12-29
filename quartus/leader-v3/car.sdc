create_clock -period 20.000 -name sys_clk [get_ports clk]
derive_clock_uncertainty
# Asynchronous external inputs enter the two-stage synchronizers.
set_false_path -from [get_ports {reset_n key0_n sw[*] enc_* gray_out us_echo uart_rx}]
# No external synchronous receiver uses sys_clk.
set_false_path -to [all_outputs]
