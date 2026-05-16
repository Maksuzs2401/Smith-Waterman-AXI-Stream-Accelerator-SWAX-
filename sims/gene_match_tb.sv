`timescale 1ns / 1ps
`include "config.vh"

module gene_match_tb;

    localparam N   = `N;
    localparam CLK = 10;

    // ── Updated to match your parameter names ──
    localparam saxis_data_width = 64;
    localparam maxis_data_width = 128;

    // ── Clock & reset ──
    logic clk = 0;
    logic rst_n;
    always #(CLK/2) clk = ~clk;

    // ── AXI-Stream DUT signals ──
    logic                              s_axis_tvalid;
    logic [saxis_data_width-1:0]       s_axis_tdata;
    logic                              s_axis_tlast;
    logic                              s_axis_tready;

    logic [maxis_data_width-1:0]       m_axis_tdata;
    logic                              m_axis_tvalid;
    logic                              m_axis_tlast;
    logic                              m_axis_tready;

    logic signed [`score_width-1:0]    max_score;
    logic [$clog2(N)-1:0]              max_row;
    logic [$clog2(N)-1:0]              max_col;
    logic                              score_valid;

    // ── DUT Instantiation (using your parameter names) ──
    axi_wrapp #(
        .N(N),
        .saxis_data_width(saxis_data_width),
        .maxis_data_width(maxis_data_width)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tdata(s_axis_tdata),
        .s_axis_tlast(s_axis_tlast),
        .s_axis_tready(s_axis_tready),
        .m_axis_tdata(m_axis_tdata),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tlast(m_axis_tlast),
        .m_axis_tready(m_axis_tready),
        .max_score(max_score),
        .max_row(max_row),
        .max_col(max_col),
        .score_valid(score_valid)
    );

    // ── DNA encoding ──
    localparam logic [1:0] A = 2'b00, C = 2'b01, G = 2'b10, T = 2'b11;

    function automatic logic [1:0] char_to_base(input byte c);
        case (c)
            "A", "a": return A;
            "C", "c": return C;
            "G", "g": return G;
            "T", "t": return T;
            default:  return 2'b00;
        endcase
    endfunction

    function automatic string base_to_char(input logic [1:0] b);
        case (b)
            A: return "A";
            C: return "C";
            G: return "G";
            T: return "T";
        endcase
    endfunction

    function automatic string ptr_to_str(input direction_t p);
        case (p)
            ptr_diag: return "\\";
            ptr_up:   return "|";
            ptr_left: return "-";
            ptr_stp:  return "o";
        endcase
    endfunction

    // ── Storage for test parameters ──
    integer pass_count, fail_count;

    // ── Captured serialized output ──
    logic signed [`score_width-1:0] captured [0:N-1][0:N-1];
    integer cap_row;

    // ───────────────────────────────────────────────────
    // TASK: load sequences and run one alignment
    // ───────────────────────────────────────────────────
    task automatic run_alignment(
        input string q_str,
        input string r_str,
        input integer exp_score,     
        input bit     print_matrix
    );
        integer q_len, r_len, i;
        logic [1:0] base_val;

        // ── FLUSH PIPELINE: Prevent ghost scores between runs ──
        rst_n = 0;
        repeat(2) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);
        
        // >>> THE FIX: Stepping 1ns off the clock edge to prevent race conditions <<<
        #1; 

        q_len = q_str.len();
        r_len = r_str.len();

        $display("");
        $display("  Query (%0d):  %s", q_len, q_str);
        $display("  Ref   (%0d):  %s", r_len, r_str);

        // ── Pack AXI Data Bus ──
        s_axis_tdata = '0;
        
        // Lower 32 bits: Query
        for (i = 0; i < N; i++) begin
            base_val = (i < q_len) ? char_to_base(q_str.getc(i)) : 2'b00; // Pad with A
            s_axis_tdata[i*2 +: 2] = base_val;
        end

        // Upper 32 bits: Reference
        for (i = 0; i < N; i++) begin
            base_val = (i < r_len) ? char_to_base(r_str.getc(i)) : 2'b01; // Pad with C
            s_axis_tdata[32 + i*2 +: 2] = base_val;
        end

        // ── AXI Handshake: Send Data ──
        s_axis_tvalid = 1;
        s_axis_tlast  = 1; // Assuming 1 tile per transfer for now
        
        // Wait for slave to be ready
        wait(s_axis_tready);
        @(posedge clk); #1;
        
        s_axis_tvalid = 0;
        s_axis_tlast  = 0;

        // ── Wait for alignment score ──
        wait(score_valid);
        @(posedge clk); #1;

        $display("");
        $display("  Alignment score = %0d", max_score);
        $display("  Position        = (%0d, %0d)", max_row, max_col);

        // ── Check expected score ──
        if (exp_score >= 0) begin
            if (max_score == exp_score) begin
                $display("  Result: PASS (expected %0d)", exp_score);
                pass_count = pass_count + 1;
            end else begin
                $display("  Result: FAIL (expected %0d, got %0d)", exp_score, max_score);
                fail_count = fail_count + 1;
            end
        end

        // ── AXI Handshake: Capture Matrix from PISO ──
        m_axis_tready = 1;
        cap_row   = 0;
        while (cap_row < N) begin
            @(posedge clk);
            #1;
            if (m_axis_tvalid) begin
                for (i = 0; i < N; i++) begin
                    captured[cap_row][i] = m_axis_tdata[i*8 +: 8];
                end
                cap_row = cap_row + 1;
                if (m_axis_tlast) cap_row = N;  // done
            end
        end
        m_axis_tready = 0;

        // ── Print H matrix ──
        if (print_matrix) begin
            $display("");
            $display("  H-matrix (%0d x %0d):", q_len, r_len);
            $write("         ");
            for (i = 0; i < r_len; i++)
                $write("  %s  ", base_to_char(s_axis_tdata[32 + i*2 +: 2]));
            $display("");

            for (int r = 0; r < q_len; r++) begin
                $write("    %s  [", base_to_char(s_axis_tdata[r*2 +: 2]));
                for (int c = 0; c < r_len; c++)
                    $write(" %3d", captured[r][c]);
                $write(" ]");
                $display("");
            end
        end

        // ── Print traceback path (from max position back to 0) ──
        if (print_matrix) begin
            $display("");
            $write("  Traceback: (%0d,%0d)", max_row, max_col);
            begin
                integer tr, tc;
                direction_t ptr;
                tr = max_row;
                tc = max_col;
                while (tr >= 0 && tc >= 0) begin
                    ptr = dut.top_layer.output_inst.ptr_out[tr][tc];
                    if (ptr == ptr_stp) begin
                        $write(" -> STOP");
                        tr = -1; // exit
                    end else if (ptr == ptr_diag) begin
                        tr = tr - 1;
                        tc = tc - 1;
                        if (tr >= 0 && tc >= 0)
                            $write(" -> (%0d,%0d)", tr, tc);
                    end else if (ptr == ptr_up) begin
                        tr = tr - 1;
                        if (tr >= 0)
                            $write(" -> (%0d,%0d)", tr, tc);
                    end else if (ptr == ptr_left) begin
                        tc = tc - 1;
                        if (tc >= 0)
                            $write(" -> (%0d,%0d)", tr, tc);
                    end else begin
                        tr = -1; // safety exit
                    end
                end
                $display("");
            end
        end

        repeat (3) @(posedge clk);
    endtask

    // ───────────────────────────────────────────────────
    // MAIN TEST SEQUENCE
    // ───────────────────────────────────────────────────
    initial begin
        $dumpfile("gene_match_tb.vcd");
        $dumpvars(0, gene_match_tb);

        pass_count = 0;
        fail_count = 0;
        rst_n      = 0;
        
        s_axis_tvalid = 0;
        s_axis_tdata  = '0;
        s_axis_tlast  = 0;
        m_axis_tready = 0;

        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (3) @(posedge clk);

        $display("");
        $display("================================================================");
        $display("  Smith-Waterman End-to-End Testbench (AXI-STREAM INTERFACE)");
        $display("  Array size: %0d x %0d", N, N);
        $display("  Scoring: match=%0d  mismatch=%0d  gap=%0d", `match, `mismatch, `gap);
        $display("================================================================");

        $display("");
        $display("── Test 1: Perfect match ──");
        run_alignment("ACGT", "ACGT", 8, 1);

        $display("");
        $display("── Test 2: Single mismatch ──");
        run_alignment("ACGT", "ACAT", 5, 1);

        $display("");
        $display("── Test 3: No match ──");
        run_alignment("AAAA", "TTTT", 0, 1);

        $display("");
        $display("── Test 4: Local alignment (ACG embedded) ──");
        run_alignment("TTACGTTT", "GGACGGGG", 6, 1);

        $display("");
        $display("── Test 5: 8-base perfect match ──");
        run_alignment("ACGTACGT", "ACGTACGT", 16, 1);

        $display("");
        $display("── Test 6: Gap alignment ──");
        run_alignment("ACGT", "ACAGT", -1, 1);

        $display("");
        $display("── Test 7: Full 16-base match ──");
        run_alignment("ACGTACGTACGTACGT", "ACGTACGTACGTACGT", 32, 0);

        $display("");
        $display("── Test 8: Back-to-back ──");
        run_alignment("GGCC", "GGCC", 8, 0);
        run_alignment("AATT", "AATT", 8, 0);

        $display("");
        $display("================================================================");
        if (fail_count == 0)
            $display("  ALL %0d TESTS PASSED", pass_count);
        else
            $display("  %0d PASSED,  %0d FAILED", pass_count, fail_count);
        $display("================================================================");
        $display("");

        $finish;
    end

    // ── Timeout guard ──
    initial begin
        #500000;
        $display("TIMEOUT at %0t", $time);
        $finish;
    end

endmodule