`timescale 1ns/1ps

/*
 * Projeto: MiniSoC AES
 * Testbench: minisoc_cdc_status_tb
 * Semana 7 - Integracao do MiniSoC.
 * Versao completa: blocos 1 a 9 (18 casos de teste).
 * Modelo do AES; nao substitui teste integrado nem analise CDC/RDC.
 * Testbench dirigido e autochecking do CDC de status.
 */
module minisoc_cdc_status_tb;

    // =====================================================
    // BLOCO 1 - ESTRUTURA INICIAL E DUT
    // =====================================================

    // 1. CONSTANTES
    localparam int STATUS_WIDTH = 13;
    localparam real CLK_PERIOD = 0.5;
    localparam real SYS_PERIOD_DIV1 = 0.5;
    localparam real SYS_PERIOD_DIV2 = 1.0;
    localparam real SYS_PERIOD_DIV4 = 2.0;
    localparam real SYS_PERIOD_DIV8 = 4.0;

    // 2. SINAIS DO TESTBENCH
    logic clk_i = 1'b0;
    logic sys_clk_i = 1'b0;
    logic rst_n_i = 1'b1;
    logic sys_clk_enable = 1'b1;
    real sys_period = SYS_PERIOD_DIV1;

    logic       aes_busy_i        = 1'b0;
    logic       aes_done_i        = 1'b0;
    logic       aes_error_i       = 1'b0;
    logic [8:0] aes_blocks_done_i = 9'd0;
    logic       aes_start_i       = 1'b0;
    logic       aes_epoch_i       = 1'b0;

    logic       spi_busy_o;
    logic       spi_done_o;
    logic       spi_error_o;
    logic [8:0] spi_blocks_done_o;
    logic       spi_epoch_o;
    logic       status_update_o;
    logic       status_idle_o;

    // 3. CONTADORES DE VERIFICACAO
    int total_checks  = 0;
    int passed_checks = 0;
    int failed_checks = 0;
    int total_cases   = 0;
    int passed_cases  = 0;
    int failed_cases  = 0;

    int accepted_updates  = 0;
    int delivered_updates = 0;
    int cancelled_updates = 0;

    // 4. INSTANCIACAO DO DUT
    minisoc_cdc_status dut (
        .sys_clk_i         (sys_clk_i),
        .clk_i             (clk_i),
        .rst_n_i           (rst_n_i),
        .aes_busy_i        (aes_busy_i),
        .aes_done_i        (aes_done_i),
        .aes_error_i       (aes_error_i),
        .aes_blocks_done_i (aes_blocks_done_i),
        .aes_start_i       (aes_start_i),
        .aes_epoch_i       (aes_epoch_i),
        .spi_busy_o        (spi_busy_o),
        .spi_done_o        (spi_done_o),
        .spi_error_o       (spi_error_o),
        .spi_blocks_done_o (spi_blocks_done_o),
        .spi_epoch_o       (spi_epoch_o),
        .status_update_o   (status_update_o),
        .status_idle_o     (status_idle_o)
    );

    // =====================================================
    // BLOCO 2 - CLOCKS, SCOREBOARD E MONITORES
    // =====================================================

    // 5. GERACAO DOS CLOCKS
    always #(CLK_PERIOD / 2.0)
        clk_i = ~clk_i;

    initial begin : sys_clock_generator
        real half_period;
        #0.125;
        forever begin
            wait (sys_clk_enable == 1'b1);
            half_period = sys_period / 2.0;
            #(half_period);
            if (sys_clk_enable) begin
                sys_clk_i = 1'b1;
                #(half_period);
                sys_clk_i = 1'b0;
            end
        end
    end

    // 6. SCOREBOARD
    typedef logic [STATUS_WIDTH-1:0] status_data_t;
    status_data_t aes_status_word;
    status_data_t spi_status_word;
    status_data_t expected_queue[$];
    status_data_t previous_spi_status = '0;
    logic previous_update = 1'b0;

    assign aes_status_word = {
        aes_epoch_i, aes_blocks_done_i, aes_error_i,
        aes_done_i, aes_busy_i
    };
    assign spi_status_word = {
        spi_epoch_o, spi_blocks_done_o, spi_error_o,
        spi_done_o, spi_busy_o
    };

    // 7. MONITOR DE ORIGEM
    always @(posedge sys_clk_i) begin
        if (rst_n_i && dut.status_tx_start && dut.status_tx_ready) begin
            expected_queue.push_back(aes_status_word);
            accepted_updates++;
            check(!$isunknown(aes_status_word),
                  "Accepted status contains no unknown bits");
            check(expected_queue.size() == 1,
                  "Only one snapshot outstanding");
        end
    end

    // 8. MONITOR DE DESTINO
    always @(posedge clk_i or negedge rst_n_i) begin : destination_monitor
        status_data_t expected_data;
        if (!rst_n_i) begin
            previous_spi_status = '0;
            previous_update     = 1'b0;
        end
        else begin
            // Amostragem apos as atribuicoes nao bloqueantes.
            #0.001;
            if (rst_n_i && (dut.dst_rst_n === 1'b1)) begin
                if (status_update_o === 1'b1) begin
                    delivered_updates++;
                    check(expected_queue.size() > 0,
                          "Delivered status has matching snapshot");
                    if (expected_queue.size() > 0) begin
                        expected_data = expected_queue.pop_front();
                        check(spi_status_word === expected_data,
                              $sformatf("Status integrity: expected=%h received=%h",
                                        expected_data, spi_status_word));
                    end
                    check(!$isunknown(spi_status_word),
                          "Delivered status contains no unknown bits");
                    check(previous_update === 1'b0,
                          "Status update pulse lasts one cycle");
                end
                else begin
                    check(status_update_o === 1'b0,
                          "Status update has a known logic value");
                    check(spi_status_word === previous_spi_status,
                          "Status remains stable without update");
                end
                previous_spi_status = spi_status_word;
                previous_update     = status_update_o;
            end
        end
    end

    // 9. CANCELAMENTO DE SNAPSHOTS POR RESET
    always @(negedge rst_n_i) begin
        cancelled_updates += expected_queue.size();
        expected_queue.delete();
    end

    // =====================================================
    // BLOCO 3 - TASKS AUXILIARES DE VERIFICACAO
    // =====================================================

    // 10. CONTROLE DOS CASOS DE TESTE
    string current_case_name = "Initialization";
    int case_failed_checks_start = 0;
    int case_total_checks_start  = 0;

    // 11. TASKS AUXILIARES DE VERIFICACAO
    task automatic check(input logic condition, input string description);
        total_checks++;
        if (condition === 1'b1)
            passed_checks++;
        else begin
            failed_checks++;
            $display("[FAIL][%0t][%s] %s", $time, current_case_name, description);
        end
    endtask

    task automatic begin_case(input string case_name);
        total_cases++;
        current_case_name = case_name;
        case_failed_checks_start = failed_checks;
        case_total_checks_start  = total_checks;
        $display("");
        $display("========================================");
        $display("TEST %0d: %s", total_cases, case_name);
        $display("========================================");
    endtask

    task automatic end_case;
        int case_checks;
        int case_failures;
        case_checks   = total_checks - case_total_checks_start;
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
        check(expected_queue.size() == 0, "No pending status snapshots");
    endtask

    task automatic check_update_balance;
        check(accepted_updates == (delivered_updates + cancelled_updates),
              $sformatf("Update balance: accepted=%0d delivered=%0d cancelled=%0d",
                        accepted_updates, delivered_updates, cancelled_updates));
    endtask

    // 12. CONSTRUCAO DO STATUS ESPERADO
    function automatic status_data_t make_status(
        input logic       epoch,
        input logic       busy,
        input logic       done,
        input logic       error,
        input logic [8:0] blocks_done
    );
        return {epoch, blocks_done, error, done, busy};
    endfunction

    // 13. TASKS DE ESPERA E VERIFICACAO DO STATUS
    task automatic wait_status_idle;
        for (int i = 0; i < 2000; i++) begin
            @(negedge clk_i);
            #0.003;
            if (status_idle_o === 1'b1)
                return;
        end
        $fatal(1, "[TIMEOUT] Status CDC did not become idle");
    endtask

    task automatic wait_status(input status_data_t expected_status);
        for (int i = 0; i < 2000; i++) begin
            @(negedge clk_i);
            #0.003;
            if (spi_status_word === expected_status) begin
                check(spi_status_word === expected_status,
                      $sformatf("Expected status received: %h", expected_status));
                return;
            end
        end
        $fatal(1, "[TIMEOUT] Expected status=%h received=%h",
               expected_status, spi_status_word);
    endtask

    task automatic wait_new_update(input int delivered_before);
        for (int i = 0; i < 2000; i++) begin
            @(negedge clk_i);
            #0.003;
            if (delivered_updates > delivered_before)
                return;
        end
        $fatal(1, "[TIMEOUT] No new status update received");
    endtask

    task automatic wait_operation_complete(input status_data_t expected_status);
        wait_status(expected_status);
        wait_status_idle();
        check(spi_status_word === expected_status, "Final status preserved after ACK");
        check_scoreboard_empty();
        check_update_balance();
    endtask

    task automatic check_status_quiet(input int cycles);
        int accepted_before;
        int delivered_before;
        status_data_t saved_status;
        accepted_before  = accepted_updates;
        delivered_before = delivered_updates;
        saved_status     = spi_status_word;
        repeat (cycles) begin
            @(negedge clk_i);
            #0.003;
            check(status_update_o === 1'b0, "No redundant status update");
            check(spi_status_word === saved_status, "Previously delivered status preserved");
        end
        check(accepted_updates == accepted_before, "No redundant snapshot accepted");
        check(delivered_updates == delivered_before, "No redundant snapshot delivered");
    endtask

    // 14. WATCHDOG GLOBAL
    initial begin
        #100_000;
        $fatal(1, "[TIMEOUT] Global simulation watchdog expired");
    end

    // =====================================================
    // BLOCO 4 - RESET E MODELO DE COMPORTAMENTO DO AES
    // =====================================================

    // 15. CONFIGURACAO DO CLOCK DO AES
    task automatic configure_sys_clock(input real period);
        wait_status_idle();
        check_scoreboard_empty();
        @(negedge clk_i);
        #0.010;
        sys_clk_enable = 1'b0;
        #(2.0 * SYS_PERIOD_DIV8);
        check(sys_clk_i === 1'b0, "AES clock stopped at low level");
        sys_period = period;
        sys_clk_enable = 1'b1;
        $display("[INFO] AES clock period: %0.3f ns", sys_period);
    endtask

    // 16. RESET GLOBAL
    task automatic reset_dut(input bit immediate_assert = 0);
        if (!immediate_assert) begin
            @(negedge clk_i);
            #0.020;
        end
        rst_n_i = 1'b0;
        aes_start_i       = 1'b0;
        aes_epoch_i       = 1'b0;
        aes_busy_i        = 1'b0;
        aes_done_i        = 1'b0;
        aes_error_i       = 1'b0;
        aes_blocks_done_i = 9'd0;
        sys_clk_enable    = 1'b1;
        #(2.0 * SYS_PERIOD_DIV8);
        check(spi_status_word === '0, "Destination status cleared during reset");
        check(status_update_o === 1'b0, "Status update inactive during reset");
        check(status_idle_o === 1'b0, "Status CDC unavailable during reset");
        check_scoreboard_empty();
        @(negedge clk_i);
        #0.020;
        rst_n_i = 1'b1;
        wait_status_idle();
        check(spi_status_word === '0, "Destination status initialized to zero");
        check(status_update_o === 1'b0, "No spurious status update after reset");
        check_scoreboard_empty();
        check_update_balance();
    endtask

    // 17. SIMULACAO DO INICIO DE UMA OPERACAO
    task automatic start_operation(input logic config_valid);
        wait_status_idle();
        check(aes_busy_i === 1'b0, "AES idle before new START");
        @(negedge sys_clk_i);
        #0.002;
        aes_start_i = 1'b1;
        @(posedge sys_clk_i);
        // Epoch muda para todo comando consumido, inclusive invalido.
        aes_epoch_i <= ~aes_epoch_i;
        if (config_valid) begin
            aes_busy_i        <= 1'b1;
            aes_done_i        <= 1'b0;
            aes_error_i       <= 1'b0;
            aes_blocks_done_i <= 9'd0;
        end
        else begin
            // DONE e BLOCKS_DONE anteriores preservados.
            aes_busy_i  <= 1'b0;
            aes_error_i <= 1'b1;
        end
        @(negedge sys_clk_i);
        #0.002;
        aes_start_i = 1'b0;
    endtask

    // 18. SIMULACAO DO PROCESSAMENTO
    task automatic process_blocks(input int number_of_blocks, input int cycles_per_block);
        check(aes_busy_i === 1'b1, "AES busy during block processing");
        if ((number_of_blocks < 1) || (cycles_per_block < 1) ||
            ((int'(aes_blocks_done_i) + number_of_blocks) > 256)) begin
            $fatal(1, "Invalid block processing stimulus");
        end
        for (int i = 0; i < number_of_blocks; i++) begin
            repeat (cycles_per_block) @(posedge sys_clk_i);
            aes_blocks_done_i <= aes_blocks_done_i + 9'd1;
        end
        @(negedge sys_clk_i);
        #0.002;
    endtask

    // 19. SIMULACAO DA CONCLUSAO DA OPERACAO
    task automatic finish_operation(input logic operation_error);
        check(aes_busy_i === 1'b1, "Active AES operation before completion");
        @(posedge sys_clk_i);
        aes_busy_i <= 1'b0;
        if (operation_error)
            aes_error_i <= 1'b1;
        else begin
            aes_done_i  <= 1'b1;
            aes_error_i <= 1'b0;
        end
        @(negedge sys_clk_i);
        #0.002;
    endtask

    // =====================================================
    // BLOCO 5 - RESET E TESTES DAS QUATRO FREQUENCIAS
    // =====================================================

    // 20. TESTE DE RESET E INICIALIZACAO
    task automatic test_reset_initialization;
        begin_case("Reset and initialization");
        reset_dut();
        check(spi_status_word === '0, "All status fields initialized to zero");
        check(spi_epoch_o === 1'b0, "Epoch initialized to zero");
        check(status_idle_o === 1'b1, "Status CDC available after reset");
        check(accepted_updates == 0, "No snapshots accepted during initialization");
        check(delivered_updates == 0, "No snapshots delivered during initialization");
        check_status_quiet(20);
        check_scoreboard_empty();
        check_update_balance();
        end_case();
    endtask

    // 21. TESTE DAS FREQUENCIAS DE OPERACAO (quatro casos)
    task automatic test_clock_frequency(input string case_name, input real period);
        int accepted_before;
        int delivered_before;
        logic expected_epoch;
        begin_case(case_name);
        configure_sys_clock(period);
        accepted_before  = accepted_updates;
        delivered_before = delivered_updates;
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        wait_status(make_status(expected_epoch, 1'b1, 1'b0, 1'b0, 9'd0));
        check(status_idle_o === 1'b0, "Status CDC tracks active operation");
        for (int i = 1; i <= 4; i++) begin
            process_blocks(1, 12);
            wait_status(make_status(expected_epoch, 1'b1, 1'b0, 1'b0, 9'(i)));
        end
        finish_operation(1'b0);
        wait_operation_complete(make_status(expected_epoch, 1'b0, 1'b1, 1'b0, 9'd4));
        check(accepted_updates == accepted_before + 6, "Exactly six status snapshots accepted");
        check(delivered_updates == delivered_before + 6, "Exactly six status snapshots delivered");
        check_status_quiet(12);
        end_case();
    endtask

    // =====================================================
    // BLOCO 6 - COERENCIA E ATUALIZACAO DO STATUS
    // =====================================================

    // 22. ESPERA DO TRANSPORTE CDC
    task automatic wait_transport_drained;
        for (int i = 0; i < 2000; i++) begin
            @(negedge clk_i);
            #0.003;
            if ((dut.status_tx_ready === 1'b1) &&
                (dut.status_tx_start === 1'b0) &&
                (expected_queue.size() == 0))
                return;
        end
        $fatal(1, "[TIMEOUT] Status transport did not become available");
    endtask

    // 23. TESTE DE DETECCAO AUTOMATICA DE ALTERACOES
    task automatic test_automatic_update;
        int accepted_before;
        int delivered_before;
        logic expected_epoch;
        begin_case("Automatic status change detection");
        configure_sys_clock(SYS_PERIOD_DIV4);
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
        wait_transport_drained();
        accepted_before  = accepted_updates;
        delivered_before = delivered_updates;
        process_blocks(1, 8);
        wait_new_update(delivered_before);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd1));
        wait_transport_drained();
        check(accepted_updates == accepted_before + 1, "Status change automatically accepted");
        check(delivered_updates == delivered_before + 1, "Status change automatically delivered");
        check(aes_start_i === 1'b0, "Status update does not require another START");
        finish_operation(1'b0);
        wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'd1));
        end_case();
    endtask

    // 24. TESTE DE COERENCIA DO BARRAMENTO
    task automatic test_status_coherence;
        logic expected_epoch;
        begin_case("Multibit status coherence");
        configure_sys_clock(SYS_PERIOD_DIV1);
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
        // Transicao 7 -> 8.
        process_blocks(7, 2);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd7));
        process_blocks(1, 2);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd8));
        // Transicao 127 -> 128.
        process_blocks(119, 1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd127));
        process_blocks(1, 2);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd128));
        finish_operation(1'b0);
        wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'd128));
        end_case();
    endtask

    // 25. TESTE DE ATUALIZACOES CONSECUTIVAS
    task automatic test_consecutive_updates;
        localparam int NUM_BLOCKS = 16;
        int accepted_before;
        int delivered_before;
        logic expected_epoch;
        begin_case("Consecutive status updates");
        configure_sys_clock(SYS_PERIOD_DIV2);
        accepted_before  = accepted_updates;
        delivered_before = delivered_updates;
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
        for (int i = 1; i <= NUM_BLOCKS; i++) begin
            process_blocks(1, 1);
            wait_status(make_status(expected_epoch, 1, 0, 0, 9'(i)));
        end
        finish_operation(1'b0);
        wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'(NUM_BLOCKS)));
        check(accepted_updates == accepted_before + NUM_BLOCKS + 2,
              "All consecutive snapshots accepted");
        check(delivered_updates == delivered_before + NUM_BLOCKS + 2,
              "All consecutive snapshots delivered");
        check_status_quiet(12);
        end_case();
    endtask

    // 26. TESTE DE AGRUPAMENTO DE ATUALIZACOES
    task automatic test_pending_update;
        localparam int NUM_BLOCKS = 64;
        int accepted_before;
        int delivered_before;
        int intermediate_accepted;
        int intermediate_delivered;
        logic expected_epoch;
        begin_case("Changes during pending transfer");
        configure_sys_clock(SYS_PERIOD_DIV1);
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
        wait_transport_drained();
        accepted_before  = accepted_updates;
        delivered_before = delivered_updates;
        process_blocks(NUM_BLOCKS, 1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'(NUM_BLOCKS)));
        wait_transport_drained();
        intermediate_accepted  = accepted_updates - accepted_before;
        intermediate_delivered = delivered_updates - delivered_before;
        check(intermediate_accepted > 0, "Intermediate snapshots were accepted");
        check(intermediate_accepted < NUM_BLOCKS, "Fast status changes were coalesced");
        check(intermediate_accepted == intermediate_delivered, "Every accepted snapshot was delivered");
        $display("[INFO] Generated changes: %0d", NUM_BLOCKS);
        $display("[INFO] Accepted intermediate snapshots: %0d", intermediate_accepted);
        $display("[INFO] Delivered intermediate snapshots: %0d", intermediate_delivered);
        $display("[INFO] Coalesced changes: %0d", NUM_BLOCKS - intermediate_accepted);
        // Produz mais um bloco e encerra enquanto o seu snapshot
        // ainda aguarda ACK. Exige entrega terminal independente.
        process_blocks(1, 1);
        @(posedge sys_clk_i);
        #0.004;
        check(dut.status_tx_ready === 1'b0,
              "Intermediate snapshot outstanding before terminal state");
        check(expected_queue.size() == 1,
              "Intermediate snapshot not yet delivered");
        finish_operation(1'b0);
        check(dut.status_tx_ready === 1'b0,
              "Terminal state produced before previous ACK returns");
        check(status_idle_o === 1'b0,
              "Terminal publication still pending");
        wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'(NUM_BLOCKS + 1)));
        check(accepted_updates == accepted_before + intermediate_accepted + 2,
              "Additional intermediate and terminal snapshots accepted");
        end_case();
    endtask

    // 27. TESTE DA CONTAGEM MAXIMA DE BLOCOS
    task automatic test_maximum_blocks;
        logic expected_epoch;
        begin_case("Maximum block count - 256 blocks");
        configure_sys_clock(SYS_PERIOD_DIV1);
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
        process_blocks(255, 1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd255));
        check(spi_blocks_done_o === 9'd255, "Block count 255 correctly represented");
        process_blocks(1, 1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd256));
        check(spi_blocks_done_o === 9'd256, "Block count 256 correctly represented");
        check(spi_blocks_done_o[8] === 1'b1, "Most significant counter bit preserved");
        finish_operation(1'b0);
        wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'd256));
        check(spi_blocks_done_o === 9'd256, "Final maximum block count preserved");
        end_case();
    endtask

    // 28. TESTE DE AUSENCIA DE ATUALIZACOES REDUNDANTES
    task automatic test_no_redundant_updates;
        logic expected_epoch;
        begin_case("No redundant status updates");
        configure_sys_clock(SYS_PERIOD_DIV8);
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
        wait_transport_drained();
        check_status_quiet(80);
        check(status_idle_o === 1'b0, "Operation remains tracked without new updates");
        process_blocks(1, 4);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd1));
        wait_transport_drained();
        check_status_quiet(80);
        finish_operation(1'b0);
        wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'd1));
        check_status_quiet(80);
        check(status_idle_o === 1'b1, "CDC remains idle after terminal publication");
        end_case();
    endtask

    // 29. TESTE DE PRESERVACAO DO STATUS TERMINAL
    task automatic test_terminal_status_preservation;
        status_data_t expected_final_status;
        logic expected_epoch;
        begin_case("Terminal status publication and retention");
        configure_sys_clock(SYS_PERIOD_DIV4);
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        process_blocks(8, 4);
        finish_operation(1'b0);
        expected_final_status = make_status(expected_epoch, 0, 1, 0, 9'd8);
        wait_operation_complete(expected_final_status);
        check_status_quiet(40);
        // Limpeza do status do AES sem reset global do CDC.
        @(posedge sys_clk_i);
        aes_busy_i        <= 1'b0;
        aes_done_i        <= 1'b0;
        aes_error_i       <= 1'b0;
        aes_blocks_done_i <= 9'd0;
        @(negedge sys_clk_i);
        #0.002;
        check(aes_done_i === 1'b0, "AES operational status cleared");
        check(aes_blocks_done_i === 9'd0, "AES operational counter cleared");
        check_status_quiet(80);
        check(spi_status_word === expected_final_status, "Last terminal status retained");
        check(spi_done_o === 1'b1, "Previously delivered DONE preserved");
        check(spi_blocks_done_o === 9'd8, "Previously delivered block count preserved");
        check(status_idle_o === 1'b1, "Operational status clearing does not restart CDC");
        end_case();
    endtask

    // =====================================================
    // BLOCO 7 - CONDICOES EXCEPCIONAIS E TESTES ALEATORIOS
    // =====================================================

    // 30. TESTE DE INTERRUPCAO DO CLOCK DE ORIGEM
    task automatic test_source_clock_stopped;
        int accepted_before;
        int delivered_before;
        logic expected_epoch;
        status_data_t previous_status;
        status_data_t expected_final_status;
        begin_case("Source clock stopped and restarted");
        configure_sys_clock(SYS_PERIOD_DIV1);
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        process_blocks(1, 12);
        previous_status = make_status(expected_epoch, 1, 0, 0, 9'd1);
        wait_status(previous_status);
        wait_transport_drained();
        accepted_before  = accepted_updates;
        delivered_before = delivered_updates;
        finish_operation(1'b0);
        expected_final_status = make_status(expected_epoch, 0, 1, 0, 9'd1);
        // Para o clock antes da captura do status terminal.
        sys_clk_enable = 1'b0;
        #(2.0 * SYS_PERIOD_DIV8);
        check(sys_clk_i === 1'b0, "Source clock stopped at low level");
        check(accepted_updates == accepted_before, "Terminal status not accepted without source clock");
        check(delivered_updates == delivered_before, "Terminal status not delivered before acceptance");
        check(spi_status_word === previous_status, "Previous status retained while clock stopped");
        check(status_idle_o === 1'b0, "CDC retains pending terminal publication");
        check_status_quiet(40);
        sys_clk_enable = 1'b1;
        @(posedge sys_clk_i);
        #0.004;
        check(accepted_updates == accepted_before + 1, "Terminal snapshot accepted after restart");
        // Para novamente, apos a captura e antes do retorno do ACK.
        sys_clk_enable = 1'b0;
        wait_status(expected_final_status);
        check(delivered_updates == delivered_before + 1, "Accepted snapshot delivered with source stopped");
        check(status_idle_o === 1'b0, "CDC waits for ACK synchronization");
        check_scoreboard_empty();
        check_status_quiet(40);
        sys_clk_enable = 1'b1;
        wait_operation_complete(expected_final_status);
        check(status_idle_o === 1'b1, "CDC released after source clock restart");
        check(delivered_updates == delivered_before + 1, "No duplicate delivery after clock restart");
        end_case();
    endtask

    // 31. TESTE DE RESET DURANTE TRANSFERENCIA
    task automatic test_reset_during_transfer;
        int accepted_before;
        int delivered_before;
        int cancelled_before;
        logic expected_epoch;
        begin_case("Reset during pending status transfer");
        configure_sys_clock(SYS_PERIOD_DIV1);
        accepted_before  = accepted_updates;
        delivered_before = delivered_updates;
        cancelled_before = cancelled_updates;
        start_operation(1'b1);
        @(posedge sys_clk_i);
        #0.004;
        check(accepted_updates == accepted_before + 1, "One snapshot accepted before reset");
        check(expected_queue.size() == 1, "One snapshot pending before reset");
        check(delivered_updates == delivered_before, "Pending snapshot not yet delivered");
        reset_dut(1);
        check(cancelled_updates == cancelled_before + 1, "Pending snapshot cancelled by global reset");
        check(delivered_updates == delivered_before, "Cancelled snapshot was not delivered");
        check(spi_status_word === '0, "Destination status cleared after reset");
        check(spi_epoch_o === 1'b0, "Destination epoch cleared after reset");
        check_scoreboard_empty();
        check_update_balance();
        check_status_quiet(40);
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
        process_blocks(4, 8);
        finish_operation(1'b0);
        wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'd4));
        check(spi_blocks_done_o === 9'd4, "New operation completed after reset");
        check(cancelled_updates == cancelled_before + 1, "Only the intended snapshot was cancelled");
        check_status_quiet(20);
        end_case();
    endtask

    // 32. TESTE DE ATUALIZACOES ALEATORIAS
    task automatic test_random_updates;
        localparam int NUM_FREQUENCIES = 4;
        localparam int OPS_PER_FREQ = 4;
        real period;
        int number_of_blocks;
        int cycles_per_block;
        int accepted_before;
        int delivered_before;
        int completed_operations;
        logic expected_epoch;
        status_data_t expected_final_status;
        begin_case("Randomized status updates");
        completed_operations = 0;
        for (int freq = 0; freq < NUM_FREQUENCIES; freq++) begin
            case (freq)
                0: period = SYS_PERIOD_DIV1;
                1: period = SYS_PERIOD_DIV2;
                2: period = SYS_PERIOD_DIV4;
                3: period = SYS_PERIOD_DIV8;
                default: period = SYS_PERIOD_DIV1;
            endcase
            configure_sys_clock(period);
            for (int op = 0; op < OPS_PER_FREQ; op++) begin
                accepted_before  = accepted_updates;
                delivered_before = delivered_updates;
                expected_epoch = ~aes_epoch_i;
                number_of_blocks = $urandom_range(32, 1);
                $display("[INFO] Frequency index=%0d operation=%0d blocks=%0d",
                         freq, op, number_of_blocks);
                start_operation(1'b1);
                wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
                for (int block_idx = 0; block_idx < number_of_blocks; block_idx++) begin
                    cycles_per_block = $urandom_range(12, 1);
                    process_blocks(1, cycles_per_block);
                end
                finish_operation(1'b0);
                expected_final_status = make_status(expected_epoch, 0, 1, 0, 9'(number_of_blocks));
                wait_operation_complete(expected_final_status);
                check(spi_epoch_o === expected_epoch, "Random operation epoch preserved");
                check(spi_blocks_done_o === 9'(number_of_blocks), "Random operation final block count correct");
                check(spi_done_o === 1'b1, "Random operation DONE asserted");
                check(spi_error_o === 1'b0, "No error in valid random operation");
                check(accepted_updates >= accepted_before + 2, "Initial and terminal snapshots accepted");
                check((accepted_updates - accepted_before) == (delivered_updates - delivered_before),
                      "All accepted random snapshots delivered");
                completed_operations++;
                check_status_quiet(8);
            end
        end
        check(completed_operations == NUM_FREQUENCIES * OPS_PER_FREQ,
              "All randomized operations completed");
        check_scoreboard_empty();
        check_update_balance();
        end_case();
    endtask

    // =====================================================
    // BLOCO 8 - EPOCH, ERROS E RESULTADOS IDENTICOS
    // =====================================================

    // 33. TESTE DE ALTERNANCIA DO EPOCH
    task automatic test_epoch_alternation;
        logic expected_epoch;
        status_data_t old_status;
        int delivered_before;
        begin_case("Epoch alternation across operations");
        configure_sys_clock(SYS_PERIOD_DIV4);
        for (int op = 1; op <= 3; op++) begin
            old_status = spi_status_word;
            delivered_before = delivered_updates;
            expected_epoch = ~aes_epoch_i;
            start_operation(1'b1);
            check(aes_epoch_i === expected_epoch,
                  "Source epoch toggled on consumed START");
            check(spi_status_word === old_status,
                  "Old snapshot retained before new snapshot arrives");
            wait_new_update(delivered_before);
            wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
            check(spi_epoch_o !== old_status[12], "New epoch differs from previous epoch");
            check(spi_done_o === 1'b0, "New valid operation clears DONE");
            process_blocks(op, 8);
            finish_operation(1'b0);
            wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'(op)));
            check(spi_epoch_o === expected_epoch, "Terminal status belongs to current epoch");
            check_status_quiet(8);
        end
        end_case();
    endtask

    // 34. TESTE DE CONFIGURACAO INVALIDA
    task automatic test_invalid_configuration;
        logic expected_epoch;
        int accepted_before;
        int delivered_before;
        begin_case("Invalid configuration and sticky DONE");
        configure_sys_clock(SYS_PERIOD_DIV2);
        reset_dut();

        // Erro antes de qualquer operacao valida.
        expected_epoch = ~aes_epoch_i;
        accepted_before = accepted_updates;
        delivered_before = delivered_updates;
        start_operation(1'b0);
        wait_new_update(delivered_before);
        wait_operation_complete(make_status(expected_epoch, 0, 0, 1, 9'd0));
        check(accepted_updates == accepted_before + 1, "Cold invalid START publishes one snapshot");
        check(delivered_updates == delivered_before + 1, "Cold invalid START delivered once");
        check_status_quiet(8);

        // Operacao valida limpa ERROR e produz um resultado.
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
        process_blocks(8, 8);
        finish_operation(1'b0);
        wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'd8));

        // Dois STARTs invalidos consecutivos: DONE e COUNT do
        // engine permanecem; ERROR indica que o comando falhou.
        for (int op = 0; op < 2; op++) begin
            expected_epoch = ~aes_epoch_i;
            accepted_before = accepted_updates;
            delivered_before = delivered_updates;
            start_operation(1'b0);
            check(aes_busy_i === 1'b0, "Invalid START does not start AES processing");
            wait_new_update(delivered_before);
            wait_operation_complete(make_status(expected_epoch, 0, 1, 1, 9'd8));
            check(accepted_updates == accepted_before + 1, "Invalid START publishes exactly one snapshot");
            check(delivered_updates == delivered_before + 1, "Invalid START delivered exactly once");
            check_status_quiet(12);
        end

        // Reset operacional do engine, sem reset global do CDC.
        // O CDC deve preservar a saida enquanto nao houver START.
        @(posedge sys_clk_i);
        aes_busy_i        <= 1'b0;
        aes_done_i        <= 1'b0;
        aes_error_i       <= 1'b0;
        aes_blocks_done_i <= 9'd0;
        @(negedge sys_clk_i);
        #0.002;
        check_status_quiet(20);
        check(spi_done_o === 1'b1 && spi_blocks_done_o === 9'd8,
              "Delivered result retained during engine-only reset");

        // O transporte entrega o status BRUTO do engine reiniciado.
        // Preservacao do resultado anterior no AES_STATUS e tarefa
        // do top-level; nao se afirma conformidade integrada aqui.
        expected_epoch = ~aes_epoch_i;
        delivered_before = delivered_updates;
        start_operation(1'b0);
        wait_new_update(delivered_before);
        wait_operation_complete(make_status(expected_epoch, 0, 0, 1, 9'd0));
        check_status_quiet(8);

        // Recuperacao por START valido apos erro.
        expected_epoch = ~aes_epoch_i;
        start_operation(1'b1);
        wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
        process_blocks(1, 8);
        finish_operation(1'b0);
        wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'd1));
        end_case();
    endtask

    // 35. TESTE DE RESULTADOS IDENTICOS
    task automatic test_identical_results;
        logic expected_epoch;
        status_data_t old_final;
        int delivered_before;
        int accepted_before;
        begin_case("Consecutive operations with identical results");
        configure_sys_clock(SYS_PERIOD_DIV1);
        for (int op = 0; op < 3; op++) begin
            expected_epoch = ~aes_epoch_i;
            delivered_before = delivered_updates;
            accepted_before = accepted_updates;
            start_operation(1'b1);
            wait_new_update(delivered_before);
            wait_status(make_status(expected_epoch, 1, 0, 0, 9'd0));
            process_blocks(4, 8);
            finish_operation(1'b0);
            wait_operation_complete(make_status(expected_epoch, 0, 1, 0, 9'd4));
            check(accepted_updates >= accepted_before + 2,
                  "Initial and terminal snapshots accepted for each operation");
            check(delivered_updates - delivered_before == accepted_updates - accepted_before,
                  "Each repeated operation has its own deliveries");
            if (op > 0) begin
                check(spi_status_word[11:0] === old_final[11:0],
                      "Functional terminal status identical to previous result");
                check(spi_epoch_o !== old_final[12],
                      "Identical result carries new epoch");
            end
            old_final = spi_status_word;
            check_status_quiet(12);
        end
        end_case();
    endtask

    // =====================================================
    // BLOCO 9 - SEQUENCIA PRINCIPAL E RELATORIO FINAL
    // =====================================================

    // 36. SEQUENCIA PRINCIPAL
    initial begin : main_test
        $display("");
        $display("================================================");
        $display("    MINISOC AES - CDC STATUS VERIFICATION");
        $display("================================================");
        $display("Status width: %0d bits", STATUS_WIDTH);

        test_reset_initialization();
        test_clock_frequency("Clock frequency /1 - 2 GHz", SYS_PERIOD_DIV1);
        test_clock_frequency("Clock frequency /2 - 1 GHz", SYS_PERIOD_DIV2);
        test_clock_frequency("Clock frequency /4 - 500 MHz", SYS_PERIOD_DIV4);
        test_clock_frequency("Clock frequency /8 - 250 MHz", SYS_PERIOD_DIV8);
        test_automatic_update();
        test_status_coherence();
        test_consecutive_updates();
        test_pending_update();
        test_maximum_blocks();
        test_no_redundant_updates();
        test_terminal_status_preservation();
        test_source_clock_stopped();
        test_reset_during_transfer();
        test_random_updates();
        test_epoch_alternation();
        test_invalid_configuration();
        test_identical_results();

        current_case_name = "Final verification";
        wait_status_idle();
        check_scoreboard_empty();
        check_update_balance();
        check(total_cases == 18, "All 18 test cases executed");
        check(total_cases == passed_cases + failed_cases, "Case counters consistent");
        check(total_checks == passed_checks + failed_checks, "Check counters consistent");
        check(cancelled_updates == 1, "Exactly one intentionally cancelled snapshot");
        check(delivered_updates > 0, "Nonempty delivery history");
        print_summary();
        if (failed_cases == 0 && failed_checks == 0 && passed_cases == 18) begin
            $display("CDC STATUS VERIFICATION: PASS");
            $finish;
        end
        else begin
            $fatal(1, "CDC STATUS VERIFICATION: FAIL");
        end
    end

    // 37. RELATORIO FINAL
    task automatic print_summary;
        $display("");
        $display("================================================");
        $display("     MINISOC AES - CDC STATUS VERIFICATION SUMMARY");
        $display("================================================");
        $display("Total test cases  : %0d", total_cases);
        $display("Passed cases      : %0d", passed_cases);
        $display("Failed cases      : %0d", failed_cases);
        $display("------------------------------------------------");
        $display("Total checks      : %0d", total_checks);
        $display("Passed checks     : %0d", passed_checks);
        $display("Failed checks     : %0d", failed_checks);
        $display("------------------------------------------------");
        $display("Accepted updates  : %0d", accepted_updates);
        $display("Delivered updates : %0d", delivered_updates);
        $display("Cancelled updates : %0d", cancelled_updates);
        $display("Pending updates   : %0d", expected_queue.size());
        $display("================================================");
    endtask

endmodule