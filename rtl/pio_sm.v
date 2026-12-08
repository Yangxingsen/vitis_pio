`default_nettype none
module pio_sm #(parameter [1:0] SM_ID=0) (
  input wire clk, reset, enable, restart, divider_restart,
  input wire [127:0] cfg,
  input wire [15:0] mem_instr,
  input wire force_valid,
  input wire [15:0] force_instr,
  input wire [31:0] pins_in,
  input wire [7:0] irq_flags,
  input wire [31:0] tx_head,
  input wire tx_empty, rx_full,
  input wire [3:0] tx_level, rx_level,
  output reg tx_pop, rx_push,
  output reg [31:0] rx_data,
  output reg [31:0] pin_data, pin_mask, dir_data, dir_mask,
  output reg [7:0] irq_set, irq_clear,
  output wire [4:0] pc
);
  wire [31:0] clkdiv = cfg[127:96];
  wire [31:0] execctrl = cfg[95:64];
  wire [31:0] shiftctrl = cfg[63:32];
  wire [31:0] pinctrl = cfg[31:0];

  reg [4:0] pc_q, pc_next;
  reg [4:0] delay_left_q, delay_left_next;
  reg [31:0] x_q, x_next;
  reg [31:0] y_q, y_next;
  reg [31:0] isr_q, isr_next;
  reg [31:0] osr_q, osr_next;
  reg [5:0] ic_q, ic_next;
  reg [5:0] oc_q, oc_next;
  reg started_q, started_next;
  reg push_pending_q, push_pending_next;
  reg irq_wait_q, irq_wait_next;
  reg pending_q, pending_next;
  reg forced_q, forced_next;
  reg [15:0] instruction_q, instruction_next;
  reg [31:0] sticky_data_q, sticky_data_next;
  reg [31:0] sticky_mask_q, sticky_mask_next;
  reg [31:0] sticky_dir_data_q, sticky_dir_data_next;
  reg [31:0] sticky_dir_mask_q, sticky_dir_mask_next;

  function automatic [5:0] count32(input [4:0] count);
    count32 = count == 0 ? 6'd32 : {1'b0,count};
  endfunction

  function automatic [5:0] sat_count(input [5:0] a, b);
    reg [6:0] sum;
    begin
      sum = {1'b0,a} + {1'b0,b};
      sat_count = sum >= 32 ? 6'd32 : sum[5:0];
    end
  endfunction

  function automatic [31:0] mask32(input [5:0] count);
    mask32 = 32'hffffffff >> (6'd32-count);
  endfunction

  function automatic [31:0] rotate_right(input [31:0] value, input [4:0] count);
    rotate_right = (value >> count) | (value << (6'd32-{1'b0,count}));
  endfunction

  function automatic [31:0] rotate_left(input [31:0] value, input [4:0] count);
    rotate_left = (value << count) | (value >> (6'd32-{1'b0,count}));
  endfunction

  wire divider_en;
  pio_clkdiv divider(.clk(clk),.reset(reset),.restart(divider_restart),
    .div_int(clkdiv[31:16]),.div_frac(clkdiv[15:8]),.ce(divider_en));
  wire [15:0] instr = force_valid ? force_instr : (pending_q ? instruction_q : mem_instr);
  // RP2040: opcode [15:13], side/delay [12:8], operand [7:5], argument [4:0].
  wire [2:0] opcode=instr[15:13], operand=instr[7:5];
  wire [4:0] arg=instr[4:0];
  wire [5:0] bits_count = count32(arg);
  wire [5:0] push_threshold = shiftctrl[24:20]==0 ? 6'd32 : {1'b0,shiftctrl[24:20]};
  wire [5:0] pull_threshold = shiftctrl[29:25]==0 ? 6'd32 : {1'b0,shiftctrl[29:25]};
  wire [2:0] side_count=pinctrl[31:29];
  wire [2:0] delay_bits=3'd5-side_count;
  wire [4:0] delay_value=instr[12:8] & (5'h1f >> side_count);
  wire [4:0] side_value=instr[12:8] >> delay_bits;
  wire [2:0] side_pins=side_count- {2'b0,execctrl[30]};
  wire side_enable=side_count!=0 && (!execctrl[30] || instr[12]);
  wire forced=force_valid || (pending_q && forced_q);
  wire step=force_valid || (pending_q && forced_q) || (enable && divider_en);
  wire execute=step && (forced || delay_left_q==0) && !restart && !reset;
  wire [1:0] relative_index=arg[1:0]+SM_ID;
  wire [2:0] irq_index={arg[2],arg[4] ? relative_index : arg[1:0]};
  wire [31:0] mapped_in=rotate_right(pins_in,pinctrl[19:15]);
  reg [31:0] source, value, shifted, normal_data, normal_mask;
  reg [4:0] normal_base;
  reg [5:0] normal_count;
  reg normal_write,normal_dir,branch,stall,inject,first;
  reg [15:0] injected;
  reg [2:0] source_sel;
  reg [4:0] side_pin;
  integer b;
  assign pc=pc_q;

  always @* begin
    source_sel = opcode==3'd5 ? instr[2:0] : operand;
    case (source_sel)
      0: source=mapped_in;
      1: source=x_q;
      2: source=y_q;
      5: source=(execctrl[4] ? rx_level : tx_level)<execctrl[3:0] ? 32'hffffffff : 0;
      6: source=isr_q;
      7: source=osr_q;
      default: source=0;
    endcase
  end
  always @* begin
    pc_next = pc_q;
    delay_left_next = delay_left_q;
    x_next = x_q;
    y_next = y_q;
    isr_next = isr_q;
    osr_next = osr_q;
    ic_next = ic_q;
    oc_next = oc_q;
    started_next = started_q;
    push_pending_next = push_pending_q;
    irq_wait_next = irq_wait_q;
    pending_next = pending_q;
    forced_next = forced_q;
    instruction_next = instruction_q;
    sticky_data_next = sticky_data_q;
    sticky_mask_next = sticky_mask_q;
    sticky_dir_data_next = sticky_dir_data_q;
    sticky_dir_mask_next = sticky_dir_mask_q;
    tx_pop=0; rx_push=0; rx_data=isr_q;
    irq_set=0; irq_clear=0;
    normal_write=0; normal_dir=0; normal_data=0;
    normal_base=pinctrl[4:0]; normal_count=pinctrl[25:20];
    normal_mask=0;
    branch=0; stall=0; inject=0; injected=0;
    first=!started_q || force_valid;
    value=0; shifted=0; side_pin=0;
    pin_data=sticky_data_q; dir_data=sticky_dir_data_q;
    pin_mask=execctrl[17] ? sticky_mask_q : 0;
    dir_mask=execctrl[17] ? sticky_dir_mask_q : 0;
    if (force_valid) begin
      started_next=0; push_pending_next=0; irq_wait_next=0;
    end
    if (step && !forced && delay_left_q!=0) delay_left_next=delay_left_q-5'd1;
    if (execute) begin
      case (opcode)
        0: begin
          case (operand)
            0: branch=1;
            1: branch=x_q==0;
            2: begin branch=x_q!=0; x_next=x_q-32'd1; end
            3: branch=y_q==0;
            4: begin branch=y_q!=0; y_next=y_q-32'd1; end
            5: branch=x_q!=y_q;
            6: branch=pins_in[execctrl[28:24]];
            7: branch=oc_q<pull_threshold;
          endcase
          if (branch) pc_next=arg;
        end
        1: begin
          case (instr[6:5])
            0: stall=pins_in[arg]!=instr[7];
            1: stall=mapped_in[arg]!=instr[7];
            2: begin
              stall=irq_flags[irq_index]!=instr[7];
              if (!stall && instr[7]) irq_clear[irq_index]=1;
            end
            default: ;
          endcase
        end
        2: begin
          // An autopush stall must retain the first sample, never shift it twice.
          if (first || !push_pending_q) begin
            value=source & mask32(bits_count);
            isr_next=shiftctrl[18] ?
              ((isr_q>>bits_count) | (value<<(6'd32-bits_count))) :
              ((isr_q<<bits_count) | value);
            ic_next=sat_count(ic_q,bits_count);
          end
          if (shiftctrl[16] && ic_next>=push_threshold) begin
            stall=rx_full; push_pending_next=rx_full;
            if (!rx_full) begin rx_push=1; rx_data=isr_next; isr_next=0; ic_next=0; end
          end
        end
        3: begin
          if (shiftctrl[17] && oc_q>=pull_threshold) begin
            // Empty OSR refill consumes one execution cycle (3.5.4.2).
            stall=1;
            if (!tx_empty) begin tx_pop=1; osr_next=tx_head; oc_next=0; end
          end else begin
            value=shiftctrl[19] ? (osr_q & mask32(bits_count)) : (osr_q>>(6'd32-bits_count));
            osr_next=shiftctrl[19] ? osr_q>>bits_count : osr_q<<bits_count;
            oc_next=sat_count(oc_q,bits_count);
            case (operand)
              0,4: begin normal_write=1; normal_dir=operand==4; normal_data=value; end
              1: x_next=value;
              2: y_next=value;
              5: begin pc_next=value[4:0]; branch=1; end
              6: begin isr_next=value; ic_next=bits_count; end
              7: begin inject=1; injected=value[15:0]; end
              default: ;
            endcase
            if (shiftctrl[17] && oc_next>=pull_threshold && !tx_empty) begin
              tx_pop=1; osr_next=tx_head; oc_next=0;
            end
          end
        end
        4: begin
          if (instr[7]) begin
            if (!(instr[6] || shiftctrl[17]) || oc_q>=pull_threshold) begin
              stall=instr[5] && tx_empty;
              if (!stall) begin osr_next=tx_empty ? x_q : tx_head; oc_next=0; tx_pop=!tx_empty; end
            end
          end else if (!instr[6] || ic_q>=push_threshold) begin
            stall=instr[5] && rx_full;
            if (!stall) begin rx_push=!rx_full; isr_next=0; ic_next=0; end
          end
        end
        5: begin
          value=source;
          if (instr[4:3]==1) value=~source;
          if (instr[4:3]==2) begin
            for (b = 0; b < 32; b = b + 1) value[b]=source[31-b];
          end
          case (operand)
            0: begin normal_write=1; normal_data=value; end
            1: x_next=value;
            2: y_next=value;
            4: begin inject=1; injected=value[15:0]; end
            5: begin pc_next=value[4:0]; branch=1; end
            6: begin isr_next=value; ic_next=0; end
            7: begin osr_next=value; oc_next=0; end
            default: ;
          endcase
        end
        6: begin
          if (instr[6]) irq_clear[irq_index]=1;
          else if (!instr[5]) irq_set[irq_index]=1;
          else begin
            if (first || !irq_wait_q) begin irq_set[irq_index]=1; irq_wait_next=1; stall=1; end
            else stall=irq_flags[irq_index];
          end
        end
        7: begin
          value={27'b0,arg};
          case (operand)
            0,4: begin
              normal_write=1; normal_dir=operand==4; normal_data=value;
              normal_base=pinctrl[9:5]; normal_count={3'b0,pinctrl[28:26]};
            end
            1: x_next=value;
            2: y_next=value;
            default: ;
          endcase
        end
      endcase
      if (stall) begin
        started_next=1;
        if (force_valid) begin pending_next=1; forced_next=1; instruction_next=instr; end
      end else begin
        started_next=0; push_pending_next=0; irq_wait_next=0;
        // Explicit PC writes win over wrap. EXEC executees do not increment PC.
        if (!branch && !forced && !pending_q)
          pc_next=pc_q==execctrl[16:12] ? execctrl[11:7] : pc_q+5'd1;
        pending_next=0; forced_next=0;
        // A non-stalling forced instruction does not overwrite an EXEC latch.
        if (force_valid && pending_q && !forced_q) begin
          pending_next=1; started_next=started_q;
          push_pending_next=push_pending_q; irq_wait_next=irq_wait_q;
        end
        if (!forced) delay_left_next=inject ? 5'd0 : delay_value;
        if (inject) begin pending_next=1; forced_next=forced; instruction_next=injected; end
      end
    end
    // Background autopull includes WAIT and delay cycles, but respects MOV OSR/PULL.
    if (step && !reset && !restart && shiftctrl[17] && oc_next>=pull_threshold &&
        !tx_empty && !(execute && opcode==3)) begin
      tx_pop=1; osr_next=tx_head; oc_next=0;
    end
    if (normal_write) begin
      normal_mask=rotate_left(mask32(normal_count),normal_base);
      if (execctrl[18] && !normal_data[execctrl[23:19]]) normal_mask=0;
      shifted=rotate_left(normal_data,normal_base);
      // Sticky applies to the most recent normal output transaction.
      sticky_mask_next=normal_dir ? 0 : normal_mask;
      sticky_dir_mask_next=normal_dir ? normal_mask : 0;
      sticky_data_next=shifted; sticky_dir_data_next=shifted;
      if (normal_dir) begin dir_data=shifted; dir_mask=normal_mask; end
      else begin pin_data=shifted; pin_mask=normal_mask; end
    end
    // Side-set only on the first attempt, even when the instruction stalls.
    if (execute && first && side_enable) begin
      for (b = 0; b < 5; b = b + 1) if (b[2:0] < side_pins) begin
        side_pin = pinctrl[14:10] + b[4:0];
        if (execctrl[29]) begin
          dir_mask[side_pin]=1;
          dir_data[side_pin]=side_value[b];
        end else begin
          pin_mask[side_pin]=1;
          pin_data[side_pin]=side_value[b];
        end
      end
    end
    if (restart || reset) begin
      tx_pop=0; rx_push=0; pin_mask=0; dir_mask=0; irq_set=0; irq_clear=0;
    end
  end
  always @(posedge clk) begin
    if (reset || restart) begin
      // SM_RESTART preserves PC, X, Y, OSR, FIFO and divider phase.
      if (reset) begin
        pc_q <= 5'd0;
        x_q <= 32'd0;
        y_q <= 32'd0;
        osr_q <= 32'd0;
      end
      delay_left_q <= 5'd0;
      isr_q <= 32'd0;
      ic_q <= 6'd0;
      oc_q <= 6'd32;
      started_q <= 1'd0;
      push_pending_q <= 1'd0;
      irq_wait_q <= 1'd0;
      pending_q <= 1'd0;
      forced_q <= 1'd0;
      instruction_q <= 16'd0;
      sticky_data_q <= 32'd0;
      sticky_mask_q <= 32'd0;
      sticky_dir_data_q <= 32'd0;
      sticky_dir_mask_q <= 32'd0;
    end else begin
      pc_q <= pc_next;
      delay_left_q <= delay_left_next;
      x_q <= x_next;
      y_q <= y_next;
      isr_q <= isr_next;
      osr_q <= osr_next;
      ic_q <= ic_next;
      oc_q <= oc_next;
      started_q <= started_next;
      push_pending_q <= push_pending_next;
      irq_wait_q <= irq_wait_next;
      pending_q <= pending_next;
      forced_q <= forced_next;
      instruction_q <= instruction_next;
      sticky_data_q <= sticky_data_next;
      sticky_mask_q <= sticky_mask_next;
      sticky_dir_data_q <= sticky_dir_data_next;
      sticky_dir_mask_q <= sticky_dir_mask_next;
    end
  end

endmodule
`default_nettype wire
