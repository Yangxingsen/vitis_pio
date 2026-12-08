`default_nettype none
module pio_core (
  input wire clk,reset,
  input wire [3:0] sm_enable,sm_restart,clkdiv_restart,fifo_clear,
  // In each packed bus, SM0 occupies the least significant slice.
  // One cfg slice is {CLKDIV, EXECCTRL, SHIFTCTRL, PINCTRL}.
  input wire [511:0] cfg,
  input wire imem_we,
  input wire [4:0] imem_addr,
  input wire [15:0] imem_data,
  input wire [3:0] force_valid,
  input wire [63:0] force_instr,
  input wire [3:0] tx_push,rx_pop,
  input wire [127:0] tx_data,
  output wire [127:0] rx_data,
  output wire [3:0] tx_full,tx_empty,rx_full,rx_empty,
  output wire [15:0] tx_level,rx_level,
  input wire [31:0] gpio_in,input_sync_bypass,
  output reg [31:0] gpio_out,gpio_oe,
  input wire [7:0] irq_force,irq_ack,
  output reg [7:0] irq_flags
);
  wire [19:0] pc;
  wire [63:0] instructions;
  wire [127:0] pdata,pmask,ddata,dmask;
  wire [31:0] iset,iclear;
  reg [31:0] sync1,sync2,input_stage,out_next,oe_next;
  reg [7:0] set_all,clear_all;
  genvar s;
  integer writer;

  pio_imem imem(.clk(clk),.wr_en(imem_we),.wr_addr(imem_addr),
    .wr_data(imem_data),.rd_addr(pc),.rd_data(instructions));
  always @(posedge clk) begin
    if (reset) begin sync1<=0; sync2<=0; input_stage<=0; end
    else begin
      sync1<=gpio_in; sync2<=sync1;
      input_stage<=(gpio_in & input_sync_bypass) | (sync2 & ~input_sync_bypass);
    end
  end
  generate
  for (s = 0; s < 4; s = s + 1) begin : sm
    wire [127:0] sm_cfg = cfg[128*s +: 128];
    wire [31:0] shiftctrl = sm_cfg[63:32];
    wire [31:0] tx_head,rx_word;
    wire tx_take,rx_put;
    pio_fifo fifo(.clk(clk),.reset(reset),.clear(fifo_clear[s]),.join_mode(shiftctrl[31:30]),
      .tx_push(tx_push[s]),.tx_pop(tx_take),.rx_push(rx_put),.rx_pop(rx_pop[s]),
      .tx_data(tx_data[32*s +: 32]),.rx_data(rx_word),.tx_head(tx_head),.rx_head(rx_data[32*s +: 32]),
      .tx_full(tx_full[s]),.tx_empty(tx_empty[s]),.rx_full(rx_full[s]),.rx_empty(rx_empty[s]),
      .tx_level(tx_level[4*s +: 4]),.rx_level(rx_level[4*s +: 4]));
    pio_sm #(.SM_ID(s[1:0])) machine(.clk(clk),.reset(reset),.enable(sm_enable[s]),
      .restart(sm_restart[s]),.divider_restart(clkdiv_restart[s]),.cfg(sm_cfg),
      .mem_instr(instructions[16*s +: 16]),.force_valid(force_valid[s]),
      .force_instr(force_instr[16*s +: 16]),.pins_in(input_stage),.irq_flags(irq_flags),
      .tx_head(tx_head),.tx_empty(tx_empty[s]),.rx_full(rx_full[s]),
      .tx_level(tx_level[4*s +: 4]),.rx_level(rx_level[4*s +: 4]),
      .tx_pop(tx_take),.rx_push(rx_put),.rx_data(rx_word),
      .pin_data(pdata[32*s +: 32]),.pin_mask(pmask[32*s +: 32]),
      .dir_data(ddata[32*s +: 32]),.dir_mask(dmask[32*s +: 32]),
      .irq_set(iset[8*s +: 8]),.irq_clear(iclear[8*s +: 8]),
      .pc(pc[5*s +: 5]));
  end
  endgenerate
  always @* begin
    out_next=gpio_out; oe_next=gpio_oe; set_all=irq_force; clear_all=irq_ack;
    // Per-pin strobes, highest SM wins even if it writes the same value again.
    for (writer = 0; writer < 4; writer = writer + 1) begin
      out_next = (out_next & ~pmask[32*writer +: 32]) |
                 (pdata[32*writer +: 32] & pmask[32*writer +: 32]);
      oe_next = (oe_next & ~dmask[32*writer +: 32]) |
                (ddata[32*writer +: 32] & dmask[32*writer +: 32]);
      set_all = set_all | iset[8*writer +: 8];
      clear_all = clear_all | iclear[8*writer +: 8];
    end
  end
  always @(posedge clk) begin
    if (reset) begin gpio_out<=0; gpio_oe<=0; irq_flags<=0; end
    else begin
      gpio_out<=out_next; gpio_oe<=oe_next;
      irq_flags<=(irq_flags & ~clear_all) | set_all;
    end
  end
endmodule
`default_nettype wire
