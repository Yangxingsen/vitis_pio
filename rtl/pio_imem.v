`default_nettype none
module pio_imem (
  input wire clk, wr_en,
  input wire [4:0] wr_addr,
  input wire [15:0] wr_data,
  input wire [19:0] rd_addr,
  output wire [63:0] rd_data
);
  reg [15:0] memory [0:31];
  genvar s;

  // The host loads instruction words through the synchronous write port.
  generate
    for (s = 0; s < 4; s = s + 1) begin : read_ports
      assign rd_data[16*s +: 16] = memory[rd_addr[5*s +: 5]];
    end
  endgenerate
  always @(posedge clk) if (wr_en) memory[wr_addr] <= wr_data;
endmodule
`default_nettype wire
