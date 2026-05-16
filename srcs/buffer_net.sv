`timescale 1ns / 1ps
`include "config.vh"
module buffer_net #(parameter N = `N)(

    input  logic                          clk,
    input  logic                          rst_n,
    input  logic [`data_width-1:0]        q_in  [0:N-1],   // was a_in (now 1-D sequence)
    input  logic                          q_valid,          // was a_valid
    input  logic [`data_width-1:0]        r_in  [0:N-1],   // was b_in (now 1-D sequence)
    input  logic                          r_valid,          // was b_valid

    output logic signed [`data_width-1:0] a_row     [0:N-1],
    output logic signed [`data_width-1:0] b_col     [0:N-1],
    output logic                          valid_out [0:N-1],
    output logic                          load,
    output logic                          ready
);

    // ── CHANGED: 1-D sequence storage instead of 2-D matrix ──
    logic [`data_width-1:0] q_reg [0:N-1];     // was a_reg [0:N-1][0:N-1]
    logic                   q_loaded;

    logic [`data_width-1:0] r_reg [0:N-1];     // was b_reg [0:N-1][0:N-1]
    logic                   r_loaded;

    // ── UNCHANGED: staggered activation control ──
    logic [$clog2(N)-1:0]   k          [0:N-1];
    logic                   row_active [0:N-1];
    logic [$clog2(N):0]     start_cnt;
    logic [$clog2(N+5):0]   drain_cnt;
    logic                   compute_started;

    assign ready = !q_loaded;

    // ── Load query sequence (simplified: one pulse loads all N bases) ──
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            q_loaded <= 1'b0;
            for (int j = 0; j < N; j++)
                q_reg[j] <= '0;    
        end else if (load) begin
            q_loaded <= 1'b0;
        end else if (q_valid && !q_loaded) begin
            for (int j = 0; j < N; j++)
                q_reg[j] <= q_in[j];
            q_loaded <= 1'b1;
        end
    end

    // ── Load reference sequence ──
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            r_loaded <= 1'b0;
            for (int j = 0; j < N; j++)   
                r_reg[j] <= '0; 
        end else if (load) begin
            r_loaded <= 1'b0;
        end else if (r_valid && !r_loaded) begin
            for (int j = 0; j < N; j++)
                r_reg[j] <= r_in[j];
            r_loaded <= 1'b1;
        end
    end

    // ── UNCHANGED: staggered row activation + done detection ──
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            start_cnt       <= '0;
            compute_started <= 1'b0;
            load            <= 1'b0;
            drain_cnt       <= '0;
            for (int i = 0; i < N; i++) begin
                k[i]          <= 0;
                row_active[i] <= 1'b0;
            end
        end else if (q_loaded && r_loaded && !compute_started && !load) begin
            compute_started <= 1'b1;
            start_cnt       <= '0;
        end else if (compute_started) begin

            for (int i = 0; i < N; i++) begin
                if (start_cnt == i[$clog2(N)-1:0] && !row_active[i]) begin
                    row_active[i] <= 1'b1;
                    k[i]          <= 0;
                end else if (row_active[i]) begin
                    if (k[i] == N-1)
                        row_active[i] <= 1'b0;
                    else
                        k[i] <= k[i] + 1;
                end
            end

            if (start_cnt < N)
                start_cnt <= start_cnt + 1;

            // NEW DRAIN LOGIC:
            if (row_active[N-1] && k[N-1] == N-1 && drain_cnt == 0) begin
                drain_cnt <= 1; // Input is done, start waiting for pipeline to flush
            end else if (drain_cnt > 0) begin
                if (drain_cnt == N + 2) begin // Wait N+2 cycles for wave to reach PE[N-1][N-1]
                    load            <= 1'b1;
                    compute_started <= 1'b0;
                    drain_cnt       <= 0;
                end else begin
                    drain_cnt <= drain_cnt + 1;
                end
            end
        end else
            load <= 1'b0;
    end

    // ── CHANGED: feed constant base instead of cycling through matrix row ──
    always_ff @(posedge clk) begin
        for (int i = 0; i < N; i++) begin
            a_row[i]     <= row_active[i] ? q_reg[i] : '0;   // was a_reg[i][k[i]]
            b_col[i]     <= row_active[i] ? r_reg[i] : '0;   // was b_reg[i][k[i]]
            valid_out[i] <= row_active[i];
        end
    end

endmodule