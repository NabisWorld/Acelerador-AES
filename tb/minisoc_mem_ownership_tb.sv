`timescale 1ns/1ps

// Semana 7 - Testbench autochecking do ownership com acesso direto.
// Verifica o contrato local; nao prova a latencia SPI->ownership do top.
// A interface externa nao possui backpressure. O mestre encerra
// acessos antes da troca e aguarda a concessao antes de retoma-los.
module minisoc_mem_ownership_tb;
    localparam real CLK_PERIOD = 0.5;
    localparam real MEM_PERIOD = 5.0;
    logic clk_i=0, rst_n_i=1, mem_sel_aes_i=0;
    logic mem_clk_i=0, sys_clk_i=0;
    logic sys_enable=0;
    logic sys_clk_available_i=0;
    real sys_period=0.5;
    logic [9:0] ext_addr_i=0, aes_addr_i=0;
    logic [31:0] ext_wdata_i=0, aes_wdata_i=0;
    logic ext_wr_en_i=0, aes_wr_en_i=0;
    logic [31:0] ext_rdata_o, aes_rdata_o;
    logic aes_grant_o, ext_grant_o, ownership_busy_o;
    int total_cases=0, passed_cases=0, failed_cases=0;
    int total_checks=0, passed_checks=0, failed_checks=0;
    int case_failures, case_checks;
    int ext_accesses=0, aes_accesses=0;
    int ext_writes=0, aes_writes=0;
    string case_name="Initialization";
    logic [31:0] model [0:1023];
    bit initialized [0:1023];
    realtime last_ext_edge=-100.0, last_aes_edge=-100.0;
    realtime last_ram_rise=-100.0;
    bit check_clock_width=0;
    bit last_ram_owner;
    realtime last_ext_fall=-100.0, last_aes_fall=-100.0;
    realtime last_ram_fall=-100.0;

    minisoc_mem_ownership dut (.*);
    always #(CLK_PERIOD/2.0) clk_i=~clk_i;
    initial begin
        #0.125;
        forever begin
            wait(sys_enable);
            #(sys_period/2.0);
            if (sys_enable) begin
                sys_clk_i=1;
                #(sys_period/2.0);
                sys_clk_i=0;
            end
        end
    end
    initial begin
        #100_000;
        $fatal(1,"[TIMEOUT] Global watchdog");
    end

    task automatic check(input logic ok, input string msg);
        total_checks++;
        if (ok === 1'b1) passed_checks++;
        else begin
            failed_checks++;
            $display("[FAIL][%0t][%s] %s",$time,case_name,msg);
        end
    endtask
    task automatic begin_case(input string name);
        total_cases++;
        case_name=name;
        case_failures=failed_checks;
        case_checks=total_checks;
        $display("\n========================================");
        $display("TEST %0d: %s",total_cases,name);
        $display("========================================");
    endtask
    task automatic end_case;
        if (failed_checks==case_failures && total_checks>case_checks) begin
            passed_cases++;
            $display("[PASS] %s - %0d checks",case_name,total_checks-case_checks);
        end else begin
            failed_cases++;
            $display("[FAIL] %s - %0d failed checks",case_name,failed_checks-case_failures);
        end
    endtask

    // Monitores de exclusao mutua e bordas do clock fisico (RTL).
    always @(negedge clk_i) begin
        #0.002;
        if (rst_n_i && dut.ref_rst_n)
            check(!(ext_grant_o && aes_grant_o),"Mutual exclusion");
    end
    always @(posedge mem_clk_i) last_ext_edge=$realtime;
    always @(negedge mem_clk_i) last_ext_fall=$realtime;
    always @(negedge sys_clk_i) last_aes_fall=$realtime;
    // Verifica troca de rota no intervalo em que ambos os gates estao fechados.
    always @(dut.route_aes_q) begin
        if (rst_n_i && check_clock_width) begin
            check(dut.ram_ext_clk===0 && dut.ram_aes_clk===0,
                  "Route changes with both gated clocks low");
            check(dut.ext_gate_q===0 && dut.aes_gate_q===0,
                  "Break-before-make: both gates closed at route change");
        end
    end
    always @(dut.ext_gate_q or dut.aes_gate_q) begin
        if (rst_n_i && check_clock_width)
            check(!(dut.ext_gate_q && dut.aes_gate_q),"Gate mutual exclusion");
    end
    always @(posedge sys_clk_i) last_aes_edge=$realtime;
    always @(posedge dut.u_memory.ram_clk) begin : ram_monitor
        bit selected_aes;
        logic [9:0] addr;
        logic [31:0] data;
        logic we;
        // Captura o que a SRAM ve antes das atribuicoes NBA.
        selected_aes=dut.route_aes_q;
        addr=dut.u_memory.ram_addr;
        data=dut.u_memory.ram_wdata;
        we=dut.u_memory.ram_wr_en;
        last_ram_rise=$realtime;
        last_ram_owner=selected_aes;
        if (rst_n_i) begin
            #0.001;
            if (selected_aes) begin
                aes_accesses++;
                check(last_aes_edge==last_ram_rise,"RAM edge originates from sys_clk");
                if (we) begin
                    aes_writes++;
                    check(aes_grant_o,"AES write requires grant");
                end
            end else begin
                ext_accesses++;
                check(last_ext_edge==last_ram_rise,"RAM edge coincides with raw mem_clk rising edge");
                check(!aes_grant_o,"External access excludes AES grant");
                if (we) ext_writes++;
            end
            check(!$isunknown({addr,we}),"Known address and write enable");
            if (we) check(!$isunknown(data),"Known write data");
        end
    end
    always @(negedge dut.u_memory.ram_clk) begin
        if (check_clock_width && rst_n_i && last_ram_rise>=0.0) begin
            last_ram_fall=$realtime;
            #0.001;
            check(last_ram_owner ? (last_aes_fall==last_ram_fall) :
                                   (last_ext_fall==last_ram_fall),
                  "RAM falling edge coincides with source falling edge");
            check((last_ram_fall-last_ram_rise) >=
                  (last_ram_owner ? sys_period/2.0-0.001 : MEM_PERIOD/2.0-0.001),
                  "No truncated RAM high pulse in normal switching");
        end
    end

    task automatic wait_owner(input bit aes);
        for(int i=0;i<4000;i++) begin
            @(negedge clk_i); #0.003;
            if (!ownership_busy_o && (aes ? (aes_grant_o && !ext_grant_o) :
                                           (ext_grant_o && !aes_grant_o))) return;
        end
        $fatal(1,"[TIMEOUT] Owner=%0d state=%0d",aes,dut.state_q);
    endtask
    task automatic request_owner(input bit aes);
        @(negedge clk_i); #0.013;
        mem_sel_aes_i=aes;
    endtask
    task automatic set_owner(input bit aes);
        request_owner(aes);
        wait_owner(aes);
    endtask
    task automatic start_sys(input real period);
        sys_clk_available_i=0;
        sys_enable=0;
        #8.0;
        check(sys_clk_i===0,"Stopped sys_clk is low");
        sys_period=period;
        sys_enable=1;
        @(posedge sys_clk_i);
        @(negedge clk_i); #0.013;
        sys_clk_available_i=1;
    endtask
    task automatic stop_sys;
        sys_clk_available_i=0;
        sys_enable=0;
        #8.0;
        check(sys_clk_i===0,"Stopped sys_clk is low");
    endtask
    task automatic reset_dut;
        check_clock_width=0;
        mem_clk_i=0;
        ext_wr_en_i=0; aes_wr_en_i=0;
        mem_sel_aes_i=0;
        @(negedge clk_i); #0.017;
        rst_n_i=0;
        #10.0;
        check(!aes_grant_o && !ext_grant_o,"No grants during reset");
        rst_n_i=1;
        wait_owner(0);
        check_clock_width=1;
    endtask

    // Acesso direto: verifica a atualizacao logo apos a borda, depois de NBA.
    // 5 ns entre bordas consecutivas; 2 ps e margem de simulacao, nao timing fisico.
    task automatic ext_access(input bit we,input logic [9:0] addr,
                              input logic [31:0] data=0,
                              input real setup_delay=2.498);
        int before_access;
        logic [31:0] previous_read;
        before_access=ext_accesses;
        check(ext_grant_o && !ownership_busy_o,"External access with stable ownership");
        ext_addr_i=addr; ext_wdata_i=data; ext_wr_en_i=we;
        previous_read=ext_rdata_o;
        #(setup_delay);
        check(ext_accesses==before_access,"No RAM access before external rising edge");
        check(ext_rdata_o===previous_read,"Read output stable before edge");
        mem_clk_i=1;
        #0.002;
        check(ext_accesses==before_access+1,"Exactly one RAM access at mem_clk edge");
        if(we) begin
            model[addr]=data; initialized[addr]=1;
            check(dut.u_memory.mem[addr]===data,"Write committed at external edge");
            check(ext_rdata_o===previous_read,"Write preserves registered read output");
        end else if(initialized[addr])
            check(ext_rdata_o===model[addr],$sformatf("EXT read addr=%0d expected=%h got=%h",addr,model[addr],ext_rdata_o));
        #2.498; mem_clk_i=0;
        // Deixa monitores de descida concluir antes de encerrar o caso.
        #0.002;
    endtask
    task automatic aes_access(input bit we,input logic [9:0] addr,
                              input logic [31:0] data=0);
        @(negedge sys_clk_i); #0.005;
        check(aes_grant_o,"AES access with grant");
        aes_addr_i=addr; aes_wdata_i=data; aes_wr_en_i=we;
        @(posedge sys_clk_i); #0.005;
        if(we) begin model[addr]=data; initialized[addr]=1; end
        else if(initialized[addr])
            check(aes_rdata_o===model[addr],$sformatf("AES read addr=%0d expected=%h got=%h",addr,model[addr],aes_rdata_o));
        @(negedge sys_clk_i); #0.005;
        aes_wr_en_i=0;
    endtask

    task automatic test_reset;
        begin_case("Reset and external initialization with PLL stopped");
        reset_dut();
        check(ext_grant_o && !aes_grant_o && !ownership_busy_o,"Initial external ownership");
        ext_access(1,0,32'h12345678);
        ext_access(0,0);
        end_case();
    endtask
    task automatic test_external_burst;
        int before_writes;
        begin_case("External consecutive writes and reads at 200 MHz");
        before_writes=ext_writes;
        for(int i=0;i<1024;i++) ext_access(1,10'(i),32'hA5000000 ^ 32'(i));
        check(ext_writes-before_writes==1024,"All 1024 external writes executed once");
        for(int i=0;i<1024;i++) ext_access(0,10'(i));
        end_case();
    endtask
    task automatic test_phase;
        begin_case("External accesses across clock phases");
        for(int p=0;p<10;p++) begin
            #0.047;
            ext_access(1,10'(p),32'hABC00000+32'(p));
            ext_access(0,10'(p));
        end
        end_case();
    endtask
    task automatic test_frequency(input real period,input string name);
        begin_case(name);
        start_sys(period);
        ext_access(1,10'd100,32'hCAFE0001);
        set_owner(1);
        aes_access(0,10'd100);
        aes_access(1,10'd100,32'hFACE0002);
        aes_access(0,10'd100);
        set_owner(0);
        stop_sys();
        ext_access(0,10'd100);
        end_case();
    endtask
    task automatic test_last_write(input bit stopped_high,input string name);
        int before_writes;
        begin_case(name);
        start_sys(2.0);
        before_writes=ext_writes;
        ext_addr_i=10'd101; ext_wdata_i=32'hF00D1234; ext_wr_en_i=1;
        #2.5; mem_clk_i=1; #0.002;
        model[101]=32'hF00D1234; initialized[101]=1;
        check(ext_writes==before_writes+1,"Final external write committed at edge");
        check(dut.u_memory.mem[101]===model[101],"Final write already stored");
        if (!stopped_high) begin
            #2.5; mem_clk_i=0; ext_wr_en_i=0;
            request_owner(1);
        end else begin
            // Caso de estresse fora do contrato normal: nao truncar pulso alto.
            request_owner(1);
            #20.0;
            check(!aes_grant_o && ownership_busy_o,"Wait while mem_clk stopped high");
            check(dut.u_memory.ram_clk===1,"High pulse remains intact");
            check(ext_writes==before_writes+1,"No duplicate final write");
            mem_clk_i=0; ext_wr_en_i=0;
        end
        wait_owner(1);
        check(ext_writes==before_writes+1,"Final write executed exactly once");
        aes_access(0,10'd101);
        set_owner(0);
        stop_sys();
        ext_access(0,10'd101);
        end_case();
    endtask
    task automatic test_blocked_external;
        int before_access;
        begin_case("External requests discarded while AES owns RAM");
        start_sys(1.0);
        ext_access(1,10'd102,32'h11223344);
        set_owner(1);
        before_access=ext_accesses;
        repeat(4) begin
            ext_addr_i=10'd102; ext_wdata_i=32'hBAD0BAD0; ext_wr_en_i=1;
            #2.5; mem_clk_i=1; #2.5; mem_clk_i=0;
        end
        check(ext_accesses==before_access,"No external RAM access while AES owns RAM");
        aes_access(0,10'd102);
        // Sem snapshot pendente: encerra trafego invalido antes da troca.
        mem_clk_i=0; ext_wr_en_i=0;
        set_owner(0);
        stop_sys();
        check(ext_accesses==before_access,"No stale external request replayed");
        ext_access(0,10'd102);
        end_case();
    endtask
    task automatic test_blocked_aes;
        int before_writes;
        begin_case("AES writes blocked without grant");
        ext_access(1,10'd103,32'h76543210);
        start_sys(0.5);
        before_writes=aes_writes;
        aes_addr_i=10'd103; aes_wdata_i=32'hDEADBEEF; aes_wr_en_i=1;
        #12.0;
        aes_wr_en_i=0;
        check(aes_writes==before_writes,"No unauthorized AES writes");
        ext_access(0,10'd103);
        stop_sys();
        end_case();
    endtask
    task automatic test_cancel;
        begin_case("Cancellation before and after route request");
        start_sys(4.0);
        request_owner(1);
        request_owner(0);
        wait_owner(0);
        check(!aes_grant_o,"Early cancellation retains external owner");
        request_owner(1);
        for(int i=0;i<100 && !dut.aes_enable_req_q;i++) begin
            @(negedge clk_i); #0.003;
        end
        if (!dut.aes_enable_req_q) $fatal(1,"AES opening request timeout");
        request_owner(0);
        wait_owner(0);
        check(!dut.route_aes_q && !aes_grant_o,"In-flight route completed and revoked");
        stop_sys();
        ext_access(0,10'd103);
        end_case();
    endtask
    task automatic test_pll_wait;
        begin_case("AES ownership waits for stopped PLL");
        stop_sys();
        request_owner(1);
        #15.0;
        check(!aes_grant_o && ownership_busy_o,"No grant without sys_clk");
        start_sys(2.0);
        wait_owner(1);
        aes_access(0,10'd103);
        set_owner(0);
        stop_sys();
        end_case();
    endtask
    task automatic test_reset_retention;
        begin_case("Global reset preserves stored data");
        ext_access(1,10'd104,32'h55AA55AA);
        start_sys(1.0);
        set_owner(1);
        aes_access(1,10'd105,32'hAA55AA55);
        // Reset while AES owns memory but no write is active.
        reset_dut();
        stop_sys();
        ext_access(0,10'd104);
        ext_access(0,10'd105);
        end_case();
    endtask
    task automatic test_first_edge;
        int before_writes;
        begin_case("First external edge after global reset - no warm-up");
        stop_sys();
        check_clock_width=0;
        mem_clk_i=0; mem_sel_aes_i=0; ext_wr_en_i=0; aes_wr_en_i=0;
        rst_n_i=0; #5.0;
        // Primeira borda apos reset, antes de liberar reset local always-on.
        ext_addr_i=10'd106; ext_wdata_i=32'hCAFEBABE; ext_wr_en_i=1;
        before_writes=ext_writes;
        @(negedge clk_i); #0.017; rst_n_i=1;
        #0.100; mem_clk_i=1; #0.002;
        check(ext_writes==before_writes+1,"First edge writes without warm-up clocks");
        check(dut.u_memory.mem[106]===32'hCAFEBABE,"First edge stores exact value");
        model[106]=32'hCAFEBABE; initialized[106]=1;
        #2.498; mem_clk_i=0; ext_wr_en_i=0;
        wait_owner(0); check_clock_width=1;
        ext_access(0,10'd106);
        end_case();
    endtask
    task automatic test_cancel_no_clock;
        begin_case("Cancel ownership request with PLL stopped");
        stop_sys(); request_owner(1); #15.0;
        check(!aes_grant_o && ownership_busy_o,"Reservation waits for clock");
        check(!dut.aes_enable_req_q,"No opening request without available clock");
        set_owner(0);
        check(!aes_grant_o && ext_grant_o,"External access restored with PLL off");
        ext_access(0,10'd106);
        end_case();
    endtask
    task automatic test_return_first_edge;
        begin_case("First external edge after local ownership confirmation");
        start_sys(4.0); set_owner(1);
        aes_access(1,10'd107,32'h2468ACE0);
        // Confirma localmente apenas; top-level deve testar sem grants internos.
        set_owner(0);
        ext_access(0,10'd107,32'd0,0.100);
        stop_sys();
        end_case();
    endtask
    task automatic test_random;
        logic [9:0] addr;
        logic [31:0] data;
        begin_case("Randomized ownership and data integrity");
        for(int op=0;op<16;op++) begin
            start_sys(0.5*(2**(op%4)));
            addr=10'($urandom_range(1023,0)); data=$urandom;
            ext_access(1,addr,data);
            set_owner(1);
            aes_access(0,addr);
            aes_access(1,addr,~data);
            set_owner(0);
            stop_sys();
            ext_access(0,addr);
        end
        end_case();
    endtask
    initial begin : main_test
        $display("MINISOC AES - MEMORY OWNERSHIP VERIFICATION");
        test_reset();
        test_external_burst();
        test_phase();
        test_frequency(0.5,"Ownership /1 - 2 GHz");
        test_frequency(1.0,"Ownership /2 - 1 GHz");
        test_frequency(2.0,"Ownership /4 - 500 MHz");
        test_frequency(4.0,"Ownership /8 - 250 MHz");
        test_last_write(0,"Final external write - mem_clk stopped low");
        test_last_write(1,"Wait for falling edge - mem_clk stopped high");
        test_blocked_external();
        test_blocked_aes();
        test_cancel();
        test_pll_wait();
        test_reset_retention();
        test_first_edge();
        test_cancel_no_clock();
        test_return_first_edge();
        test_random();
        case_name="Final verification";
        check(total_cases==18,"All 18 cases executed");
        check(total_cases==passed_cases+failed_cases,"Case counters consistent");
        check(total_checks==passed_checks+failed_checks,"Check counters consistent");
        check(ext_grant_o && !aes_grant_o && !ownership_busy_o,"Final external owner");
        $display("\n================================================");
        $display("MINISOC AES - MEMORY OWNERSHIP VERIFICATION SUMMARY");
        $display("Total test cases : %0d",total_cases);
        $display("Passed cases     : %0d",passed_cases);
        $display("Failed cases     : %0d",failed_cases);
        $display("Total checks     : %0d",total_checks);
        $display("Passed checks    : %0d",passed_checks);
        $display("Failed checks    : %0d",failed_checks);
        $display("External accesses: %0d",ext_accesses);
        $display("External writes  : %0d",ext_writes);
        $display("AES accesses     : %0d",aes_accesses);
        $display("AES writes       : %0d",aes_writes);
        $display("================================================");
        if(failed_checks==0 && failed_cases==0 && passed_cases==18) begin
            $display("MEMORY OWNERSHIP VERIFICATION: PASS");
            $finish;
        end else $fatal(1,"MEMORY OWNERSHIP VERIFICATION: FAIL");
    end
endmodule
