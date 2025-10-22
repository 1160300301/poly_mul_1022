// 256点正向NTT顶层控制器
// 串行架构：使用1个蝶形单元分时复用
// 总延迟：8层 × 128蝶形 × 5周期 = 5120周期
module ntt_forward_256(
    input clk,
    input rst,
    input start,                    // 开始NTT变换
    input [11:0] data_in,          // 输入数据（流式）
    input data_in_valid,           // 输入数据有效
    output reg [11:0] data_out,    // 输出数据（流式）
    output reg data_out_valid,     // 输出数据有效
    output reg ready,              // 准备接收新数据
    output reg done                // NTT变换完成
);

    parameter Q = 3329;
    
    // 状态机定义
    localparam IDLE       = 3'b000;
    localparam LOAD_DATA  = 3'b001;
    localparam NTT_CALC   = 3'b010;
    localparam OUTPUT     = 3'b011;
    localparam DONE_ST    = 3'b100;
    
    reg [2:0] state, next_state;
    
    // 计数器
    reg [7:0] data_counter;        // 数据计数器 (0-255)
    reg [2:0] layer_counter;       // 层计数器 (0-7)
    reg [6:0] butterfly_counter;   // 蝶形计数器 (0-127)
    reg [7:0] output_counter;      // 输出计数器
    
    // 数据存储 - 双端口RAM
    reg [11:0] data_ram [0:255];
    reg [7:0] ram_addr_a, ram_addr_b;
    reg [11:0] ram_data_a, ram_data_b;
    reg ram_we_a, ram_we_b;
    wire [11:0] ram_out_a, ram_out_b;
    
    // 简单的双端口RAM实现
    assign ram_out_a = data_ram[ram_addr_a];
    assign ram_out_b = data_ram[ram_addr_b];
    
    always @(posedge clk) begin
        if (ram_we_a)
            data_ram[ram_addr_a] <= ram_data_a;
        if (ram_we_b)
            data_ram[ram_addr_b] <= ram_data_b;
    end
    
    // 蝶形运算单元接口
    reg butterfly_start;
    wire [11:0] butterfly_out_a, butterfly_out_b;
    wire butterfly_valid;
    reg [11:0] butterfly_in_a, butterfly_in_b;
    wire [11:0] twiddle_factor;
    
    // 旋转因子ROM地址
    reg [9:0] twiddle_addr;
    
    // 实例化蝶形运算单元
    ntt_butterfly butterfly_inst(
        .clk(clk),
        .rst(rst),
        .start(butterfly_start),
        .in_a(butterfly_in_a),
        .in_b(butterfly_in_b),
        .twiddle(twiddle_factor),
        .out_a(butterfly_out_a),
        .out_b(butterfly_out_b),
        .valid(butterfly_valid)
    );
    
    // 实例化旋转因子ROM
    twiddle_rom twiddle_inst(
        .addr(twiddle_addr),
        .twiddle(twiddle_factor)
    );
    
    // 地址生成逻辑
    reg [7:0] addr_a, addr_b;
    
    always @(*) begin
        // 计算当前层的蝶形运算地址
        case (layer_counter)
            3'd0: begin // 第1层：步长=2
                addr_a = {butterfly_counter[5:0], 1'b0};
                addr_b = {butterfly_counter[5:0], 1'b1};
            end
            3'd1: begin // 第2层：步长=4
                addr_a = {butterfly_counter[4:0], 2'b00} + butterfly_counter[6];
                addr_b = {butterfly_counter[4:0], 2'b10} + butterfly_counter[6];
            end
            3'd2: begin // 第3层：步长=8
                addr_a = {butterfly_counter[3:0], 3'b000} + butterfly_counter[6:4];
                addr_b = {butterfly_counter[3:0], 3'b100} + butterfly_counter[6:4];
            end
            3'd3: begin // 第4层：步长=16
                addr_a = {butterfly_counter[2:0], 4'b0000} + butterfly_counter[6:3];
                addr_b = {butterfly_counter[2:0], 4'b1000} + butterfly_counter[6:3];
            end
            3'd4: begin // 第5层：步长=32
                addr_a = {butterfly_counter[1:0], 5'b00000} + butterfly_counter[6:2];
                addr_b = {butterfly_counter[1:0], 5'b10000} + butterfly_counter[6:2];
            end
            3'd5: begin // 第6层：步长=64
                addr_a = {butterfly_counter[0], 6'b000000} + butterfly_counter[6:1];
                addr_b = {butterfly_counter[0], 6'b100000} + butterfly_counter[6:1];
            end
            3'd6: begin // 第7层：步长=128
                addr_a = {7'b0000000} + butterfly_counter[6:0];
                addr_b = {7'b1000000} + butterfly_counter[6:0];
            end
            3'd7: begin // 第8层：步长=256
                addr_a = butterfly_counter[6:0];
                addr_b = butterfly_counter[6:0] + 8'd128;
            end
            default: begin
                addr_a = 0;
                addr_b = 0;
            end
        endcase
    end
    
    // 旋转因子地址计算
    always @(*) begin
        twiddle_addr = {layer_counter, butterfly_counter};
    end
    
    // 状态机时序逻辑
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state <= IDLE;
            data_counter <= 0;
            layer_counter <= 0;
            butterfly_counter <= 0;
            output_counter <= 0;
        end else begin
            state <= next_state;
            
            case (state)
                LOAD_DATA: begin
                    if (data_in_valid && data_counter < 255)
                        data_counter <= data_counter + 1;
                    else if (data_counter == 255)
                        data_counter <= 0;
                end
                
                NTT_CALC: begin
                    if (butterfly_valid) begin
                        if (butterfly_counter == 127) begin
                            butterfly_counter <= 0;
                            if (layer_counter == 7)
                                layer_counter <= 0;
                            else
                                layer_counter <= layer_counter + 1;
                        end else begin
                            butterfly_counter <= butterfly_counter + 1;
                        end
                    end
                end
                
                OUTPUT: begin
                    if (output_counter < 255)
                        output_counter <= output_counter + 1;
                    else
                        output_counter <= 0;
                end
                
                default: begin
                    data_counter <= 0;
                    layer_counter <= 0;
                    butterfly_counter <= 0;
                    output_counter <= 0;
                end
            endcase
        end
    end
    
    // 状态机组合逻辑
    always @(*) begin
        case (state)
            IDLE: begin
                if (start)
                    next_state = LOAD_DATA;
                else
                    next_state = IDLE;
            end
            
            LOAD_DATA: begin
                if (data_counter == 255 && data_in_valid)
                    next_state = NTT_CALC;
                else
                    next_state = LOAD_DATA;
            end
            
            NTT_CALC: begin
                if (layer_counter == 7 && butterfly_counter == 127 && butterfly_valid)
                    next_state = OUTPUT;
                else
                    next_state = NTT_CALC;
            end
            
            OUTPUT: begin
                if (output_counter == 255)
                    next_state = DONE_ST;
                else
                    next_state = OUTPUT;
            end
            
            DONE_ST: begin
                next_state = IDLE;
            end
            
            default: next_state = IDLE;
        endcase
    end
    
    // RAM控制逻辑
    always @(*) begin
        case (state)
            LOAD_DATA: begin
                ram_addr_a = data_counter;
                ram_data_a = data_in;
                ram_we_a = data_in_valid;
                ram_addr_b = 0;
                ram_data_b = 0;
                ram_we_b = 0;
            end
            
            NTT_CALC: begin
                if (butterfly_valid) begin
                    // 写回蝶形运算结果
                    ram_addr_a = addr_a;
                    ram_data_a = butterfly_out_a;
                    ram_we_a = 1;
                    ram_addr_b = addr_b;
                    ram_data_b = butterfly_out_b;
                    ram_we_b = 1;
                end else begin
                    // 读取蝶形运算输入
                    ram_addr_a = addr_a;
                    ram_addr_b = addr_b;
                    ram_we_a = 0;
                    ram_we_b = 0;
                    ram_data_a = 0;
                    ram_data_b = 0;
                end
            end
            
            OUTPUT: begin
                ram_addr_a = output_counter;
                ram_addr_b = 0;
                ram_we_a = 0;
                ram_we_b = 0;
                ram_data_a = 0;
                ram_data_b = 0;
            end
            
            default: begin
                ram_addr_a = 0;
                ram_addr_b = 0;
                ram_we_a = 0;
                ram_we_b = 0;
                ram_data_a = 0;
                ram_data_b = 0;
            end
        endcase
    end
    
    // 蝶形运算控制
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            butterfly_start <= 0;
            butterfly_in_a <= 0;
            butterfly_in_b <= 0;
        end else if (state == NTT_CALC && !butterfly_valid) begin
            butterfly_start <= 1;
            butterfly_in_a <= ram_out_a;
            butterfly_in_b <= ram_out_b;
        end else begin
            butterfly_start <= 0;
        end
    end
    
    // 输出控制
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            data_out <= 0;
            data_out_valid <= 0;
            ready <= 1;
            done <= 0;
        end else begin
            case (state)
                IDLE: begin
                    ready <= 1;
                    done <= 0;
                    data_out_valid <= 0;
                end
                
                LOAD_DATA: begin
                    ready <= 0;
                    data_out_valid <= 0;
                end
                
                OUTPUT: begin
                    data_out <= ram_out_a;
                    data_out_valid <= 1;
                end
                
                DONE_ST: begin
                    done <= 1;
                    data_out_valid <= 0;
                end
                
                default: begin
                    data_out_valid <= 0;
                end
            endcase
        end
    end

endmodule