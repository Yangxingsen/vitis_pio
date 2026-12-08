`default_nettype none
module pio_fifo (
  input wire clk, reset, clear,
  input wire [1:0] join_mode, // {FJOIN_RX,FJOIN_TX}
  input wire tx_push, tx_pop, rx_push, rx_pop,
  input wire [31:0] tx_data, rx_data,
  output wire [31:0] tx_head, rx_head,
  output wire tx_full, tx_empty, rx_full, rx_empty,
  output reg [3:0] tx_level, rx_level
);
  // Exactly eight words per SM, shared between both directions.
  reg [31:0] storage [0:7];
  reg [2:0] tw, tr, rw, rr;
  reg [1:0] previous_join;
  wire [3:0] tcap = join_mode[1] ? 4'd0 : (join_mode[0] ? 4'd8 : 4'd4);
  wire [3:0] rcap = join_mode[0] ? 4'd0 : (join_mode[1] ? 4'd8 : 4'd4);
  wire tp = tx_push && !tx_full, tq = tx_pop && !tx_empty;
  wire rp = rx_push && !rx_full, rq = rx_pop && !rx_empty;
  wire [2:0] rwrite = join_mode[1] ? rw : {1'b1,rw[1:0]};
  wire [2:0] rread = join_mode[1] ? rr : {1'b1,rr[1:0]};
  assign tx_full = tx_level >= tcap;
  assign rx_full = rx_level >= rcap;
  assign tx_empty = tx_level == 0 || tcap == 0;
  assign rx_empty = rx_level == 0 || rcap == 0;
  assign tx_head = tx_empty ? 32'd0 : storage[tr];
  assign rx_head = rx_empty ? 32'd0 : storage[rread];
  always @(posedge clk) begin
    previous_join <= join_mode;
    if (reset || clear || previous_join != join_mode) begin
      tw<=0; tr<=0; rw<=0; rr<=0; tx_level<=0; rx_level<=0;
    end else begin
      if (tp) begin
        storage[tw] <= tx_data;
        tw <= join_mode[0] ? tw+3'd1 : {1'b0,tw[1:0]+2'd1};
      end
      if (tq) tr <= join_mode[0] ? tr+3'd1 : {1'b0,tr[1:0]+2'd1};
      if (rp) begin storage[rwrite] <= rx_data; rw <= rw+3'd1; end
      if (rq) rr <= rr+3'd1;
      case ({tp,tq})
        2'b10: tx_level <= tx_level+4'd1;
        2'b01: tx_level <= tx_level-4'd1;
        default: ;
      endcase
      case ({rp,rq})
        2'b10: rx_level <= rx_level+4'd1;
        2'b01: rx_level <= rx_level-4'd1;
        default: ;
      endcase
    end
  end
endmodule
`default_nettype wire
