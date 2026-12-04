`timescale 1ns/1ps
module minisoc_reset_ctrl_tb;
    localparam int N = 4;
    logic clk = 0;
    always #0.25 clk = ~clk;
    logic rst_n = 1, enable = 0;
    logic [1:0] div_sel = 0;
    wire sys_clk, locked, rst_sys_n, ready;
    minisoc_pll_mock pll (
        .clk_i(clk), .rst_n_i(rst_n), .pll_enable_i(enable),
        .pll_div_sel_i(div_sel), .sys_clk_o(sys_clk), .pll_locked_o(locked)
    );
    minisoc_reset_ctrl #(.RESET_RELEASE_CYCLES(N)) dut (
        .sys_clk_i(sys_clk), .rst_n_i(rst_n), .pll_locked_i(locked),
        .rst_sys_n_o(rst_sys_n), .sys_ready_o(ready)
    );

    // Segunda instancia: injecao independente de perda de lock,
    // clock parado e reset global com lock mantido.
    logic manual_clk = 0, manual_rst_n = 1, manual_lock = 0;
    wire manual_reset, manual_ready, reset2, ready2;
    minisoc_reset_ctrl #(.RESET_RELEASE_CYCLES(N)) manual_dut (
        .sys_clk_i(manual_clk), .rst_n_i(manual_rst_n),
        .pll_locked_i(manual_lock), .rst_sys_n_o(manual_reset),
        .sys_ready_o(manual_ready)
    );
    minisoc_reset_ctrl #(.RESET_RELEASE_CYCLES(2)) short_dut (
        .sys_clk_i(manual_clk), .rst_n_i(manual_rst_n),
        .pll_locked_i(manual_lock), .rst_sys_n_o(reset2), .sys_ready_o(ready2)
    );

    int checks=0, failures=0, cases=0, passed=0, before_failures;
    int pll_edges=0;
    string case_name;
    task automatic check(input logic ok, input string msg);
        checks++;
        if (ok !== 1'b1) begin
            failures++;
            $display("[FAIL][%0t][%s] %s", $time, case_name, msg);
        end
    endtask
    task automatic begin_case(input string name);
        cases++; case_name=name; before_failures=failures;
        $display("\nTEST %0d: %s", cases, name);
    endtask
    task automatic end_case;
        if (failures==before_failures) begin
            passed++; $display("[PASS] %s", case_name);
        end else $display("[FAIL] %s", case_name);
    endtask

    // Modelo independente: conta bordas efetivas, nao ciclos de clk.
    always @(posedge sys_clk or negedge locked or negedge rst_n) begin
        if (!rst_n || !locked) pll_edges=0;
        else if (pll_edges<N) pll_edges++;
    end
    // Amostragem fora da regiao NBA e das bordas do clock.
    always @(negedge clk) begin
        #0.003;
        if (rst_n === 1'b1) begin
            check(rst_sys_n === (locked && pll_edges>=N),
                  "PLL reset matches reference edge count");
            check(ready === rst_sys_n, "Ready equals released reset");
        end
    end
    always @(posedge sys_clk) begin
        #0.001;
        if (rst_n && locked) begin
            check(rst_sys_n === (pll_edges>=N), "Exact release edge");
        end
    end

    task automatic stop_pll;
        @(negedge clk); #0.010; enable=0;
        #0.002;
        check(rst_sys_n===0 && ready===0, "Asynchronous reset on disable");
        repeat (12) @(negedge clk);
        #0.010;
        check(sys_clk===0 && locked===0, "PLL stopped low");
    endtask
    task automatic start_pll(input logic [1:0] divisor);
        @(negedge clk); #0.010; div_sel=divisor; enable=1;
        // Global watchdog bounds this wait.
        wait(locked===1'b1);
        #0.001;
        check(rst_sys_n===0, "Reset held when lock first arrives");
        wait(ready===1'b1);
        #0.002;
        check(pll_edges==N, "Release after required sys_clk edges");
        repeat (8) @(negedge sys_clk);
        #0.010;
        check(ready===1'b1, "Ready stable while locked");
    endtask
    task automatic manual_edge(input int edge_count);
        #0.251; manual_clk=1;
        #0.002;
        check(manual_reset === (edge_count>=N), "Manual reset edge count");
        check(manual_ready===manual_reset, "Manual ready matches reset");
        check(reset2 === (edge_count>=2), "Two-stage parameter instance");
        check(ready2===reset2, "Two-stage ready matches reset");
        #0.247; manual_clk=0;
    endtask
    task automatic manual_asserted;
        #0.002;
        check(manual_reset===0 && manual_ready===0 && reset2===0 && ready2===0,
              "Both instances reset without a clock edge");
    endtask
    initial begin
        begin_case("Global reset and PLL disabled");
        #0.071; rst_n=0; manual_rst_n=0;
        #1.0;
        check(rst_sys_n===0 && ready===0, "Reset asserted globally");
        manual_asserted();
        @(negedge clk); #0.010; rst_n=1; manual_rst_n=1;
        repeat(12) @(negedge clk);
        #0.010;
        check(rst_sys_n===0 && sys_clk===0, "PLL disabled holds reset");
        end_case();

        for(int d=0; d<4; d++) begin
            begin_case($sformatf("PLL /%0d - lock, release, disable", 1<<d));
            start_pll(2'(d));
            stop_pll();
            end_case();
        end

        begin_case("Lock without clock cannot release reset");
        manual_lock=1;
        #5;
        manual_asserted();
        for(int i=1;i<=N;i++) manual_edge(i);
        end_case();

        begin_case("Loss of lock with clock stopped high");
        #0.251; manual_clk=1;
        #0.100; manual_lock=0;
        manual_asserted();
        #1; manual_clk=0;
        manual_lock=1;
        for(int i=1;i<=N;i++) manual_edge(i);
        end_case();

        begin_case("Interrupted initialization restarts from zero");
        manual_lock=0; manual_asserted(); manual_lock=1;
        manual_edge(1); manual_edge(2);
        manual_lock=0; manual_asserted(); manual_lock=1;
        for(int i=1;i<=N;i++) manual_edge(i);
        end_case();

        begin_case("Global reset with lock maintained and clock stopped");
        manual_rst_n=0; manual_asserted();
        manual_rst_n=1; #2; manual_asserted();
        for(int i=1;i<=N;i++) manual_edge(i);
        end_case();

        begin_case("Repeated PLL acquisition after global reset");
        start_pll(2'b11);
        @(negedge clk); #0.010; rst_n=0;
        #0.002;
        check(rst_sys_n===0 && ready===0, "Global reset while PLL active");
        enable=0;
        #2; rst_n=1;
        start_pll(2'b01); stop_pll();
        end_case();

        $display("\n================================================");
        $display("MINISOC AES - RESET CONTROL VERIFICATION SUMMARY");
        $display("Total test cases : %0d",cases);
        $display("Passed cases     : %0d",passed);
        $display("Failed cases     : %0d",cases-passed);
        $display("Total checks     : %0d",checks);
        $display("Passed checks    : %0d",checks-failures);
        $display("Failed checks    : %0d",failures);
        if(failures==0 && passed==10) begin
            $display("RESET CONTROL VERIFICATION: PASS"); $finish;
        end else $fatal(1,"RESET CONTROL VERIFICATION: FAIL");
    end
    initial begin
        #10000; $fatal(1,"[TIMEOUT] Reset controller watchdog");
    end
endmodule
