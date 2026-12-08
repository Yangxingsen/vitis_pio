`default_nettype none

module pio_axi_lite #(
  parameter integer GPIO_WIDTH = 4
) (
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 s_axi_aclk CLK" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME s_axi_aclk, ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET s_axi_aresetn" *)
  input wire s_axi_aclk,
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 s_axi_aresetn RST" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME s_axi_aresetn, POLARITY ACTIVE_LOW" *)
  input wire s_axi_aresetn,

  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWADDR" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 12, HAS_WSTRB 1" *)
  input wire [11:0] s_axi_awaddr,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWPROT" *)
  input wire [2:0] s_axi_awprot,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWVALID" *)
  input wire s_axi_awvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWREADY" *)
  output wire s_axi_awready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WDATA" *)
  input wire [31:0] s_axi_wdata,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WSTRB" *)
  input wire [3:0] s_axi_wstrb,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WVALID" *)
  input wire s_axi_wvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WREADY" *)
  output wire s_axi_wready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BRESP" *)
  output reg [1:0] s_axi_bresp,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BVALID" *)
  output reg s_axi_bvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BREADY" *)
  input wire s_axi_bready,

  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARADDR" *)
  input wire [11:0] s_axi_araddr,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARPROT" *)
  input wire [2:0] s_axi_arprot,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARVALID" *)
  input wire s_axi_arvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARREADY" *)
  output wire s_axi_arready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RDATA" *)
  output reg [31:0] s_axi_rdata,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RRESP" *)
  output reg [1:0] s_axi_rresp,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RVALID" *)
  output reg s_axi_rvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RREADY" *)
  input wire s_axi_rready,

  inout wire [GPIO_WIDTH-1:0] pio_gpio,
  (* X_INTERFACE_INFO = "xilinx.com:signal:interrupt:1.0 irq INTERRUPT" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME irq, SENSITIVITY LEVEL_HIGH" *)
  output wire irq
);

  localparam [1:0] OKAY = 2'b00, SLVERR = 2'b10;
  localparam [11:0] CTRL = 12'h000, FSTAT = 12'h004, FLEVEL = 12'h008,
                    IRQ_FLAGS = 12'h00c, IRQ_FORCE = 12'h010, IRQ_ENABLE = 12'h014,
                    INPUT_BYPASS = 12'h018, GPIO_OUT = 12'h01c, GPIO_OE = 12'h020;
  localparam [127:0] SM_RESET_CFG = {32'h00010000, 32'h0001f000, 32'h000c0000, 32'h14000000};

  reg aw_pending, w_pending;
  reg [11:0] aw_addr;
  reg [31:0] w_data;
  reg [3:0] w_strb;

  reg [3:0] sm_enable;
  reg [31:0] cfg_words [0:15];
  wire [511:0] cfg;
  reg [31:0] input_sync_bypass;
  reg [7:0] irq_enable;
  wire [7:0] irq_flags;
  wire [3:0] tx_full, tx_empty, rx_full, rx_empty;
  wire [15:0] tx_level, rx_level;
  wire [31:0] fifo_levels;
  wire [127:0] rx_data;
  wire [31:0] gpio_in, gpio_out, gpio_oe;
  wire [GPIO_WIDTH-1:0] pin_input;

  // Accept AW and W independently and commit once when both are present.
  assign s_axi_awready = s_axi_aresetn && !aw_pending && !s_axi_bvalid;
  assign s_axi_wready = s_axi_aresetn && !w_pending && !s_axi_bvalid;
  assign s_axi_arready = s_axi_aresetn && !s_axi_rvalid;
  wire write_commit = s_axi_aresetn && aw_pending && w_pending && !s_axi_bvalid;
  wire read_commit = s_axi_arready && s_axi_arvalid;

  wire [31:0] byte_mask = {{8{w_strb[3]}}, {8{w_strb[2]}},
                           {8{w_strb[1]}}, {8{w_strb[0]}}};
  wire [31:0] written_bits = w_data & byte_mask;
  wire write_has_data = |w_strb;
  wire write_full_word = &w_strb;
  wire write_instruction_word = &w_strb[1:0];

  // TXF/RXF use consecutive words, and each SM register block has a 32-byte stride.
  wire [1:0] tx_index = aw_addr[3:2];
  wire [1:0] rx_index = s_axi_araddr[3:2];
  wire write_tx = aw_addr[11:4] == 8'h04;
  wire read_rx = s_axi_araddr[11:4] == 8'h05;
  wire write_imem = aw_addr[11:7] == 5'h02;
  wire write_sm_page = aw_addr[11:7] == 5'h04;
  wire write_cfg = write_sm_page && !aw_addr[4];
  wire write_exec = write_sm_page && aw_addr[4:0] == 5'h14;
  wire read_cfg = s_axi_araddr[11:7] == 5'h04 && !s_axi_araddr[4];
  wire [3:0] write_cfg_index = {aw_addr[6:5], aw_addr[3:2]};
  wire [3:0] read_cfg_index = {s_axi_araddr[6:5], s_axi_araddr[3:2]};

  wire write_control = aw_addr == CTRL;
  wire write_irq_ack = aw_addr == IRQ_FLAGS;
  wire write_irq_set = aw_addr == IRQ_FORCE;
  wire write_irq_mask = aw_addr == IRQ_ENABLE;
  wire write_bypass = aw_addr == INPUT_BYPASS;
  wire write_ok = aw_addr[1:0] == 2'b00 &&
                  (write_control || write_irq_ack || write_irq_set || write_irq_mask ||
                   write_bypass || write_cfg ||
                   (write_tx && (!write_has_data || (write_full_word && !tx_full[tx_index]))) ||
                   ((write_imem || write_exec) && (!write_has_data || write_instruction_word)));
  wire write_apply = write_commit && write_ok && write_has_data;

  wire [3:0] sm_restart = write_apply && write_control ? written_bits[7:4] : 4'b0;
  wire [3:0] clkdiv_restart = write_apply && write_control ? written_bits[11:8] : 4'b0;
  wire [3:0] fifo_clear = write_apply && write_control ? written_bits[15:12] : 4'b0;
  wire [7:0] irq_ack = write_apply && write_irq_ack ? written_bits[7:0] : 8'b0;
  wire [7:0] irq_force = write_apply && write_irq_set ? written_bits[7:0] : 8'b0;
  wire [3:0] tx_push = write_apply && write_tx ? (4'b0001 << tx_index) : 4'b0;
  wire [3:0] force_valid = write_apply && write_exec ? (4'b0001 << aw_addr[6:5]) : 4'b0;

  reg [31:0] read_value;
  reg read_ok;
  always @* begin
    read_value = 32'd0;
    read_ok = s_axi_araddr[1:0] == 2'b00;
    case (s_axi_araddr)
      CTRL:         read_value = {28'd0, sm_enable};
      FSTAT:        read_value = {16'd0, rx_empty, rx_full, tx_empty, tx_full};
      FLEVEL:       read_value = fifo_levels;
      IRQ_FLAGS:    read_value = {24'd0, irq_flags};
      IRQ_ENABLE:   read_value = {24'd0, irq_enable};
      INPUT_BYPASS: read_value = input_sync_bypass;
      GPIO_OUT:     read_value = gpio_out;
      GPIO_OE:      read_value = gpio_oe;
      default: begin
        if (read_cfg) read_value = cfg_words[read_cfg_index];
        else if (read_rx && !rx_empty[rx_index]) read_value = rx_data[32*rx_index +: 32];
        else read_ok = 1'b0;
      end
    endcase
  end

  // Capture FIFO data and pop on the AR handshake. RVALID may be held for many cycles.
  wire [3:0] rx_pop = read_commit && read_ok && read_rx ? (4'b0001 << rx_index) : 4'b0;

  always @(posedge s_axi_aclk) begin
    if (!s_axi_aresetn) begin
      aw_pending <= 1'b0;
      w_pending <= 1'b0;
      aw_addr <= 12'd0;
      w_data <= 32'd0;
      w_strb <= 4'd0;
      s_axi_bvalid <= 1'b0;
      s_axi_bresp <= OKAY;
      s_axi_rvalid <= 1'b0;
      s_axi_rdata <= 32'd0;
      s_axi_rresp <= OKAY;
      sm_enable <= 4'd0;
      irq_enable <= 8'd0;
      input_sync_bypass <= 32'd0;
    end else begin
      if (s_axi_awvalid && s_axi_awready) begin
        aw_addr <= s_axi_awaddr;
        aw_pending <= 1'b1;
      end
      if (s_axi_wvalid && s_axi_wready) begin
        w_data <= s_axi_wdata;
        w_strb <= s_axi_wstrb;
        w_pending <= 1'b1;
      end
      if (write_commit) begin
        aw_pending <= 1'b0;
        w_pending <= 1'b0;
        s_axi_bvalid <= 1'b1;
        s_axi_bresp <= write_ok ? OKAY : SLVERR;
      end else if (s_axi_bvalid && s_axi_bready) begin
        s_axi_bvalid <= 1'b0;
      end

      if (read_commit) begin
        s_axi_rvalid <= 1'b1;
        s_axi_rdata <= read_ok ? read_value : 32'd0;
        s_axi_rresp <= read_ok ? OKAY : SLVERR;
      end else if (s_axi_rvalid && s_axi_rready) begin
        s_axi_rvalid <= 1'b0;
      end

      if (write_apply) begin
        if (write_control && w_strb[0]) sm_enable <= w_data[3:0];
        if (write_irq_mask && w_strb[0]) irq_enable <= w_data[7:0];
        if (write_bypass) input_sync_bypass <= (input_sync_bypass & ~byte_mask) | written_bits;
      end
    end
  end

  assign irq = |(irq_flags & irq_enable);
  assign gpio_in = {{(32-GPIO_WIDTH){1'b0}}, pin_input};

  genvar word, sm, pin;
  generate
    for (word = 0; word < 16; word = word + 1) begin : sm_config
      // CLKDIV is the first register and occupies the high word of the SM slice.
      localparam CFG_WORD_BIT = 32 * (3 - (word % 4));
      localparam SM_BIT = 128 * (word / 4);
      localparam [31:0] RESET_WORD = SM_RESET_CFG[CFG_WORD_BIT +: 32];
      // EXECCTRL[31] is reserved by this hardware interface.
      localparam [31:0] WRITE_MASK = (word % 4 == 1) ? 32'h7fffffff : 32'hffffffff;
      always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) cfg_words[word] <= RESET_WORD;
        else if (write_apply && write_cfg && write_cfg_index == word[3:0])
          cfg_words[word] <= (cfg_words[word] & ~byte_mask) | (written_bits & WRITE_MASK);
      end
      assign cfg[SM_BIT+CFG_WORD_BIT +: 32] = cfg_words[word];
    end
    for (sm = 0; sm < 4; sm = sm + 1) begin : levels
      assign fifo_levels[8*sm +: 8] = {rx_level[4*sm +: 4], tx_level[4*sm +: 4]};
    end
    for (pin = 0; pin < GPIO_WIDTH; pin = pin + 1) begin : pads
      IOBUF pad (.I(gpio_out[pin]), .O(pin_input[pin]), .T(~gpio_oe[pin]), .IO(pio_gpio[pin]));
    end
  endgenerate

  // Keep the 32-pin core independent of this board's selected GPIO width during synthesis.
  (* KEEP_HIERARCHY = "yes" *) pio_core core (
    .clk(s_axi_aclk), .reset(!s_axi_aresetn), .cfg(cfg),
    .sm_enable(sm_enable), .sm_restart(sm_restart), .clkdiv_restart(clkdiv_restart),
    .fifo_clear(fifo_clear),
    .imem_we(write_apply && write_imem), .imem_addr(aw_addr[6:2]), .imem_data(w_data[15:0]),
    .force_valid(force_valid), .force_instr({4{w_data[15:0]}}),
    .tx_push(tx_push), .tx_data({4{w_data}}), .rx_pop(rx_pop), .rx_data(rx_data),
    .tx_full(tx_full), .tx_empty(tx_empty), .rx_full(rx_full), .rx_empty(rx_empty),
    .tx_level(tx_level), .rx_level(rx_level),
    .gpio_in(gpio_in), .input_sync_bypass(input_sync_bypass), .gpio_out(gpio_out), .gpio_oe(gpio_oe),
    .irq_force(irq_force), .irq_ack(irq_ack), .irq_flags(irq_flags)
  );
endmodule

`default_nettype wire
