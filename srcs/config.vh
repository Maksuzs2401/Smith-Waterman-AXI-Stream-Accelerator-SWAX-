`define N           16
`define data_width  2
`define score_width 8
// Reward and Penalties
`define match       8'sd2
`define mismatch   -8'sd1
`define gap        -8'sd1

`ifndef DIRECTION_T_DEFINED
`define DIRECTION_T_DEFINED
typedef enum logic [1:0] {
    ptr_stp,ptr_diag,ptr_up,ptr_left
    } direction_t;
`endif
