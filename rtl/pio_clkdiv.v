`default_nettype none
module pio_clkdiv (
  input wire clk, reset, restart,
  input wire [15:0] div_int,
  input wire [7:0] div_frac,
  output wire ce
);
  reg [16:0] remaining;
  reg [7:0] fraction;
  wire [8:0] sum = {1'b0,fraction}+{1'b0,div_frac};
  wire [16:0] period_int = div_int == 0 ? 17'd65536 : {1'b0,div_int};
  assign ce = remaining == 0;
  // Free-running even when SM_ENABLE is zero. No generated clocks.
  always @(posedge clk) begin
    if (reset || restart) begin remaining <= 0; fraction <= 0; end
    else if (ce) begin
      remaining <= period_int - 17'd1 + {16'b0,sum[8]};
      fraction <= sum[7:0];
    end else remaining <= remaining - 17'd1;
  end
endmodule
`default_nettype wire
