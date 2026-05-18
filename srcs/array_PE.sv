`timescale 1ns / 1ps
`include "config.vh"
module array_PE #(parameter N = `N)(
    input logic                            clk,
    input logic                            rst_n,
    
    input  logic signed [`data_width-1:0]  a_in     [0:N-1],
    input  logic signed [`data_width-1:0]  b_in     [0:N-1],
    input  logic                           valid_in [0:N-1],
    input  logic                           score_clear,
    output logic signed [`score_width-1:0] pe_score[0:N-1][0:N-1],
    output direction_t                     pe_ptr  [0:N-1][0:N-1]
     );
    
    logic signed [`data_width-1:0]         a_wire [0:N-1][0:N];
    logic signed [`data_width-1:0]         b_wire [0:N][0:N-1];
    logic                                  v_wire [0:N-1][0:N];
    
    logic signed [`score_width-1:0]   H_left    [0:N-1][0:N];     // H flowing RIGHT  (h_left)
    logic signed [`score_width-1:0]   H_top    [0:N][0:N-1];     // H flowing DOWN    (h_top)
    logic signed [`score_width-1:0]   H_diag    [0:N][0:N-1];     // H_diag flowing DOWN
    
    genvar i,j;
    generate
        for(i=0;i<N;i++)begin : edge_connect
            assign a_wire[i][0] = a_in[i];    // left edge row i
            assign H_left[i][0] = '0;
            assign b_wire[0][i] = b_in[i];    // top edge col i
            assign H_top[0][i]  = '0;
            assign H_diag[0][i] = '0; 
            assign v_wire[i][0] = valid_in[i];
        end
    endgenerate
    
    generate 
        for(i=0;i<N;i++)begin : row
            for(j=0;j<N;j++) begin : col
                comp_unit pe_inst(
                    .clk(clk),.rst_n(rst_n),
                    .valid_in(v_wire[i][j]),
                    .score_clear(score_clear),
                    .a_in(a_wire[i][j]),
                    .a_pass(a_wire[i][j+1]),
                    .b_in(b_wire[i][j]),
                    .b_pass(b_wire[i+1][j]),
                    
                    .h_left_in  (H_left[i][j]),            // from left neighbor
                    .h_top_in   (H_top[i][j]),            // from above neighbor
                    .h_diag_in  (H_diag[i][j]),            // from above (diagonal trick)
                    .h_diag_pass(H_diag[i+1][j]),
                    .score_out(pe_score[i][j]),
                    .valid_out(v_wire[i][j+1]),
                    .ptr_out  (pe_ptr[i][j])
                );
                
                assign H_left[i][j+1] = pe_score[i][j];   // -> right neighbor
                assign H_top[i+1][j] = pe_score[i][j];   // below neighbor
            end
        end
     endgenerate     
        
endmodule
