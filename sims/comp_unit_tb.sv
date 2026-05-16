`timescale 1ns / 1ps
`include "config.vh"

// direction_t typedef lives in comp_unit.sv — no redefinition needed here

module comp_unit_tb;

    // ── Clock & reset ──
    localparam CLK_PERIOD = 10;
    logic clk = 0;
    logic rst_n;
    always #(CLK_PERIOD/2) clk = ~clk;

    // ── DUT signals ──
    logic        [`data_width-1:0]  a_in, b_in;
    logic signed [`score_width-1:0] h_left_in, h_top_in, h_diag_in;
    logic signed [`score_width-1:0] score_out;
    logic signed [`score_width-1:0] h_diag_pass;
    logic        [`data_width-1:0]  a_pass, b_pass;
    direction_t                     ptr_out;
    logic                           valid_in;
    logic                           valid_out;

    // ── DUT ──
    comp_unit dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .valid_in   (valid_in),
        .a_in       (a_in),
        .b_in       (b_in),
        .h_left_in  (h_left_in),
        .h_top_in   (h_top_in),
        .h_diag_in  (h_diag_in),
        .score_out  (score_out),
        .a_pass     (a_pass),
        .b_pass     (b_pass),
        .ptr_out    (ptr_out),
        .h_diag_pass(h_diag_pass),
        .valid_out  (valid_out)
    );

    // ── DNA base encoding ──
    localparam logic [1:0] A = 2'b00,
                           C = 2'b01,
                           G = 2'b10,
                           T = 2'b11;

    function automatic string base_str(input logic [1:0] b);
        case (b)
            A: return "A";
            C: return "C";
            G: return "G";
            T: return "T";
        endcase
    endfunction

    function automatic string ptr_str(input direction_t p);
        case (p)
            ptr_stp:  return "STOP";
            ptr_diag: return "DIAG";
            ptr_up:   return "UP  ";
            ptr_left: return "LEFT";
        endcase
    endfunction

    // ── Scorekeeping ──
    int test_num;
    int pass_count;
    int fail_count;

    // ── Loop / scratch variables (module scope for simulator compat) ──
    integer i, j;
    int pt_pass, pt_fail;
    int dp_pass, dp_fail;
    logic signed [`score_width-1:0] saved_score;

    // ── Apply inputs and check after 1 clock ──
    task automatic apply_and_check(
        input logic [1:0]              t_a_in,
        input logic [1:0]              t_b_in,
        input logic signed [`score_width-1:0] t_h_left,
        input logic signed [`score_width-1:0] t_h_top,
        input logic signed [`score_width-1:0] t_h_diag,
        input logic signed [`score_width-1:0] exp_score,
        input direction_t              exp_ptr,
        input string                   test_name
    );
        test_num = test_num + 1;

        // Drive inputs
        a_in      = t_a_in;
        b_in      = t_b_in;
        h_left_in = t_h_left;
        h_top_in  = t_h_top;
        h_diag_in = t_h_diag;

        @(posedge clk);   // inputs sampled
        @(posedge clk);   // outputs available (1-cycle register delay)
        #1;               // small delta for output settle

        // Check score
        if (score_out !== exp_score || ptr_out !== exp_ptr) begin
            $display("FAIL  #%0d  %-40s | a=%s b=%s | H_l=%0d H_t=%0d H_d=%0d | got score=%0d ptr=%s | exp score=%0d ptr=%s",
                test_num, test_name,
                base_str(t_a_in), base_str(t_b_in),
                t_h_left, t_h_top, t_h_diag,
                score_out, ptr_str(ptr_out),
                exp_score, ptr_str(exp_ptr));
            fail_count = fail_count + 1;
        end else begin
            $display("PASS  #%0d  %-40s | score=%0d  ptr=%s",
                test_num, test_name, score_out, ptr_str(ptr_out));
            pass_count = pass_count + 1;
        end

        // Always check passthrough values
        if (a_pass !== t_a_in || b_pass !== t_b_in) begin
            $display("  *** PASSTHROUGH FAIL: a_pass=%b (exp %b)  b_pass=%b (exp %b)",
                a_pass, t_a_in, b_pass, t_b_in);
            fail_count = fail_count + 1;
        end
    endtask

    // ── Main test sequence ──
    initial begin
        $dumpfile("comp_unit_tb.vcd");
        $dumpvars(0, comp_unit_tb);

        // ── Reset ──
        test_num   = 0;
        pass_count = 0;
        fail_count = 0;
        rst_n     = 0;
        valid_in  = 0;
        a_in      = 0;
        b_in      = 0;
        h_left_in = 0;
        h_top_in  = 0;
        h_diag_in = 0;
        repeat (3) @(posedge clk);

        $display("");
        $display("      comp_unit  Standalone Testbench                   ║");
        $display("       match=%0d  mismatch=%0d  gap=%0d                      ║", `match, `mismatch, `gap);
        $display("");

        // ════════════════════════════════════════════
        // GROUP 1:  Reset validation
        // ════════════════════════════════════════════
        $display(" Group 1: Reset behaviour ");

        // Check outputs while STILL in reset (rst_n = 0)
        #1;
        if (score_out !== 0 || ptr_out !== ptr_stp) begin
            $display("FAIL  Reset held: score=%0d ptr=%s (expected 0, STOP)", score_out, ptr_str(ptr_out));
            fail_count = fail_count + 1;
        end else begin
            $display("PASS  Reset held: score=0 ptr=STOP");
            pass_count = pass_count + 1;
        end

        rst_n = 1;
        valid_in = 1;       // ← enable computation after reset
        @(posedge clk);

        // Mid-operation reset
        a_in = A; b_in = A; h_diag_in = 10; h_top_in = 0; h_left_in = 0;
        @(posedge clk);
        rst_n = 0;           // assert reset
        valid_in = 0;
        @(posedge clk);
        #1;
        if (score_out !== 0 || ptr_out !== ptr_stp) begin
            $display("FAIL  Mid-op reset: score=%0d ptr=%s", score_out, ptr_str(ptr_out));
            fail_count = fail_count + 1;
        end else begin
            $display("PASS  Mid-operation reset clears outputs");
            pass_count = pass_count + 1;
        end
        rst_n = 1;
        valid_in = 1;       //  re-enable after reset
        @(posedge clk);

        $display("");

        // ════════════════════════════════════════════
        // GROUP 2:  Zero clamping (all paths ≤ 0 → H=0)
        // ════════════════════════════════════════════
        $display(" Group 2: Zero clamping ");

        // All neighbours = 0, mismatch → diag=-1, up=-1, left=-1 → 0
        apply_and_check(A, C, 0, 0, 0,  0, ptr_stp,
            "All zero + mismatch  clamp to 0");

        // All neighbours = 0, match → diag=0+2=2 > 0 → 2
        apply_and_check(A, A, 0, 0, 0,  2, ptr_diag,
            "All zero + match  diag wins (2)");

        // Negative neighbours, mismatch → all paths negative
        apply_and_check(G, T, -3, -3, -3,  0, ptr_stp,
            "All negative + mismatch  clamp to 0");

        // Negative neighbours, match → diag=-3+2=-1 < 0 → clamp
        apply_and_check(T, T, -3, -3, -3,  0, ptr_stp,
            "All negative + match still clamp to 0");

        $display("");

        // ════════════════════════════════════════════
        // GROUP 3:  Diagonal path dominance
        // ════════════════════════════════════════════
        $display(" Group 3: Diagonal path ");

        // Match: diag=10+2=12, up=0-1=-1, left=0-1=-1 → diag
        apply_and_check(G, G, 0, 0, 10,  12, ptr_diag,
            "Strong diag match");

        // Match with all paths positive, diag still highest
        // diag=8+2=10, up=5-1=4, left=3-1=2 → diag
        apply_and_check(C, C, 3, 5, 8,  10, ptr_diag,
            "Diag wins over positive up and left");

        // Mismatch but diag still wins: diag=10-1=9, up=5-1=4, left=3-1=2
        apply_and_check(A, T, 3, 5, 10,  9, ptr_diag,
            "Diag wins even with mismatch");

        $display("");

        // ════════════════════════════════════════════
        // GROUP 4:  Up path dominance
        // ════════════════════════════════════════════
        $display(" Group 4: Up (deletion) path ");

        // Mismatch: diag=0-1=-1, up=10-1=9, left=0-1=-1 → up
        apply_and_check(A, C, 0, 10, 0,  9, ptr_up,
            "Up wins clearly");

        // diag=2+2=4, up=8-1=7, left=0-1=-1 → up
        apply_and_check(T, T, 0, 8, 2,  7, ptr_up,
            "Up beats diag match");

        // diag=3-1=2, up=6-1=5, left=4-1=3 → up
        apply_and_check(A, G, 4, 6, 3,  5, ptr_up,
            "Up beats both diag mismatch and left");

        $display("");

        // ════════════════════════════════════════════
        // GROUP 5:  Left path dominance
        // ════════════════════════════════════════════
        $display(" Group 5: Left (insertion) path ");

        // Mismatch: diag=0-1=-1, up=0-1=-1, left=10-1=9 → left
        apply_and_check(G, A, 10, 0, 0,  9, ptr_left,
            "Left wins clearly");

        // diag=2+2=4, up=2-1=1, left=8-1=7 → left
        apply_and_check(C, C, 8, 2, 2,  7, ptr_left,
            "Left beats diag match and up");

        // diag=1-1=0, up=1-1=0, left=3-1=2 → left
        apply_and_check(A, T, 3, 1, 1,  2, ptr_left,
            "Left wins, others at boundary");

        $display("");

        // ════════════════════════════════════════════
        // GROUP 6:  Tie-breaking (priority: diag > up > left)
        // ════════════════════════════════════════════
        $display(" Group 6: Tie-breaking priority ");

        // Three-way tie: match diag=3+2=5, up=6-1=5, left=6-1=5 → diag wins
        apply_and_check(A, A, 6, 6, 3,  5, ptr_diag,
            "3-way tie  diag wins");

        // Two-way tie up=left: diag=0-1=-1, up=6-1=5, left=6-1=5 → up wins
        apply_and_check(A, G, 6, 6, 0,  5, ptr_up,
            "Up vs left tie  up wins");

        // Two-way tie diag=up: diag=4+2=6, up=7-1=6, left=0-1=-1 → diag wins
        apply_and_check(T, T, 0, 7, 4,  6, ptr_diag,
            "Diag vs up tie  diag wins");

        // Two-way tie diag=left: diag=3+2=5, up=0-1=-1, left=6-1=5 → diag wins
        apply_and_check(G, G, 6, 0, 3,  5, ptr_diag,
            "Diag vs left tie  diag wins");

        $display("");

        // ════════════════════════════════════════════
        // GROUP 7:  Boundary score values
        // ════════════════════════════════════════════
        $display(" Group 7: Score edge cases ");

        // Maximum positive accumulation: diag=125+2=127 (near max signed 8-bit)
        apply_and_check(A, A, 0, 0, 125,  127, ptr_diag,
            "Near max 8-bit signed (127)");

        // Score exactly 1 (minimum positive)
        // Mismatch: diag=2-1=1, up=0-1=-1, left=0-1=-1 → 1
        apply_and_check(C, T, 0, 0, 2,  1, ptr_diag,
            "Score = 1 (minimum positive)");

        // All paths exactly 0: diag=1+(-1)=0, up=1+(-1)=0, left=1+(-1)=0 → clamp
        apply_and_check(A, G, 1, 1, 1,  0, ptr_stp,
            "All paths = 0  clamp, STOP");

        // Diag just barely positive: diag=0+2=2, up=0-1=-1, left=0-1=-1
        apply_and_check(T, T, 0, 0, 0,  2, ptr_diag,
            "Diag barely positive from match");

        $display("");

        // ════════════════════════════════════════════
        // GROUP 8:  All 4 base combinations (match)
        // ════════════════════════════════════════════
        $display(" Group 8: All base match combinations ");

        apply_and_check(A, A, 0, 0, 5,   7, ptr_diag, "A==A match");
        apply_and_check(C, C, 0, 0, 5,   7, ptr_diag, "C==C match");
        apply_and_check(G, G, 0, 0, 5,   7, ptr_diag, "G==G match");
        apply_and_check(T, T, 0, 0, 5,   7, ptr_diag, "T==T match");

        $display("");

        // ════════════════════════════════════════════
        // GROUP 9:  All 4 base mismatch pairs (sample)
        // ════════════════════════════════════════════
        $display(" Group 9: Base mismatch combinations ");

        // diag=5-1=4, up=0-1=-1, left=0-1=-1 → 4
        apply_and_check(A, C, 0, 0, 5,   4, ptr_diag, "A!=C mismatch");
        apply_and_check(A, G, 0, 0, 5,   4, ptr_diag, "A!=G mismatch");
        apply_and_check(A, T, 0, 0, 5,   4, ptr_diag, "A!=T mismatch");
        apply_and_check(C, G, 0, 0, 5,   4, ptr_diag, "C!=G mismatch");
        apply_and_check(C, T, 0, 0, 5,   4, ptr_diag, "C!=T mismatch");
        apply_and_check(G, T, 0, 0, 5,   4, ptr_diag, "G!=T mismatch");

        $display("");

        // ════════════════════════════════════════════
        // GROUP 10: Multi-cycle sequence (simulated wavefront)
        // ════════════════════════════════════════════
        $display(" Group 10: Sequential wavefront (A-C-G vs A-C-G) ");

        // Simulating what PE(0,0) then PE(0,1) then PE(0,2) would see
        // if query = ACG and ref = ACG, with left-edge H=0

        // Step 1: PE(0,0): q=A, r=A, all H=0 → match → score=2
        apply_and_check(A, A, 0, 0, 0,  2, ptr_diag,
            "Wavefront step 1: PE(0,0) A==A");

        // Step 2: PE(0,1): q=A, r=C, h_left=2 (from PE(0,0)), h_top=0, h_diag=0
        // diag=0-1=-1, up=0-1=-1, left=2-1=1 → left=1
        apply_and_check(A, C, 2, 0, 0,  1, ptr_left,
            "Wavefront step 2: PE(0,1) A!=C, h_left=2");

        // Step 3: PE(1,0): q=C, r=A, h_left=0, h_top=2 (from PE(0,0)), h_diag=0
        // diag=0-1=-1, up=2-1=1, left=0-1=-1 → up=1
        apply_and_check(C, A, 0, 2, 0,  1, ptr_up,
            "Wavefront step 3: PE(1,0) C!=A, h_top=2");

        // Step 4: PE(1,1): q=C, r=C, h_left=1, h_top=1, h_diag=2
        // diag=2+2=4, up=1-1=0, left=1-1=0 → diag=4
        apply_and_check(C, C, 1, 1, 2,  4, ptr_diag,
            "Wavefront step 4: PE(1,1) C==C, h_diag=2");

        // Step 5: PE(2,2): q=G, r=G, h_left=?, h_top=?, h_diag=4 (from PE(1,1))
        // Let's say h_left=1, h_top=1, diag=4+2=6 → diag=6
        apply_and_check(G, G, 1, 1, 4,  6, ptr_diag,
            "Wavefront step 5: PE(2,2) G==G, h_diag=4");

        $display("");

        // ════════════════════════════════════════════
        // GROUP 11: Passthrough integrity under varying inputs
        // ════════════════════════════════════════════
        $display(" Group 11: Passthrough a_pass / b_pass ");

        // Cycle through all 16 base pair combos, confirm passthrough
        pt_pass = 0;
        pt_fail = 0;
        for (i = 0; i < 4; i++) begin
            for (j = 0; j < 4; j++) begin
                a_in = i[1:0];
                b_in = j[1:0];
                h_left_in = 0; h_top_in = 0; h_diag_in = 0;
                @(posedge clk);
                @(posedge clk);
                #1;
                if (a_pass !== i[1:0] || b_pass !== j[1:0])
                    pt_fail = pt_fail + 1;
                else
                    pt_pass = pt_pass + 1;
            end
        end
        if (pt_fail == 0) begin
            $display("PASS  All 16 base-pair passthroughs correct");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL  %0d/16 passthrough failures", pt_fail);
            fail_count = fail_count + 1;
        end

        $display("");

        // ════════════════════════════════════════════
        // GROUP 12: valid_in gating
        // ════════════════════════════════════════════
        $display(" Group 12: valid_in gating ");

        // First, do a normal computation to set score_out to a known value
        valid_in = 1;
        a_in = A; b_in = A; h_left_in = 0; h_top_in = 0; h_diag_in = 5;
        @(posedge clk); @(posedge clk); #1;
        saved_score = score_out;  // should be 7

        // Now deassert valid_in and drive different inputs
        valid_in = 0;
        a_in = G; b_in = G; h_left_in = 0; h_top_in = 0; h_diag_in = 50;
        @(posedge clk); @(posedge clk); #1;

        if (score_out === saved_score) begin
            $display("PASS  valid_in=0 holds score at %0d (not updated to 52)", saved_score);
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL  valid_in=0: score changed to %0d (expected held at %0d)", score_out, saved_score);
            fail_count = fail_count + 1;
        end

        // Re-enable valid_in, confirm PE resumes
        valid_in = 1;
        a_in = T; b_in = T; h_left_in = 0; h_top_in = 0; h_diag_in = 3;
        @(posedge clk); @(posedge clk); #1;

        if (score_out === 8'sd5) begin
            $display("PASS  valid_in=1 resumes: score=%0d (3+2=5)", score_out);
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL  valid_in=1 resume: score=%0d (expected 5)", score_out);
            fail_count = fail_count + 1;
        end

        $display("");

        // ════════════════════════════════════════════
        // GROUP 13: h_diag_pass verification
        // ════════════════════════════════════════════
        $display(" Group 13: h_diag_pass (diagonal relay) ");

        dp_pass = 0;
        dp_fail = 0;

        // Test with several h_left_in values
        for (i = 0; i < 8; i++) begin
            valid_in  = 1;
            a_in      = A;
            b_in      = C;
            h_left_in = i[`score_width-1:0];
            h_top_in  = 0;
            h_diag_in = 0;
            @(posedge clk);
            @(posedge clk);
            #1;
            if (h_diag_pass === i[`score_width-1:0])
                dp_pass = dp_pass + 1;
            else begin
                $display("  h_left_in=%0d -> h_diag_pass=%0d (expected %0d)", i, h_diag_pass, i);
                dp_fail = dp_fail + 1;
            end
        end

        if (dp_fail == 0) begin
            $display("PASS  h_diag_pass correctly relays h_left_in (8/8 values)");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL  h_diag_pass: %0d/8 mismatches", dp_fail);
            fail_count = fail_count + 1;
        end

        $display("");

        // ════════════════════════════════════════════
        // GROUP 14: valid_out propagation
        // ════════════════════════════════════════════
        $display(" Group 14: valid_out follows valid_in ");

        valid_in = 1;
        a_in = A; b_in = A; h_left_in = 0; h_top_in = 0; h_diag_in = 0;
        @(posedge clk); @(posedge clk); #1;
        if (valid_out === 1'b1) begin
            $display("PASS  valid_in=1 -> valid_out=1");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL  valid_in=1 -> valid_out=%b (expected 1)", valid_out);
            fail_count = fail_count + 1;
        end

        valid_in = 0;
        @(posedge clk); @(posedge clk); #1;
        if (valid_out === 1'b0) begin
            $display("PASS  valid_in=0 -> valid_out=0");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL  valid_in=0 -> valid_out=%b (expected 0)", valid_out);
            fail_count = fail_count + 1;
        end

        valid_in = 1;  // restore for any subsequent tests

        $display("");

        // ════════════════════════════════════════════
        //  Summary
        // ════════════════════════════════════════════
        if (fail_count == 0)
            $display("   ALL %0d TESTS PASSED", pass_count);
        else
            $display("   %0d PASSED,  %0d FAILED", pass_count, fail_count);
        $display("");

        $finish;
    end

endmodule