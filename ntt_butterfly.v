// NTT蝶形运算单元
// 实现基本的蝶形运算：
// out_a = in_a + twiddle * in_b
// out_b = in_a - twiddle * in_b
module ntt_butterfly(
    input clk,
    input rst,
    input start,                    // 开始信号
    input [11:0] in_a,             // 输入A
    input [11:0] in_b,             // 输入B  
    input [11:0] twiddle,          // 旋转因子
    output reg [11:0] out_a,       // 输出A
    output reg [11:0] out_b,       // 输出B
    output reg valid               // 输出有效信号
);

    parameter Q = 3329;
    
    // 状态机
    localparam IDLE = 2'b00;
    localparam CALC = 2'b01;
    localparam DONE = 2'b10;
    
    reg [1:0] state, next_state;
    reg [2:0] counter;
    
    // 中间信号
    reg [11:0] a_reg, b_reg, tw_reg;
    wire [11:0] mul_result;
    wire [11:0] add_result, sub_result;
    reg mul_start;
    
    // 实例化模乘法器
    mod_mul mul_inst(
        .clk(clk),
        .rst(rst),
        .a(b_reg),
        .b(tw_reg),
        .result(mul_result)
    );
    
    // 实例化模加法器
    mod_add add_inst(
        .a(a_reg),
        .b(mul_result),
        .result(add_result)
    );
    
    // 实例化模减法器
    mod_sub sub_inst(
        .a(a_reg),
        .b(mul_result),
        .result(sub_result)
    );
    
    // 状态机时序逻辑
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state <= IDLE;
            counter <= 0;
        end else begin
            state <= next_state;
            if (state == CALC)
                counter <= counter + 1;
            else
                counter <= 0;
        end
    end
    
    // 状态机组合逻辑
    always @(*) begin
        case (state)
            IDLE: begin
                if (start)
                    next_state = CALC;
                else
                    next_state = IDLE;
            end
            CALC: begin
                if (counter == 3'd4)  // 乘法器需要3个周期，加上1个周期缓冲
                    next_state = DONE;
                else
                    next_state = CALC;
            end
            DONE: begin
                next_state = IDLE;
            end
            default: next_state = IDLE;
        endcase
    end
    
    // 输入寄存器
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            a_reg <= 0;
            b_reg <= 0;
            tw_reg <= 0;
        end else if (start && state == IDLE) begin
            a_reg <= in_a;
            b_reg <= in_b;
            tw_reg <= twiddle;
        end
    end
    
    // 输出逻辑
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            out_a <= 0;
            out_b <= 0;
            valid <= 0;
        end else if (state == DONE) begin
            out_a <= add_result;
            out_b <= sub_result;
            valid <= 1;
        end else begin
            valid <= 0;
        end
    end

endmodule