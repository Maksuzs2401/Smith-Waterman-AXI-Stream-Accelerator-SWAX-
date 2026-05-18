`timescale 1ns / 1ps
`include "config.vh"

module comp_unit(
    input  logic                           clk,
    input  logic                           rst_n,
    
    input  logic        [`data_width-1:0]  a_in,
    input  logic        [`data_width-1:0]  b_in,
    input  logic                           valid_in,
    input  logic signed [`score_width-1:0] h_left_in,
    input  logic signed [`score_width-1:0] h_top_in,
    input  logic signed [`score_width-1:0] h_diag_in,
    input  logic                           score_clear, 
    output logic signed [`score_width-1:0] score_out,
    output logic        [`data_width-1:0]  a_pass,
    output logic        [`data_width-1:0]  b_pass,
    output logic        [`score_width-1:0] h_diag_pass,
    output direction_t                     ptr_out,
    output logic                           valid_out
    );
    
    direction_t next_ptr;
    logic signed [`score_width-1:0] sub_score;
    logic signed [`score_width-1:0] path_diag, path_up, path_left;
    
    assign sub_score = (a_in == b_in) ? `match:`mismatch; 
    assign path_diag = h_diag_in + sub_score;
    assign path_up   = h_top_in  + `gap;
    assign path_left = h_left_in + `gap;
    
    logic signed [`score_width-1:0] next_h;
    always_comb begin
        
        if(path_diag>=path_up && path_diag>=path_left && path_diag >0)begin
            next_h = path_diag;
            next_ptr = ptr_diag;
        end else if(path_up>=path_left && path_up>0)begin
            next_h = path_up;
            next_ptr = ptr_up;
        end else if(path_left >0)begin
            next_h = path_left;
            next_ptr = ptr_left;
        end else begin 
            next_h = 0;
            next_ptr = ptr_stp;
        end
    end
    
    always_ff @(posedge clk)begin
        if(!rst_n)begin
            score_out <= 0;
            ptr_out <= ptr_stp;
            a_pass <= 0;
            b_pass <= 0;
            h_diag_pass <= 0;
            valid_out <= 1'b0;
        end else begin
            a_pass <= a_in;
            b_pass <= b_in;
            valid_out <= valid_in;
            
            if (score_clear) begin
            score_out   <= '0;
            ptr_out     <= ptr_stp;
            h_diag_pass <= '0;
            end if(valid_in)begin
                score_out <= next_h;
                ptr_out <= next_ptr;
                h_diag_pass <= h_left_in;
            end
        end
    end 
endmodule
