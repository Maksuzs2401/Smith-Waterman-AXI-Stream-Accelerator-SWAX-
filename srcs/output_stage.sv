`timescale 1ns / 1ps
`include "config.vh"

module output_stage #(parameter N=`N)(
    input logic                        clk,
    input logic                        rst_n,
    input logic                        start,
    input logic signed [`score_width-1:0] pe_out[0:N-1][0:N-1],
    input direction_t                     pe_ptr_in [0:N-1][0:N-1],
    
    output direction_t                    ptr_out[0:N-1][0:N-1],
    output logic signed [`score_width-1:0] result[0:N-1][0:N-1],
    output logic                          res_valid,
    output logic                          score_clear,
    output logic signed [`score_width-1:0] max_score,
    output logic [$clog2(N)-1:0]          max_row,
    output logic [$clog2(N)-1:0]          max_col
);

    // Increased 'done' to N+3 to allow our 3-stage pipeline to flush completely
    localparam done = N+3;
    logic [$clog2(done+1)-1:0] count;
    logic                      counting;
    
    // ==========================================
    // PIPELINE STAGE 1: Row Extraction (The Mux)
    // ==========================================
    logic signed [`score_width-1:0] pipe1_row [0:N-1];
    logic [$clog2(N)-1:0]           pipe1_row_idx;
    logic                           pipe1_valid;

    // ==========================================
    // COMBINATIONAL BINARY TREE
    // ==========================================
    logic signed [`score_width-1:0] stg1_max [0:7]; logic [$clog2(N)-1:0] stg1_col [0:7];
    logic signed [`score_width-1:0] stg2_max [0:3]; logic [$clog2(N)-1:0] stg2_col [0:3];
    logic signed [`score_width-1:0] stg3_max [0:1]; logic [$clog2(N)-1:0] stg3_col [0:1];
    logic signed [`score_width-1:0] tree_max;       logic [$clog2(N)-1:0] tree_max_col;

    always_comb begin
        // Default assignments to prevent latches
        for(int i=0; i<8; i++) begin stg1_max[i] = '0; stg1_col[i] = '0; end
        for(int i=0; i<4; i++) begin stg2_max[i] = '0; stg2_col[i] = '0; end
        for(int i=0; i<2; i++) begin stg3_max[i] = '0; stg3_col[i] = '0; end
        tree_max = '0; tree_max_col = '0;

        // Stage 1: 16 elements down to 8
        for (int i = 0; i < 8; i++) begin
            if (pipe1_row[2*i] > pipe1_row[2*i+1]) begin
                stg1_max[i] = pipe1_row[2*i]; stg1_col[i] = (2*i);
            end else begin
                stg1_max[i] = pipe1_row[2*i+1]; stg1_col[i] = (2*i+1);
            end
        end

        // Stage 2: 8 elements down to 4
        for (int i = 0; i < 4; i++) begin
            if (stg1_max[2*i] > stg1_max[2*i+1]) begin
                stg2_max[i] = stg1_max[2*i]; stg2_col[i] = stg1_col[2*i];
            end else begin
                stg2_max[i] = stg1_max[2*i+1]; stg2_col[i] = stg1_col[2*i+1];
            end
        end

        // Stage 3: 4 elements down to 2
        for (int i = 0; i < 2; i++) begin
            if (stg2_max[2*i] > stg2_max[2*i+1]) begin
                stg3_max[i] = stg2_max[2*i]; stg3_col[i] = stg2_col[2*i];
            end else begin
                stg3_max[i] = stg2_max[2*i+1]; stg3_col[i] = stg2_col[2*i+1];
            end
        end

        // Stage 4: Final 2 down to 1
        if (stg3_max[0] > stg3_max[1]) begin
            tree_max = stg3_max[0]; tree_max_col = stg3_col[0];
        end else begin
            tree_max = stg3_max[1]; tree_max_col = stg3_col[1];
        end
    end

    // ==========================================
    // PIPELINE STAGE 2: Tree Output Latch
    // ==========================================
    logic signed [`score_width-1:0] pipe2_max;
    logic [$clog2(N)-1:0]           pipe2_col;
    logic [$clog2(N)-1:0]           pipe2_row_idx;
    logic                           pipe2_valid;

    // ==========================================
    // PIPELINE STAGE 3: Running Max Calculation
    // ==========================================
    logic signed [`score_width-1:0] running_max;
    logic [$clog2(N)-1:0]           running_row;
    logic [$clog2(N)-1:0]           running_col;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            count       <= '0;
            counting    <= 1'b0;
            res_valid   <= 1'b0;
            score_clear <= 1'b0;
            max_score   <= '0;
            max_row     <= '0;
            max_col     <= '0;
            running_max <= '0;
            running_row <= '0;
            running_col <= '0;
            pipe1_valid <= 1'b0;
            pipe2_valid <= 1'b0;
            for (int j=0; j<N; j++) pipe1_row[j] <= '0;
        end else begin
            score_clear <= 1'b0;
            
            // Start sequence
            if (start && !counting) begin
                counting    <= 1'b1;
                count       <= '0;
                res_valid   <= 1'b0;
                running_max <= '0;
                running_row <= '0;
                running_col <= '0;
                pipe1_valid <= 1'b0;
                pipe2_valid <= 1'b0;
            end
            
            if (counting) begin
                
                // --- PIPELINE STAGE 1: Extract Row ---
                // This separates the massive multiplexer from the binary tree
                if (count < N) begin
                    for (int j = 0; j < N; j++) begin
                        pipe1_row[j] <= pe_out[count][j];
                    end
                    pipe1_row_idx <= count[$clog2(N)-1:0];
                    pipe1_valid   <= 1'b1;
                end else begin
                    pipe1_valid   <= 1'b0;
                end

                // --- PIPELINE STAGE 2: Latch Tree Output ---
                // This separates the binary tree from the running max comparison
                if (pipe1_valid) begin
                    pipe2_max     <= tree_max;
                    pipe2_col     <= tree_max_col;
                    pipe2_row_idx <= pipe1_row_idx;
                    pipe2_valid   <= 1'b1;
                end else begin
                    pipe2_valid   <= 1'b0;
                end

                // --- PIPELINE STAGE 3: Running Max Check ---
                // Compares the safely isolated tree output against the running max
                if (pipe2_valid) begin
                    if (pipe2_max > running_max) begin
                        running_max <= pipe2_max;
                        running_row <= pipe2_row_idx;
                        running_col <= pipe2_col;
                    end
                end

                // --- DONE LOGIC ---
                if (count == done) begin
                    counting    <= 1'b0;
                    res_valid   <= 1'b1;
                    score_clear <= 1'b1;
                    
                    // Latch the matrix out
                    for (int i = 0; i < N; i++) begin
                        for (int j = 0; j < N; j++) begin
                            result[i][j]  <= pe_out[i][j];
                            ptr_out[i][j] <= pe_ptr_in[i][j];
                        end 
                    end
                    
                    max_score <= running_max;
                    max_row   <= running_row;
                    max_col   <= running_col;
                end else begin 
                    count <= count + 1;
                end
            end
        end
    end       
endmodule