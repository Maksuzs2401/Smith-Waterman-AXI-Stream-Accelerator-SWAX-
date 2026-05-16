`timescale 1ns / 1ps
`include "config.vh"
module top_wrapper #(parameter N = `N)(
    input  logic                           clk,
    input  logic                           rst_n,
    input  logic [`data_width-1:0]         a_in [0:N-1],      // removed 'signed' (2-bit bases don't need it)
    input  logic                           a_valid,
    input  logic [`data_width-1:0]         b_in [0:N-1],      // removed 'signed'
    input  logic                           b_valid,
    input  logic                           out_ready,
    output logic signed [`score_width-1:0] result [0:N-1],
    output logic                           result_valid,
    output logic                           result_last,
    output logic                           in_ready,
    // ── ADDED: alignment score shortcut ──
    output logic signed [`score_width-1:0] max_score,
    output logic [$clog2(N)-1:0]           max_row,
    output logic [$clog2(N)-1:0]           max_col,
    output logic                           score_valid
);

    // ── internal wires ──
    logic signed [`data_width-1:0]  a_row     [0:N-1];  // was [7:0], now matches data_width
    logic signed [`data_width-1:0]  b_col     [0:N-1];  // was [7:0]
    logic                           valid_out [0:N-1];
    logic                           load;

    logic signed [`score_width-1:0] pe_out    [0:N-1][0:N-1];
    direction_t                     pe_ptr    [0:N-1][0:N-1];  // ADDED

    logic signed [`score_width-1:0] result_buf[0:N-1][0:N-1];
    direction_t                     ptr_buf   [0:N-1][0:N-1];  // ADDED
    logic                           buf_valid;
    logic                           score_clear_sig;

    // ── buffer_net: renamed q_in/r_in/q_valid/r_valid ──
    buffer_net #(.N(N)) buffer_inst (
        .clk(clk), .rst_n(rst_n),
        .q_in(a_in),          // was .a_in
        .q_valid(a_valid),    // was .a_valid
        .r_in(b_in),          // was .b_in
        .r_valid(b_valid),    // was .b_valid
        .a_row(a_row), .b_col(b_col), .valid_out(valid_out),
        .load(load), .ready(in_ready)
    );

    // ── array_PE: renamed pe_score, added pe_ptr, removed score_clear ──
    array_PE #(.N(N)) array_inst (
        .clk(clk), .rst_n(rst_n),
        .a_in(a_row), .b_in(b_col), .valid_in(valid_out),
        .pe_score(pe_out),    // was .pe_out
        .pe_ptr(pe_ptr)       // ADDED
    );

    // ── output_stage: added pe_ptr_in, ptr_out, max_score/row/col ──
    output_stage #(.N(N)) output_inst (
        .clk(clk), .rst_n(rst_n),
        .start(load),
        .pe_out(pe_out),
        .pe_ptr_in(pe_ptr),       // ADDED
        .result(result_buf),
        .ptr_out(ptr_buf),        // ADDED
        .score_clear(score_clear_sig),
        .res_valid(buf_valid),
        .max_score(max_score),    // ADDED
        .max_row(max_row),        // ADDED
        .max_col(max_col)         // ADDED
    );

    assign score_valid = buf_valid;

    // ── array_piso: unchanged ──
    array_PISO #(.N(N)) serial_data (
        .clk(clk), .rst_n(rst_n),
        .in_data(result_buf), .in_valid(buf_valid),
        .out_data(result), .out_valid(result_valid),
        .out_last(result_last), .out_ready(out_ready)
    );

endmodule