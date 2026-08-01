`timescale 1ns/1ps

module cpu(
    input clk_in,
    input rst_in,
    input rdy_in,
    output reg [31:0] pc,
    output reg [31:0] imem_addr,
    input  [31:0] imem_rdata,
    output reg [31:0] dmem_addr,
    output reg [31:0] dmem_wdata,
    output reg [3:0]  dmem_we,
    input  [31:0] dmem_rdata,
    output reg io_buffer_we,
    output reg [7:0] io_buffer_data,
    output reg [31:0] debug_wb_pc,
    output reg [31:0] debug_wb_rf_wdata,
    output reg [4:0]  debug_wb_rf_waddr,
    output reg        debug_wb_rf_we
);
    function [31:0] load_data;
        input [31:0] value;
        input [31:0] address;
        input [2:0] width;
        begin
            case (width)
                3'b000: begin
                    case (address[1:0])
                        2'b00: load_data = {{24{value[7]}}, value[7:0]};
                        2'b01: load_data = {{24{value[15]}}, value[15:8]};
                        2'b10: load_data = {{24{value[23]}}, value[23:16]};
                        default: load_data = {{24{value[31]}}, value[31:24]};
                    endcase
                end
                3'b001: begin
                    case (address[1])
                        1'b0: load_data = {{16{value[15]}}, value[15:0]};
                        default: load_data = {{16{value[31]}}, value[31:16]};
                    endcase
                end
                3'b010: load_data = value;
                3'b100: begin
                    case (address[1:0])
                        2'b00: load_data = {24'b0, value[7:0]};
                        2'b01: load_data = {24'b0, value[15:8]};
                        2'b10: load_data = {24'b0, value[23:16]};
                        default: load_data = {24'b0, value[31:24]};
                    endcase
                end
                3'b101: begin
                    case (address[1])
                        1'b0: load_data = {16'b0, value[15:0]};
                        default: load_data = {16'b0, value[31:16]};
                    endcase
                end
                default: load_data = 32'b0;
            endcase
        end
    endfunction

    function [3:0] store_mask;
        input [31:0] address;
        input [2:0] width;
        begin
            case (width)
                3'b000: store_mask = 4'b0001 << address[1:0];
                3'b001: store_mask = address[1] ? 4'b1100 : 4'b0011;
                3'b010: store_mask = 4'b1111;
                default: store_mask = 4'b0000;
            endcase
        end
    endfunction

    reg [31:0] regs [0:31];
    reg [31:0] instr;
    reg [31:0] next_pc;
    reg [31:0] imm;
    reg [31:0] src1;
    reg [31:0] src2;
    reg [31:0] alu_res;
    reg [4:0] rd;
    reg [2:0] funct3;
    reg [6:0] opcode;
    reg [6:0] funct7;
    integer i;

    always @(posedge clk_in) begin
        if (rst_in) begin
            pc <= 32'b0;
            imem_addr <= 32'b0;
            dmem_addr <= 32'b0;
            dmem_wdata <= 32'b0;
            dmem_we <= 4'b0;
            io_buffer_we <= 1'b0;
            io_buffer_data <= 8'b0;
            debug_wb_pc <= 32'b0;
            debug_wb_rf_wdata <= 32'b0;
            debug_wb_rf_waddr <= 5'b0;
            debug_wb_rf_we <= 1'b0;
            instr <= 32'b0;
            next_pc <= 32'b0;
            imm <= 32'b0;
            src1 <= 32'b0;
            src2 <= 32'b0;
            alu_res <= 32'b0;
            rd <= 5'b0;
            funct3 <= 3'b0;
            opcode <= 7'b0;
            funct7 <= 7'b0;
            for (i = 0; i < 32; i = i + 1) begin
                regs[i] <= 32'b0;
            end
        end else if (rdy_in) begin
            debug_wb_rf_we <= 1'b0;
            io_buffer_we <= 1'b0;
            dmem_we <= 4'b0;
            imem_addr <= pc;
            instr <= imem_rdata;
            opcode <= imem_rdata[6:0];
            rd <= imem_rdata[11:7];
            funct3 <= imem_rdata[14:12];
            funct7 <= imem_rdata[31:25];
            src1 <= regs[imem_rdata[19:15]];
            src2 <= regs[imem_rdata[24:20]];
            next_pc <= pc + 4;

            case (imem_rdata[6:0])
                7'b0110111: begin // LUI
                    imm = {imem_rdata[31:12], 12'b0};
                    alu_res = imm;
                    if (imem_rdata[11:7] != 0) begin
                        regs[imem_rdata[11:7]] <= alu_res;
                        debug_wb_rf_we <= 1'b1;
                        debug_wb_rf_waddr <= imem_rdata[11:7];
                        debug_wb_rf_wdata <= alu_res;
                    end
                end
                7'b0010111: begin // AUIPC
                    imm = {imem_rdata[31:12], 12'b0};
                    alu_res = pc + imm;
                    if (imem_rdata[11:7] != 0) begin
                        regs[imem_rdata[11:7]] <= alu_res;
                        debug_wb_rf_we <= 1'b1;
                        debug_wb_rf_waddr <= imem_rdata[11:7];
                        debug_wb_rf_wdata <= alu_res;
                    end
                end
                7'b1101111: begin // JAL
                    imm = {{12{imem_rdata[31]}}, imem_rdata[19:12], imem_rdata[20], imem_rdata[30:21], 1'b0};
                    alu_res = pc + 4;
                    next_pc = pc + imm;
                    if (imem_rdata[11:7] != 0) begin
                        regs[imem_rdata[11:7]] <= alu_res;
                        debug_wb_rf_we <= 1'b1;
                        debug_wb_rf_waddr <= imem_rdata[11:7];
                        debug_wb_rf_wdata <= alu_res;
                    end
                end
                7'b1100111: begin // JALR
                    imm = {{20{imem_rdata[31]}}, imem_rdata[31:20]};
                    alu_res = pc + 4;
                    next_pc = (regs[imem_rdata[19:15]] + imm) & ~32'b1;
                    if (imem_rdata[11:7] != 0) begin
                        regs[imem_rdata[11:7]] <= alu_res;
                        debug_wb_rf_we <= 1'b1;
                        debug_wb_rf_waddr <= imem_rdata[11:7];
                        debug_wb_rf_wdata <= alu_res;
                    end
                end
                7'b1100011: begin // branches
                    imm = {{20{imem_rdata[31]}}, imem_rdata[7], imem_rdata[30:25], imem_rdata[11:8], 1'b0};
                    case (funct3)
                        3'b000: if (src1 == src2) next_pc = pc + imm;
                        3'b001: if (src1 != src2) next_pc = pc + imm;
                        3'b100: if ($signed(src1) < $signed(src2)) next_pc = pc + imm;
                        3'b101: if ($signed(src1) >= $signed(src2)) next_pc = pc + imm;
                        3'b110: if (src1 < src2) next_pc = pc + imm;
                        3'b111: if (src1 >= src2) next_pc = pc + imm;
                    endcase
                end
            7'b0000011: begin // loads
                    imm = {{20{imem_rdata[31]}}, imem_rdata[31:20]};
                    dmem_addr = regs[imem_rdata[19:15]] + imm;
                    alu_res = load_data(dmem_rdata, dmem_addr, funct3);
                    if (imem_rdata[11:7] != 0) begin
                        regs[imem_rdata[11:7]] <= alu_res;
                        debug_wb_rf_we <= 1'b1;
                        debug_wb_rf_waddr <= imem_rdata[11:7];
                        debug_wb_rf_wdata <= alu_res;
                    end
                end
                7'b0100011: begin // stores
                    imm = {{20{imem_rdata[31]}}, imem_rdata[31:25], imem_rdata[11:7]};
                    dmem_addr = regs[imem_rdata[19:15]] + imm;
                    dmem_wdata = src2;
                    dmem_we = store_mask(dmem_addr, funct3);
                    if (dmem_addr == 32'h30000 || dmem_addr == 32'h30004) begin
                        io_buffer_we = 1'b1;
                        io_buffer_data = src2[7:0];
                    end
                end
                7'b0010011: begin // immediate ALU
                    imm = {{20{imem_rdata[31]}}, imem_rdata[31:20]};
                    case (funct3)
                        3'b000: alu_res = regs[imem_rdata[19:15]] + imm;
                        3'b010: alu_res = ($signed(regs[imem_rdata[19:15]]) < $signed(imm)) ? 32'b1 : 32'b0;
                        3'b011: alu_res = (regs[imem_rdata[19:15]] < imm) ? 32'b1 : 32'b0;
                        3'b100: alu_res = regs[imem_rdata[19:15]] ^ imm;
                        3'b110: alu_res = regs[imem_rdata[19:15]] | imm;
                        3'b111: alu_res = regs[imem_rdata[19:15]] & imm;
                        3'b001: alu_res = regs[imem_rdata[19:15]] << imem_rdata[24:20];
                        3'b101: begin
                            if (imem_rdata[30])
                                alu_res = $signed(regs[imem_rdata[19:15]]) >>> imem_rdata[24:20];
                            else
                                alu_res = regs[imem_rdata[19:15]] >> imem_rdata[24:20];
                        end
                    endcase
                    if (imem_rdata[11:7] != 0) begin
                        regs[imem_rdata[11:7]] <= alu_res;
                        debug_wb_rf_we <= 1'b1;
                        debug_wb_rf_waddr <= imem_rdata[11:7];
                        debug_wb_rf_wdata <= alu_res;
                    end
                end
                7'b0110011: begin // register ALU
                    case (funct3)
                        3'b000: alu_res = funct7[5] ? (src1 - src2) : (src1 + src2);
                        3'b001: alu_res = src1 << src2[4:0];
                        3'b010: alu_res = ($signed(src1) < $signed(src2)) ? 32'b1 : 32'b0;
                        3'b011: alu_res = (src1 < src2) ? 32'b1 : 32'b0;
                        3'b100: alu_res = src1 ^ src2;
                        3'b101: alu_res = funct7[5] ? ($signed(src1) >>> src2[4:0]) : (src1 >> src2[4:0]);
                        3'b110: alu_res = src1 | src2;
                        3'b111: alu_res = src1 & src2;
                    endcase
                    if (imem_rdata[11:7] != 0) begin
                        regs[imem_rdata[11:7]] <= alu_res;
                        debug_wb_rf_we <= 1'b1;
                        debug_wb_rf_waddr <= imem_rdata[11:7];
                        debug_wb_rf_wdata <= alu_res;
                    end
                end
            endcase

            regs[0] <= 32'b0;
            debug_wb_pc <= pc;
            pc <= next_pc;
        end
    end
endmodule
