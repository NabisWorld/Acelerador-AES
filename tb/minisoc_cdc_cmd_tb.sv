`timescale 1ns/1ps

/*
 * Projeto: MiniSoC AES
 * Testbench: minisoc_cdc_cmd_tb
 * Semana 7 - Integracao do MiniSoC.
 * Testbench dirigido e autochecking para validacao do CDC de comando.
 */
module minisoc_cdc_cmd_tb;

    // =====================================================
    // 1. CONSTANTES
    // =====================================================
    localparam int DATA_WIDTH = 356;
    localparam real SRC_PERIOD = 0.5;
    localparam real DST_PERIOD_DIV1 = 0.5;
    localparam real DST_PERIOD_DIV2 = 1.0;
    localparam real DST_PERIOD_DIV4 = 2.0;
    localparam real DST_PERIOD_DIV8 = 4.0;

    // =====================================================
    // 2. SINAIS DO TESTBENCH
    // =====================================================
    logic src_clk_i = 1'b0;
    logic dst_clk_i = 1'b0;
    logic rst_n_i = 1'b1;
    logic dst_clk_enable = 1'b1;
    real dst_period = DST_PERIOD_DIV1;
    logic src_start_i = 1'b0;
    logic [DATA_WIDTH-1:0] src_data_i = '0;
    logic src_ready_o;
    logic dst_ready_i = 1'b0;
    logic dst_start_o;
    logic [DATA_WIDTH-1:0] dst_data_o;

    // =====================================================
    // 3. CONTADORES DE VERIFICACAO
    // =====================================================
    int total_checks = 0;
    int passed_checks = 0;
    int failed_checks = 0;
    int total_cases = 0;
    int passed_cases = 0;
    int failed_cases = 0;
    int accepted_commands = 0;
    int delivered_commands = 0;

    // =====================================================
    // 4. INSTANCIACAO DO DUT
    // =====================================================
    minisoc_cdc_cmd #(
        .DATA_WIDTH(DATA_WIDTH)
    ) dut (
        .src_clk_i   (src_clk_i),
        .dst_clk_i   (dst_clk_i),
        .rst_n_i     (rst_n_i),
        .src_start_i (src_start_i),
        .src_data_i  (src_data_i),
        .src_ready_o (src_ready_o),
        .dst_ready_i (dst_ready_i),
        .dst_start_o (dst_start_o),
        .dst_data_o  (dst_data_o)
    );

    // =====================================================
    // 5. GERACAO DOS CLOCKS
    // =====================================================
    always #(SRC_PERIOD / 2.0)
        src_clk_i = ~src_clk_i;

    initial begin : dst_clock_generator
        real half_period;
        #0.125;
        forever begin
            wait (dst_clk_enable == 1'b1);
            half_period = dst_period / 2.0;
            #(half_period);
            if (dst_clk_enable) begin
                dst_clk_i = 1'b1;
                #(half_period);
                dst_clk_i = 1'b0;
            end
        end
    end

    // =====================================================
    // 6. SCOREBOARD E MONITORAMENTO
    // =====================================================
    typedef logic [DATA_WIDTH-1:0] cmd_data_t;
    cmd_data_t expected_queue[$];
    int cancelled_commands = 0;

    // Monitor de comandos aceitos na origem.
    always @(posedge src_clk_i) begin
        if (rst_n_i && src_start_i && src_ready_o) begin
            expected_queue.push_back(src_data_i);
            accepted_commands++;
            check(!$isunknown(src_data_i),
                  "Source command contains no unknown bits");
        end
    end

    // Monitor de comandos entregues ao destino.
    always @(posedge dst_clk_i) begin : destination_monitor
        cmd_data_t expected_data;
        if (rst_n_i && dst_start_o) begin
            delivered_commands++;
            check(dst_ready_i === 1'b1,
                  "Destination ready during command delivery");
            check(expected_queue.size() > 0,
                  "Destination command has matching source command");
            if (expected_queue.size() > 0) begin
                expected_data = expected_queue.pop_front();
                check(dst_data_o === expected_data,
                      $sformatf("Command integrity: expected=%h received=%h",
                                expected_data, dst_data_o));
            end
        end
    end

    // Cancelamento de comandos pendentes por reset global.
    always @(negedge rst_n_i) begin
        cancelled_commands += expected_queue.size();
        expected_queue.delete();
    end

    // =====================================================
    // 7. CONTROLE DOS CASOS DE TESTE
    // =====================================================
    string current_case_name;
    int case_failed_checks_start = 0;
    int case_total_checks_start = 0;

    // =====================================================
    // 8. TASKS AUXILIARES DE VERIFICACAO
    // =====================================================
    task automatic check(input logic condition,
                         input string description);
        total_checks++;
        if (condition === 1'b1) begin
            passed_checks++;
        end
        else begin
            failed_checks++;
            $display("[FAIL][%0t][%s] %s", $time,
                     current_case_name, description);
        end
    endtask

    task automatic begin_case(input string case_name);
        total_cases++;
        current_case_name = case_name;
        case_failed_checks_start = failed_checks;
        case_total_checks_start = total_checks;
        $display("");
        $display("========================================");
        $display("TEST %0d: %s", total_cases, case_name);
        $display("========================================");
    endtask

    task automatic end_case;
        int case_checks;
        int case_failures;
        case_checks = total_checks - case_total_checks_start;
        case_failures = failed_checks - case_failed_checks_start;
        if ((case_failures == 0) && (case_checks > 0)) begin
            passed_cases++;
            $display("[PASS] %s - %0d checks", current_case_name, case_checks);
        end
        else begin
            failed_cases++;
            $display("[FAIL] %s - %0d failed checks", current_case_name, case_failures);
            if (case_checks == 0)
                $display("[FAIL] Test executed no checks");
        end
    endtask

    task automatic check_scoreboard_empty;
        check(expected_queue.size() == 0,
              "No pending commands in scoreboard");
    endtask

    task automatic check_command_balance;
        check(accepted_commands == (delivered_commands + cancelled_commands),
              $sformatf("Command balance: accepted=%0d delivered=%0d cancelled=%0d",
                        accepted_commands, delivered_commands, cancelled_commands));
    endtask

    // =====================================================
    // 9. WATCHDOG GLOBAL
    // =====================================================
    initial begin
        #100_000;
        $fatal(1, "[TIMEOUT] Global simulation watchdog expired");
    end

    // =====================================================
    // 10. TASKS DE CONTROLE E ESTIMULO
    // =====================================================
    task automatic wait_source_ready;
        for (int i = 0; i < 1000; i++) begin
            @(negedge src_clk_i);
            #0.001;
            if (src_ready_o === 1'b1)
                return;
        end
        $fatal(1, "[TIMEOUT] Source ready not asserted");
    endtask

    task automatic reset_dut;
        @(negedge src_clk_i);
        #0.001;
        src_start_i = 1'b0;
        src_data_i = '0;
        rst_n_i = 1'b0;
        dst_ready_i = 1'b0;
        repeat (4) @(negedge src_clk_i);
        #0.001;
        check(src_ready_o === 1'b0, "Source unavailable during reset");
        check(dst_start_o === 1'b0, "Destination START inactive during reset");
        check(dst_data_o === '0, "Destination data cleared during reset");
        rst_n_i = 1'b1;
        wait_source_ready();
        check(src_ready_o === 1'b1, "Source ready after reset");
        check(dst_start_o === 1'b0, "No unexpected START after reset");
        check_scoreboard_empty();
    endtask

    task automatic configure_dst_clock(input real period);
        check_scoreboard_empty();
        @(negedge src_clk_i);
        #0.001;
        dst_clk_enable = 1'b0;
        #(2.0 * DST_PERIOD_DIV8);
        check(dst_clk_i === 1'b0, "Destination clock stopped at low level");
        dst_period = period;
        dst_clk_enable = 1'b1;
        $display("[INFO] Destination clock period: %0.3f ns", dst_period);
    endtask

    task automatic set_destination_ready(input logic ready);
        @(negedge dst_clk_i);
        #0.001;
        dst_ready_i = ready;
    endtask

    task automatic send_command(input cmd_data_t data);
        int accepted_before;
        wait_source_ready();
        accepted_before = accepted_commands;
        src_data_i = data;
        src_start_i = 1'b1;
        @(negedge src_clk_i);
        #0.001;
        src_start_i = 1'b0;
        check(accepted_commands == (accepted_before + 1),
              "Source accepted exactly one command");
    endtask

    task automatic wait_delivery(input int expected_delivered);
        for (int i = 0; i < 1000; i++) begin
            @(negedge src_clk_i);
            #0.001;
            if (delivered_commands >= expected_delivered) begin
                check(delivered_commands == expected_delivered,
                      "Expected number of commands delivered");
                return;
            end
        end
        $fatal(1, "[TIMEOUT] Expected deliveries=%0d actual=%0d",
               expected_delivered, delivered_commands);
    endtask

    task automatic wait_transfer_complete(input int expected_delivered);
        wait_delivery(expected_delivered);
        wait_source_ready();
        check(src_ready_o === 1'b1, "Source released after ACK synchronization");
        check_scoreboard_empty();
        check_command_balance();
    endtask

    // =====================================================
    // 11. TESTES DE RESET E INICIALIZACAO
    // =====================================================
    task automatic test_reset_initialization;
        begin_case("Reset and initialization");
        reset_dut();
        repeat (4) @(negedge dst_clk_i);
        #0.001;
        check(src_ready_o === 1'b1, "Source ready after initialization");
        check(dst_start_o === 1'b0, "No spurious destination START");
        check(dst_data_o === '0, "Destination configuration initialized to zero");
        check(accepted_commands == 0, "No commands accepted during initialization");
        check(delivered_commands == 0, "No commands delivered during initialization");
        check_scoreboard_empty();
        check_command_balance();
        end_case();
    endtask

    // =====================================================
    // 12. TESTES DE TRANSFERENCIA POR FREQUENCIA
    // =====================================================
    task automatic test_clock_frequency(input string case_name,
                                        input real period);
        cmd_data_t pattern_zero, pattern_one, pattern_alternating;
        int accepted_before, delivered_before;
        begin_case(case_name);
        pattern_zero = '0;
        pattern_one = '1;
        pattern_alternating = {(DATA_WIDTH/2){2'b10}};
        configure_dst_clock(period);
        set_destination_ready(1'b1);
        accepted_before = accepted_commands;
        delivered_before = delivered_commands;
        send_command(pattern_zero);
        wait_transfer_complete(delivered_before + 1);
        check(dst_data_o === pattern_zero, "All-zero command transferred correctly");
        send_command(pattern_one);
        wait_transfer_complete(delivered_before + 2);
        check(dst_data_o === pattern_one, "All-one command transferred correctly");
        send_command(pattern_alternating);
        wait_transfer_complete(delivered_before + 3);
        check(dst_data_o === pattern_alternating, "Alternating-bit command transferred correctly");
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(accepted_commands == (accepted_before + 3), "Exactly three commands accepted");
        check(delivered_commands == (delivered_before + 3), "Exactly three commands delivered");
        check(dst_start_o === 1'b0, "No unexpected START after transfers");
        check_scoreboard_empty();
        check_command_balance();
        end_case();
    endtask

    // =====================================================
    // 13. TESTE DE PRESERVACAO DO SNAPSHOT
    // =====================================================
    task automatic test_snapshot;
        cmd_data_t original_data, modified_data;
        int delivered_before;
        begin_case("Command snapshot integrity");
        configure_dst_clock(DST_PERIOD_DIV8);
        set_destination_ready(1'b0);
        original_data = {(DATA_WIDTH/4){4'hA}};
        modified_data = {(DATA_WIDTH/4){4'h5}};
        delivered_before = delivered_commands;
        send_command(original_data);
        src_data_i = modified_data;
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(src_data_i === modified_data, "Source input modified after START");
        check(dst_data_o === original_data, "Destination preserved original snapshot");
        check(delivered_commands == delivered_before, "Command not delivered while destination unavailable");
        check(src_ready_o === 1'b0, "Source remains occupied before ACK");
        set_destination_ready(1'b1);
        wait_transfer_complete(delivered_before + 1);
        check(dst_data_o === original_data, "Original snapshot delivered correctly");
        end_case();
    endtask

    // =====================================================
    // 14. TESTE DE DESTINO INDISPONIVEL
    // =====================================================
    task automatic test_destination_backpressure;
        cmd_data_t data;
        int delivered_before;
        begin_case("Destination backpressure");
        configure_dst_clock(DST_PERIOD_DIV4);
        set_destination_ready(1'b0);
        data = {(DATA_WIDTH/4){4'hC}};
        delivered_before = delivered_commands;
        send_command(data);
        repeat (20) begin
            @(negedge dst_clk_i);
            #0.001;
            check(dst_start_o === 1'b0, "START blocked while destination unavailable");
            check(src_ready_o === 1'b0, "Source remains occupied during backpressure");
            check(delivered_commands == delivered_before, "No premature command delivery");
        end
        check(dst_data_o === data, "Pending configuration preserved");
        check(expected_queue.size() == 1, "Exactly one pending command");
        set_destination_ready(1'b1);
        wait_transfer_complete(delivered_before + 1);
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(delivered_commands == (delivered_before + 1), "Pending command delivered exactly once");
        end_case();
    endtask

    // =====================================================
    // 15. TESTE DE PROTECAO CONTRA SOBRESCRITA
    // =====================================================
    task automatic test_start_while_busy;
        cmd_data_t first_data, rejected_data;
        int accepted_before, delivered_before;
        begin_case("START while CDC busy");
        configure_dst_clock(DST_PERIOD_DIV8);
        set_destination_ready(1'b0);
        first_data = {(DATA_WIDTH/4){4'h3}};
        rejected_data = {(DATA_WIDTH/4){4'hC}};
        accepted_before = accepted_commands;
        delivered_before = delivered_commands;
        send_command(first_data);
        check(src_ready_o === 1'b0, "Source occupied after first command");
        @(negedge src_clk_i);
        #0.001;
        src_data_i = rejected_data;
        src_start_i = 1'b1;
        @(negedge src_clk_i);
        #0.001;
        src_start_i = 1'b0;
        check(accepted_commands == (accepted_before + 1), "Second command not accepted while busy");
        check(expected_queue.size() == 1, "Only the first command remains pending");
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(dst_data_o === first_data, "First command protected against overwrite");
        set_destination_ready(1'b1);
        wait_transfer_complete(delivered_before + 1);
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(delivered_commands == (delivered_before + 1), "Rejected command was not delivered");
        check(dst_data_o === first_data, "Original command delivered without corruption");
        end_case();
    endtask

    // =====================================================
    // 16. TESTE DE COMANDOS CONSECUTIVOS
    // =====================================================
    task automatic test_consecutive_commands;
        localparam int NUM_COMMANDS = 8;
        cmd_data_t data;
        int accepted_before, delivered_before;
        begin_case("Consecutive commands");
        configure_dst_clock(DST_PERIOD_DIV1);
        set_destination_ready(1'b1);
        accepted_before = accepted_commands;
        delivered_before = delivered_commands;
        for (int i = 0; i < NUM_COMMANDS; i++) begin
            data = '0;
            for (int bit_idx = 0; bit_idx < DATA_WIDTH; bit_idx++) begin
                data[bit_idx] = ((bit_idx + i) % 3) == 0;
            end
            data[31:0] = i;
            send_command(data);
            wait_transfer_complete(delivered_before + i + 1);
            check(dst_data_o === data,
                  $sformatf("Consecutive command %0d transferred correctly", i));
        end
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(accepted_commands == (accepted_before + NUM_COMMANDS), "All consecutive commands accepted");
        check(delivered_commands == (delivered_before + NUM_COMMANDS), "All consecutive commands delivered");
        check_scoreboard_empty();
        check_command_balance();
        end_case();
    endtask

    // =====================================================
    // 17. TESTE DE INTERRUPCAO DO CLOCK DE DESTINO
    // =====================================================
    task automatic test_destination_clock_stopped;
        cmd_data_t data;
        int accepted_before, delivered_before;
        begin_case("Destination clock stopped");
        configure_dst_clock(DST_PERIOD_DIV8);
        set_destination_ready(1'b1);
        data = {(DATA_WIDTH/4){4'h9}};
        accepted_before = accepted_commands;
        delivered_before = delivered_commands;
        @(negedge src_clk_i);
        #0.001;
        dst_clk_enable = 1'b0;
        #(2.0 * DST_PERIOD_DIV8);
        check(dst_clk_i === 1'b0, "Destination clock stopped at low level");
        send_command(data);
        check(accepted_commands == (accepted_before + 1), "Command accepted while destination clock stopped");
        repeat (40) begin
            @(negedge src_clk_i);
            #0.001;
            check(dst_clk_i === 1'b0, "Destination clock remains stopped");
            check(src_ready_o === 1'b0, "Source retains pending request");
            check(delivered_commands == delivered_before, "No delivery without destination clock");
        end
        check(expected_queue.size() == 1, "Command preserved while clock stopped");
        dst_clk_enable = 1'b1;
        wait_transfer_complete(delivered_before + 1);
        check(dst_data_o === data, "Command delivered correctly after clock restart");
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(delivered_commands == (delivered_before + 1), "No duplicate delivery after clock restart");
        end_case();
    endtask

    // =====================================================
    // 18. TESTE DE RESET DURANTE TRANSFERENCIA
    // =====================================================
    task automatic test_reset_during_transfer;
        cmd_data_t pending_data, recovery_data;
        int accepted_before, delivered_before, cancelled_before;
        begin_case("Reset during pending transfer");
        configure_dst_clock(DST_PERIOD_DIV4);
        set_destination_ready(1'b0);
        pending_data = {(DATA_WIDTH/4){4'hB}};
        recovery_data = {(DATA_WIDTH/4){4'h6}};
        accepted_before = accepted_commands;
        delivered_before = delivered_commands;
        cancelled_before = cancelled_commands;
        send_command(pending_data);
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(dst_data_o === pending_data, "Pending command captured before reset");
        check(src_ready_o === 1'b0, "Transfer pending before reset");
        check(expected_queue.size() == 1, "One command pending before reset");
        check(delivered_commands == delivered_before, "Pending command not delivered before reset");
        reset_dut();
        check(cancelled_commands == (cancelled_before + 1), "Pending command cancelled by reset");
        check(delivered_commands == delivered_before, "Cancelled command was not delivered");
        check_scoreboard_empty();
        check_command_balance();
        repeat (4) @(negedge dst_clk_i);
        #0.001;
        set_destination_ready(1'b1);
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(dst_start_o === 1'b0, "No spurious START after reset");
        check(delivered_commands == delivered_before, "Cancelled command not replayed after reset");
        send_command(recovery_data);
        wait_transfer_complete(delivered_before + 1);
        check(dst_data_o === recovery_data, "New command transferred correctly after reset");
        check(accepted_commands == (accepted_before + 2), "Expected commands accepted before and after reset");
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(delivered_commands == (delivered_before + 1), "Only recovery command delivered");
        check_scoreboard_empty();
        check_command_balance();
        end_case();
    endtask

    // =====================================================
    // 19. GERACAO DE CONFIGURACOES ALEATORIAS
    // =====================================================
    function automatic cmd_data_t generate_random_data();
        cmd_data_t data;
        data = '0;
        for (int i = 0; i < ((DATA_WIDTH + 31) / 32); i++) begin
            data = (data << 32) | cmd_data_t'($urandom());
        end
        return data;
    endfunction

    // =====================================================
    // 20. TESTE DE TRANSFERENCIAS ALEATORIAS
    // =====================================================
    task automatic test_random_transfers;
        localparam int NUM_FREQUENCIES = 4;
        localparam int COMMANDS_PER_FREQ = 8;
        cmd_data_t data;
        real period;
        int accepted_before, delivered_before;
        int expected_delivered, stall_cycles;
        begin_case("Randomized command transfers");
        accepted_before = accepted_commands;
        delivered_before = delivered_commands;
        expected_delivered = delivered_before;
        for (int freq = 0; freq < NUM_FREQUENCIES; freq++) begin
            case (freq)
                0: period = DST_PERIOD_DIV1;
                1: period = DST_PERIOD_DIV2;
                2: period = DST_PERIOD_DIV4;
                3: period = DST_PERIOD_DIV8;
                default: period = DST_PERIOD_DIV1;
            endcase
            configure_dst_clock(period);
            for (int i = 0; i < COMMANDS_PER_FREQ; i++) begin
                data = generate_random_data();
                stall_cycles = $urandom_range(8, 0);
                set_destination_ready(1'b0);
                send_command(data);
                src_data_i = ~data;
                repeat (stall_cycles) @(negedge dst_clk_i);
                #0.001;
                check(delivered_commands == expected_delivered, "Random command not delivered during stall");
                check(src_ready_o === 1'b0, "Random command retained before ACK");
                set_destination_ready(1'b1);
                expected_delivered++;
                wait_transfer_complete(expected_delivered);
                check(dst_data_o === data,
                      $sformatf("Random command integrity: freq=%0d cmd=%0d", freq, i));
            end
        end
        repeat (6) @(negedge dst_clk_i);
        #0.001;
        check(accepted_commands == (accepted_before + NUM_FREQUENCIES * COMMANDS_PER_FREQ),
              "All randomized commands accepted");
        check(delivered_commands == (delivered_before + NUM_FREQUENCIES * COMMANDS_PER_FREQ),
              "All randomized commands delivered");
        check_scoreboard_empty();
        check_command_balance();
        end_case();
    endtask

    // =====================================================
    // 21. SEQUENCIA PRINCIPAL DE TESTES
    // =====================================================
    initial begin : main_test
        $display("");
        $display("============================================");
        $display("    MINISOC AES - CDC COMMAND VERIFICATION");
        $display("============================================");
        $display("Configuration width: %0d bits", DATA_WIDTH);

        // Grupo 1: Reset e inicializacao.
        test_reset_initialization();

        // Grupo 2: Frequencias de operacao.
        test_clock_frequency("Clock frequency /1 - 2 GHz", DST_PERIOD_DIV1);
        test_clock_frequency("Clock frequency /2 - 1 GHz", DST_PERIOD_DIV2);
        test_clock_frequency("Clock frequency /4 - 500 MHz", DST_PERIOD_DIV4);
        test_clock_frequency("Clock frequency /8 - 250 MHz", DST_PERIOD_DIV8);

        // Grupo 3: Integridade e retencao.
        test_snapshot();
        test_destination_backpressure();
        test_start_while_busy();
        test_consecutive_commands();

        // Grupo 4: Condicoes excepcionais.
        test_destination_clock_stopped();
        test_reset_during_transfer();

        // Grupo 5: Transferencias aleatorias.
        test_random_transfers();

        // Verificacoes globais finais.
        current_case_name = "Final verification";
        check_scoreboard_empty();
        check_command_balance();
        check(accepted_commands == 58, "Expected total of 58 accepted commands");
        check(delivered_commands == 57, "Expected total of 57 delivered commands");
        check(cancelled_commands == 1, "Expected total of one cancelled command");
        check(total_cases == 12, "All 12 test cases executed");
        check(total_cases == (passed_cases + failed_cases), "Test case counters are consistent");

        print_summary();
        if ((failed_cases == 0) && (failed_checks == 0)) begin
            $display("CDC COMMAND VERIFICATION: PASS");
            $finish;
        end
        else begin
            $fatal(1, "CDC COMMAND VERIFICATION: FAIL");
        end
    end

    // =====================================================
    // 22. RELATORIO FINAL DE VERIFICACAO
    // =====================================================
    task automatic print_summary;
        $display("");
        $display("================================================");
        $display("     MINISOC AES - CDC VERIFICATION SUMMARY");
        $display("================================================");
        $display("Total test cases : %0d", total_cases);
        $display("Passed cases     : %0d", passed_cases);
        $display("Failed cases     : %0d", failed_cases);
        $display("------------------------------------------------");
        $display("Total checks     : %0d", total_checks);
        $display("Passed checks    : %0d", passed_checks);
        $display("Failed checks    : %0d", failed_checks);
        $display("------------------------------------------------");
        $display("Accepted commands  : %0d", accepted_commands);
        $display("Delivered commands : %0d", delivered_commands);
        $display("Cancelled commands : %0d", cancelled_commands);
        $display("Pending commands   : %0d", expected_queue.size());
        $display("================================================");
    endtask
endmodule
